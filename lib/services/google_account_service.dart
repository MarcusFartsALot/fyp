import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';
import 'auth_errors.dart';
import 'account_presentation.dart';

class GoogleCredentials {
  const GoogleCredentials({
    required this.idToken,
    required this.accessToken,
    required this.email,
    required this.fullName,
  });

  final String idToken;
  final String accessToken;
  final String email;
  final String fullName;
}

/// Shared initialization for both native Google sign-in and identity linking.
class NativeGoogleAuth {
  static Future<void>? _initialization;

  static Future<void> initialize() async {
    _initialization ??= GoogleSignIn.instance.initialize(
      serverClientId:
          '661066219736-3b164j2ke6qh247leqqrhklsiefg7pkf.apps.googleusercontent.com',
    );
    try {
      await _initialization;
    } catch (_) {
      _initialization = null;
      rethrow;
    }
  }

  static Future<GoogleCredentials> authenticate() async {
    await initialize();
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw const AuthException('Google did not return an identity token.');
    }
    final authorization = await account.authorizationClient.authorizeScopes([
      'email',
      'profile',
    ]);
    return GoogleCredentials(
      idToken: idToken,
      accessToken: authorization.accessToken,
      email: account.email.trim().toLowerCase(),
      fullName: account.displayName ?? '',
    );
  }
}

class GoogleAccountStatus {
  const GoogleAccountStatus({
    required this.isLinked,
    this.email,
    this.userId,
    this.emailSignInEmail,
    this.photoUrl,
  });

  factory GoogleAccountStatus.fromIdentities(
    List<UserIdentity> identities, {
    String? userId,
  }) {
    String? emailSignInEmail;
    for (final identity in identities) {
      if (identity.provider == 'email') {
        emailSignInEmail = identity.identityData?['email'] as String?;
      }
    }
    for (final identity in identities) {
      if (identity.provider == 'google') {
        return GoogleAccountStatus(
          isLinked: true,
          photoUrl: googleIdentityPhoto(identity),
          email: identity.identityData?['email'] as String?,
          userId: userId,
          emailSignInEmail: emailSignInEmail,
        );
      }
    }
    return GoogleAccountStatus(
      isLinked: false,
      userId: userId,
      emailSignInEmail: emailSignInEmail,
    );
  }

  final bool isLinked;
  final String? email;
  final String? userId;
  final String? emailSignInEmail;
  final String? photoUrl;
  // An email identity can also use OTP. Unlink still requires a successful
  // password check; identity presence alone does not prove password access.
  bool get canUnlink => isLinked && emailSignInEmail?.isNotEmpty == true;
}

enum GoogleLinkResult { linked, cancelled, redirectStarted }

class GoogleLinkUnconfirmedException implements Exception {
  const GoogleLinkUnconfirmedException();
}

enum GoogleUnlinkStep {
  checkAccount,
  verifyPassword,
  recheckAccount,
  removeGoogle,
}

/// Preserve the failed step without exposing credentials or raw server messages.
class GoogleUnlinkException implements Exception {
  const GoogleUnlinkException(this.step, this.cause);
  final GoogleUnlinkStep step;
  final Object cause;
}

class GoogleAccountService {
  GoogleAccountService(
    this.client, {
    Future<GoogleCredentials> Function()? authenticate,
    Future<String> Function(String email, String password)? verifyPassword,
    GoTrueClient Function()? verificationAuthFactory,
  }) : _authenticate = authenticate ?? NativeGoogleAuth.authenticate,
       _verifyPassword = verifyPassword,
       _verificationAuthFactory =
           verificationAuthFactory ?? _createVerificationAuth;

  final SupabaseClient client;
  final Future<GoogleCredentials> Function() _authenticate;
  final Future<String> Function(String email, String password)? _verifyPassword;
  final GoTrueClient Function() _verificationAuthFactory;
  bool _mutating = false;

  static GoTrueClient _createVerificationAuth() => GoTrueClient(
    url: '${AppConfig.supabaseUrl}/auth/v1',
    headers: {
      'apikey': AppConfig.supabaseAnonKey,
      'Authorization': 'Bearer ${AppConfig.supabaseAnonKey}',
    },
    autoRefreshToken: false,
  );

  Future<String> _verifyEmailPassword(String email, String password) async {
    // A separate, in-memory client keeps reauthentication from replacing the
    // app session or triggering profile, routing and sync listeners.
    // Only Auth is needed: avoid initializing Realtime and database isolates.
    final probe = _verificationAuthFactory();
    try {
      final result = await probe.signInWithPassword(
        email: email,
        password: password,
      );
      if (result.session == null || result.user == null) {
        throw AuthSessionMissingException();
      }
      return result.user!.id;
    } finally {
      try {
        if (probe.currentSession != null) {
          await probe.signOut(scope: SignOutScope.local);
        }
      } catch (_) {
        // Never replace the verification outcome with a cleanup/network error.
      } finally {
        probe.dispose();
      }
    }
  }

