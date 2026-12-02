import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_errors.dart';
import 'auth_validation.dart';
import 'google_account_service.dart';
import 'google_registration_policy.dart';

enum GoogleAuthResult { authenticated, cancelled }

/// Authentication owns identity; profile failures must not undo a valid login.
class AuthService extends ChangeNotifier {
  AuthService(
    this.auth, {
    Future<GoogleCredentials> Function()? googleAuthenticate,
    DateTime Function()? now,
    Future<void> Function()? clearLocalSession,
    Future<void> Function(String idToken, {required bool signingUp})?
    googleAccountCheck,
  }) : _googleAuthenticate =
           googleAuthenticate ?? NativeGoogleAuth.authenticate,
       _now = now ?? DateTime.now,
       _clearLocalSession = clearLocalSession,
       _googleAccountCheck =
           googleAccountCheck ?? GoogleRegistrationPolicy.check {
    _subscription = auth.onAuthStateChange.listen(
      (state) {
        if (state.event == AuthChangeEvent.passwordRecovery) {
          _recoveryUserId = state.session?.user.id;
        } else if (state.event == AuthChangeEvent.signedOut ||
            state.session?.user.id != _recoveryUserId) {
          _recoveryUserId = null;
        }
        if (state.session != null) _signupEmailConfirmed = false;
        callbackError = null;
        notifyListeners();
      },
      onError: (Object error) {
        // This stream also reports background refresh failures while offline.
        // Only AuthLinkHandler may report a failed account-link exchange.
        // Keep local access and recovery state until an actual auth event.
        debugPrint(
          'Background authentication request failed: ${error.runtimeType}',
        );
      },
    );
  }

  final GoTrueClient auth;
  final Future<GoogleCredentials> Function() _googleAuthenticate;
  final DateTime Function() _now;
  final Future<void> Function()? _clearLocalSession;
  final Future<void> Function(String idToken, {required bool signingUp})
  _googleAccountCheck;
  Future<bool>? _signOutFuture;
  late final StreamSubscription<AuthState> _subscription;
  final Map<String, DateTime> _emailCooldowns = {};
  int _failedLogins = 0;
  DateTime? _loginBlockedUntil;
  bool _busy = false;
  String? _recoveryUserId;
  GoTrueClient? _recoveryClient;
  String? callbackError;
  bool _signupEmailConfirmed = false;
  bool get signupEmailConfirmed => _signupEmailConfirmed;

  Future<void> confirmSignup(Future<void> Function() verify) => _run(() async {
    if (hasSession) return;
    await verify();
    if (hasSession) return;
    callbackError = null;
    _signupEmailConfirmed = true;
    notifyListeners();
  });

  void dismissSignupConfirmation() {
    _signupEmailConfirmed = false;
    notifyListeners();
  }

  void clearCallbackError() {
    callbackError = null;
    notifyListeners();
  }

  void reportCallbackError(Object error, {bool signup = false}) {
    _signupEmailConfirmed = false;
    callbackError =
        error is AuthException && error is! AuthRetryableFetchException
            ? signup
                ? 'This verification link has expired, has been used, or was opened on a different device. If you already confirmed your email, try signing in. Otherwise, request a new link.'
                : 'This account link is invalid or has expired; please request a new email link'
            : authErrorMessage(error);
    _recoveryUserId = null;
    _discardNativeRecovery();
    notifyListeners();
  }

  bool get hasSession => auth.currentSession != null;
  bool get isRecovering =>
      _recoveryClient?.currentSession != null ||
      (_recoveryUserId != null &&
          auth.currentUser?.id == _recoveryUserId &&
          hasSession);

  Future<void> openPasswordRecovery(
    String code,
    GoTrueClient Function() createClient,
  ) => _run(() async {
    final client = createClient();
    try {
      final result = await client.exchangeCodeForSession(code);
      if (result.redirectType != AuthChangeEvent.passwordRecovery.name) {
        throw const AuthException('Invalid password recovery link');
      }
    } catch (_) {
      await closeLinkClient(client);
      rethrow;
    }

    _discardNativeRecovery();
    _recoveryClient = client;
    _signupEmailConfirmed = false;
    callbackError = null;
    notifyListeners();
  });

  static Future<void> closeLinkClient(
    GoTrueClient client, {
    String? accessToken,
  }) async {
    final token = accessToken ?? client.currentSession?.accessToken;
    try {
      if (token != null) {
        await client.admin
            .signOut(token, scope: SignOutScope.local)
            .timeout(const Duration(seconds: 3));
      }
    } catch (_) {
      // Temporary sessions are held in memory and discarded even offline.
    } finally {
      client.dispose();
    }
  }

  void _discardNativeRecovery() {
    final client = _recoveryClient;
    _recoveryClient = null;
    if (client != null) unawaited(closeLinkClient(client));
  }

  static String get confirmationRedirect =>
      kIsWeb
          ? Uri.base
              .replace(path: '/', query: '', fragment: '/auth/login')
              .toString()
          : 'jmnotes://auth-callback';
  static String get recoveryRedirect =>
      kIsWeb
          ? Uri.base
              .replace(path: '/', query: '', fragment: '/auth/update-password')
              .toString()
          : 'jmnotes://reset-password';

  Future<T> _run<T>(Future<T> Function() action) async {
    if (_busy) {
      throw const AuthActionException('Another account request is in progress');
    }
    _busy = true;
    try {
      return await action();
    } finally {
      _busy = false;
    }
  }