  Future<T> _exclusive<T>(Future<T> Function() action) async {
    if (_mutating) {
      throw const AuthActionException(
        'An account update is already in progress.',
      );
    }
    _mutating = true;
    try {
      return await action();
    } finally {
      _mutating = false;
    }
  }

  Future<GoogleAccountStatus> fetchStatus() async {
    final userId = client.auth.currentUser?.id;
    if (userId == null) throw AuthSessionMissingException();
    final identities = await client.auth.getUserIdentities();
    if (client.auth.currentUser?.id != userId) {
      throw const AuthException('The signed-in account changed. Please retry.');
    }
    return GoogleAccountStatus.fromIdentities(identities, userId: userId);
  }

  Future<void> unlink({
    required String password,
    required String expectedUserId,
  }) => _exclusive(() async {
    void checkAccount() {
      if (client.auth.currentUser == null) throw AuthSessionMissingException();
      if (client.auth.currentUser!.id != expectedUserId) {
        throw const AuthActionException(
          'Your account changed. Close this sheet and try again.',
        );
      }
    }

    checkAccount();
    final status = await _unlinkStep(
      GoogleUnlinkStep.checkAccount,
      fetchStatus,
    );
    if (!status.canUnlink) {
      throw const AuthActionException(
        'Keep Google linked until another sign-in method is available.',
      );
    }
    if (password.isEmpty) {
      throw const AuthActionException('Enter your current J&M password.');
    }
    final verifiedId = await _unlinkStep(
      GoogleUnlinkStep.verifyPassword,
      () => (_verifyPassword ?? _verifyEmailPassword)(
        status.emailSignInEmail!,
        password,
      ),
    );
    checkAccount();
    if (verifiedId != expectedUserId) {
      throw const AuthActionException(
        'This password does not verify the current account.',
      );
    }
    // Recheck after the password prompt/network calls in case identities were
    // changed on another device. Supabase also rejects removal of the last one.
    final identities = await _unlinkStep(
      GoogleUnlinkStep.recheckAccount,
      client.auth.getUserIdentities,
    );
    checkAccount();
    final latest = GoogleAccountStatus.fromIdentities(identities);
    if (!latest.canUnlink ||
        latest.email != status.email ||
        latest.emailSignInEmail != status.emailSignInEmail) {
      throw const AuthActionException(
        'Your sign-in methods changed. Refresh Settings and try again.',
      );
    }
    try {
      await _unlinkStep(
        GoogleUnlinkStep.removeGoogle,
        () => client.auth.unlinkIdentity(
          identities.firstWhere((identity) => identity.provider == 'google'),
        ),
      );
    } catch (_) {
      // A lost response can occur after the server has committed the removal.
      // Only the original account's fresh identities can confirm that outcome.
      try {
        checkAccount();
        final refreshed = await fetchStatus();
        checkAccount();
        if (!refreshed.isLinked) return;
      } catch (_) {
        // Preserve the original operation error when verification is unavailable.
      }
      rethrow;
    }
  });

  Future<T> _unlinkStep<T>(
    GoogleUnlinkStep step,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } on AuthActionException {
      rethrow;
    } catch (error) {
      throw GoogleUnlinkException(step, error);
    }
  }

  Future<GoogleLinkResult> link() => _exclusive(_link);

  Future<GoogleLinkResult> _link() async {
    final userId = client.auth.currentUser?.id;
    if (userId == null) throw AuthSessionMissingException();
    if (kIsWeb) {
      final launched = await client.auth.linkIdentity(
        OAuthProvider.google,
        redirectTo: Uri.base.replace(query: '').toString(),
        queryParams: {'prompt': 'select_account'},
      );
      if (!launched) throw const AuthException('Could not open Google.');
      return GoogleLinkResult.redirectStarted;
    }
    try {
      final credentials = await _authenticate();
      // Do not attach the selected identity if sign-out/account switching
      // occurred while the native account picker was open.
      if (client.auth.currentUser?.id != userId) {
        throw const AuthException(
          'The signed-in account changed. Please retry.',
        );
      }
      AuthResponse? result;
      Object? requestError;
      try {
        result = await client.auth.linkIdentityWithIdToken(
          provider: OAuthProvider.google,
          idToken: credentials.idToken,
          accessToken: credentials.accessToken,
        );
      } catch (error) {
        // The server may have linked the identity even if the SDK cannot parse
        // the response or a transport error prevents acknowledgement.
        requestError = error;
      }
      void checkAccount() {
        if (client.auth.currentUser?.id != userId ||
            (result?.user != null && result!.user!.id != userId)) {
          throw const AuthActionException(
            'Your account changed. Return to Settings and check your Google connection.',
          );
        }
      }

      bool matches(GoogleAccountStatus status) =>
          status.isLinked &&
          status.email?.trim().toLowerCase() ==
              credentials.email.trim().toLowerCase();
      checkAccount();
      GoogleAccountStatus? confirmed;
      try {
        confirmed = await fetchStatus();
      } catch (_) {
        // Keep an unavailable read distinct from a confirmed missing identity.
      }
      checkAccount();
      if (confirmed != null) {
        if (matches(confirmed)) return GoogleLinkResult.linked;
        if (requestError != null) throw requestError;
        throw const GoogleLinkUnconfirmedException();
      }
      // A valid response for this specific identity is also authoritative.
      if (result?.user?.id == userId &&
          matches(
            GoogleAccountStatus.fromIdentities(result!.user!.identities ?? []),
          )) {
        return GoogleLinkResult.linked;
      }
      throw const GoogleLinkUnconfirmedException();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        return GoogleLinkResult.cancelled;
      }
      rethrow;
    }
  }
}

String googleLinkErrorMessage(Object error) {
  if (error is GoogleLinkUnconfirmedException) {
    return 'The request may have completed, but we could not verify it. Check the Google connection status before trying again.';
  }
  if (error is AuthActionException) return error.message;
  if (error is AuthSessionMissingException) return authErrorMessage(error);
  if (error is AuthException) {
    switch (error.code) {
      case 'manual_linking_disabled':
        return 'Google linking is not enabled yet. Please contact the app administrator.';
      case 'identity_already_exists':
      case 'email_exists':
      case 'user_already_exists':
        return 'This Google account belongs to another J&M account. Choose a different Google account.';
      case 'session_not_found':
      case 'session_expired':
        return 'Your session has expired. Sign in again and retry.';
    }
  }
  return 'The Google link request could not be completed. Please try again.';
}

String googleUnlinkErrorMessage(Object error) {
  final step = error is GoogleUnlinkException ? error.step : null;
  if (error is GoogleUnlinkException) error = error.cause;
  if (error is AuthActionException) return error.message;
  if (error is AuthSessionMissingException) return authErrorMessage(error);
  if (error is AuthException) {
    switch (error.code) {
      case 'invalid_credentials':
        return 'That password did not work. Enter your J&M password, not your Google password.';
      case 'email_not_confirmed':
        return 'Verify your email address before unlinking Google.';
      case 'single_identity':
      case 'single_identity_not_deletable':
        return 'Google is your only sign-in method. Keep it linked to retain access.';
      case 'manual_linking_disabled':
        return 'Google unlinking is disabled in this app’s Supabase settings. Ask the app administrator to enable Manual Linking.';
      case 'email_conflict_identity_not_deletable':
        return 'Supabase could not remove Google because the remaining email conflicts with another account. Keep Google linked and contact the app administrator.';
      case 'email_provider_disabled':
        return 'Email/password sign-in is disabled in this app’s Supabase settings. It must be enabled before unlinking Google.';
      case 'captcha_failed':
        return 'Password confirmation requires a CAPTCHA that this screen does not support yet. Keep Google linked and contact the app administrator.';
      case 'insufficient_aal':
        return 'Your account requires additional authentication before Google can be removed. Keep Google linked and contact the app administrator.';
      case 'user_banned':
        return 'This account is restricted. Contact the app administrator.';
      case 'identity_not_found':
        return 'Your Google connection changed. Close this sheet and refresh Settings.';
      case 'over_request_rate_limit':
      case 'over_email_send_rate_limit':
        return 'Too many attempts. Wait a moment before trying again.';
      case 'session_not_found':
      case 'session_expired':
      case 'bad_jwt':
      case 'refresh_token_not_found':
      case 'refresh_token_already_used':
        return 'Your session has expired. Sign in again and retry.';
    }
    // Handle older API responses which omit a structured code.
    if (error.code == null &&
        error.message.toLowerCase().contains('invalid login credentials')) {
      return 'That password did not work. Enter your J&M password, not your Google password.';
    }
    final status = int.tryParse(error.statusCode ?? '');
    if (status != null && status >= 500) {
      return 'The authentication server could not complete this request. Try again shortly. ${_unlinkReference(step, 'server')}';
    }
    if (error is AuthRetryableFetchException) {
      return 'The authentication service could not be reached. Check your connection and retry. ${_unlinkReference(step, 'connection')}';
    }
    final code = error.code;
    final category =
        code != null && RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(code)
            ? code
            : 'auth${status ?? ''}';
    return 'The authentication service rejected this request. ${_unlinkReference(step, category)}';
  }
  return 'The app could not complete this request. ${_unlinkReference(step, 'app')}';
}

String _unlinkReference(GoogleUnlinkStep? step, String category) {
  final phase = switch (step) {
    GoogleUnlinkStep.checkAccount => 'check',
    GoogleUnlinkStep.verifyPassword => 'password',
    GoogleUnlinkStep.recheckAccount => 'recheck',
    GoogleUnlinkStep.removeGoogle => 'unlink',
    null => 'unknown',
  };
  return 'Reference: $phase-$category. Share this reference if it persists.';
}