  void _validate(String? error) {
    if (error != null) throw AuthActionException(error);
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) => _run(() async {
    _validate(AuthValidation.email(email));
    _validate(AuthValidation.loginPassword(password));
    if (_loginBlockedUntil != null && _now().isBefore(_loginBlockedUntil!)) {
      throw const AuthActionException(
        'Too many failed attempts; wait 30 seconds before trying again',
      );
    }
    try {
      final response = await auth.signInWithPassword(
        email: AuthValidation.normalizeEmail(email),
        password: password,
      );
      if (response.session == null) {
        throw const AuthActionException(
          'Sign-in did not complete; please try again',
        );
      }
      _failedLogins = 0;
      _loginBlockedUntil = null;
      return response;
    } on AuthException catch (error) {
      if (error.code == 'invalid_credentials' ||
          error.message.toLowerCase().contains('invalid login credentials')) {
        _failedLogins++;
        if (_failedLogins >= 5) {
          _loginBlockedUntil = _now().add(const Duration(seconds: 30));
          _failedLogins = 0;
        }
      }
      rethrow;
    }
  });

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
  }) => _run(() async {
    _validate(AuthValidation.name(fullName));
    _validate(AuthValidation.email(email));
    _validate(AuthValidation.newPassword(password));
    // Use the signup response itself; do not query profiles/email membership.
    final response = await auth.signUp(
      email: AuthValidation.normalizeEmail(email),
      password: password,
      data: {'full_name': fullName.trim()},
      emailRedirectTo: confirmationRedirect,
    );
    if (response.session == null && response.user == null) {
      throw const AuthActionException(
        'Registration did not complete; please try again',
      );
    }
    // Supabase may disguise a confirmed duplicate as a sessionless user with
    // explicitly empty identities. Invited accounts can also have no identities;
    // both represent an email already in use, not a newly created account.
    // A missing identities field is not evidence of a duplicate.
    if (response.session == null &&
        response.user?.identities?.isEmpty == true) {
      throw const AuthException(
        'User already registered',
        code: 'user_already_exists',
      );
    }
    return response;
  });

  Future<GoogleAuthResult> signInWithGoogle() => _googleAuth(signingUp: false);
  Future<GoogleAuthResult> signUpWithGoogle() => _googleAuth(signingUp: true);

  Future<GoogleAuthResult> _googleAuth({
    required bool signingUp,
  }) => _run(() async {
    if (hasSession) {
      throw const AuthActionException(
        'You are already signed in; link Google from Settings',
      );
    }
    if (kIsWeb) {
      throw const AuthActionException(
        'Use the mobile app for Google sign-in, or use email and password here',
      );
    }
    try {
      final credentials = await _googleAuthenticate();
      if (hasSession) {
        throw const AuthActionException(
          'The signed-in account changed; please retry',
        );
      }
      await _googleAccountCheck(credentials.idToken, signingUp: signingUp);
      if (hasSession) {
        throw const AuthActionException(
          'The signed-in account changed; please retry',
        );
      }
      final response = await auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: credentials.idToken,
        accessToken: credentials.accessToken,
      );
      if (response.session == null) {
        throw const AuthActionException(
          'Google sign-in did not complete; please retry',
        );
      }
      return GoogleAuthResult.authenticated;
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        return GoogleAuthResult.cancelled;
      }
      rethrow;
    }
  });

  Future<void> _sendEmail(
    String action,
    String email,
    Future<void> Function(String) send,
  ) => _run(() async {
    _validate(AuthValidation.email(email));
    final normalized = AuthValidation.normalizeEmail(email);
    final key = '$action:$normalized';
    final previous = _emailCooldowns[key];
    if (previous != null &&
        _now().difference(previous) < const Duration(seconds: 60)) {
      throw const AuthActionException(
        'Please wait one minute before requesting another email',
      );
    }
    await send(normalized);
    _emailCooldowns[key] = _now();
  });

  Future<void> resendVerification(String email) =>
      _sendEmail('verification', email, (email) async {
        await auth.resend(
          type: OtpType.signup,
          email: email,
          emailRedirectTo: confirmationRedirect,
        );
      });
  Future<void> sendPasswordReset(String email) => _sendEmail(
    'recovery',
    email,
    (email) => auth.resetPasswordForEmail(email, redirectTo: recoveryRedirect),
  );

  Future<void> updatePassword(String password) => _run(() async {
    _validate(AuthValidation.newPassword(password));
    if (!isRecovering) {
      throw const AuthActionException(
        'Open a valid password reset link before changing your password',
      );
    }
    try {
      await (_recoveryClient ?? auth).updateUser(
        UserAttributes(password: password),
      );
    } on AuthException catch (error) {
      if (error is AuthSessionMissingException ||
          const {
            'session_expired',
            'session_not_found',
            'bad_jwt',
          }.contains(error.code)) {
        await _finishPasswordRecovery();
      }
      rethrow;
    }
    await _finishPasswordRecovery();
  });

  Future<void> cancelPasswordRecovery() => _run(_finishPasswordRecovery);

  Future<void> _finishPasswordRecovery() async {
    if (_recoveryClient != null) {
      _discardNativeRecovery();
      notifyListeners();
    } else if (_recoveryUserId != null) {
      await _performSignOut();
    }
  }

  /// The SDK clears local state before contacting the logout endpoint.
  /// False means local logout succeeded but remote revocation was unconfirmed.
  Future<bool> signOut() async {
    if (_signOutFuture != null) return _signOutFuture!;
    final future = _run(_performSignOut);
    _signOutFuture = future;
    try {
      return await future;
    } finally {
      _signOutFuture = null;
    }
  }

  Future<bool> _performSignOut() async {
    var remoteConfirmed = true;
    try {
      await auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      if (auth.currentSession != null) rethrow;
      remoteConfirmed = false;
    } finally {
      _recoveryUserId = null;
      _discardNativeRecovery();
      notifyListeners();
    }
    await _clearLocalSession?.call();
    return remoteConfirmed;
  }

  @override
  void dispose() {
    _recoveryClient?.dispose();
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
