import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:jm_notes/services/auth_service.dart';
import 'package:jm_notes/services/auth_errors.dart';
import 'package:jm_notes/services/auth_validation.dart';
import 'package:jm_notes/services/auth_link_handler.dart';
import 'package:jm_notes/services/google_account_service.dart';
import 'package:jm_notes/services/google_registration_policy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support/fake_auth_client.dart';

void main() {
  late FakeAuthClient auth;
  late AuthService service;
  var now = DateTime.utc(2026, 9, 9);
  bool linked = true;
  bool emailAccount = true;
  bool checkUnavailable = false;
  final intents = <bool>[];
  setUp(() {
    linked = true;
    emailAccount = true;
    checkUnavailable = false;
    intents.clear();
    auth = FakeAuthClient();
    service = AuthService(
      auth,
      now: () => now,
      googleAccountCheck: (token, {required signingUp}) async {
        expect(token, 'google-id');
        intents.add(signingUp);
        if (checkUnavailable) {
          throw const AuthActionException('Verification unavailable');
        }
        GoogleRegistrationPolicy.validate(
          linked: linked,
          emailAccount: emailAccount,
          signingUp: signingUp,
        );
      },
      googleAuthenticate:
          () async => const GoogleCredentials(
            idToken: 'google-id',
            accessToken: 'google-access',
            email: 'different@gmail.com',
            fullName: 'Google Name',
          ),
    );
  });
  tearDown(() async {
    service.dispose();
    await auth.events.close();
  });

  test(
    'login rejects a new Google identity without authenticating or creating a user',
    () async {
      linked = false;
      emailAccount = false;
      await expectLater(
        service.signInWithGoogle(),
        throwsA(isA<AuthActionException>()),
      );
      expect(auth.googleLogins, 0);
      expect(auth.signups, 0);
      expect(service.hasSession, false);
      expect(intents, [false]);
    },
  );
  test(
    'Google signup creates an account only through the signup intent',
    () async {
      linked = false;
      emailAccount = false;
      expect(await service.signUpWithGoogle(), GoogleAuthResult.authenticated);
      expect(auth.googleLogins, 1);
      expect(intents, [true]);
    },
  );
  test('Google signup redirects existing Google users to login', () async {
    await expectLater(
      service.signUpWithGoogle(),
      throwsA(isA<AuthActionException>()),
    );
    expect(auth.googleLogins, 0);
  });
  test('existing email-only account must explicitly link Google', () async {
    linked = false;
    await expectLater(
      service.signInWithGoogle(),
      throwsA(isA<AuthActionException>()),
    );
    await expectLater(
      service.signUpWithGoogle(),
      throwsA(isA<AuthActionException>()),
    );
    expect(auth.googleLogins, 0);
  });
  test(
    'unavailable verification cannot fall back to automatic signup',
    () async {
      checkUnavailable = true;
      await expectLater(
        service.signInWithGoogle(),
        throwsA(isA<AuthActionException>()),
      );
      expect(auth.googleLogins, 0);
      expect(service.hasSession, false);
    },
  );

  test(
    'email supports plus addressing and long domains; names support Unicode',
    () {
      for (final email in [
        'student+notes@university.education',
        'a.b@example.com',
        ' A@EXAMPLE.COM ',
      ]) {
        expect(AuthValidation.email(email), isNull);
      }
      for (final email in [
        '',
        'a..b@example.com',
        '.a@example.com',
        'a@-example.com',
        'a@localhost',
        'a @example.com',
      ]) {
        expect(AuthValidation.email(email), isNotNull);
      }
      expect(AuthValidation.name('陈俊'), isNull);
      expect(AuthValidation.name('A'), isNull);
      expect(AuthValidation.name('  '), isNotNull);
    },
  );
  test(
    'new passwords follow portfolio; login accepts existing passwords unchanged',
    () async {
      expect(AuthValidation.newPassword('GoodPass8!'), isNull);
      for (final value in [
        'short',
        'lowercase8!',
        'UPPERCASE8!',
        'NoNumbers!',
        'NoSpecial8',
      ]) {
        expect(AuthValidation.newPassword(value), isNotNull);
      }
      expect(
        AuthValidation.confirmPassword('different', 'GoodPass8!'),
        isNotNull,
      );
      await service.signIn(
        email: ' OWNER@EXAMPLE.COM ',
        password: ' old password ',
      );
      expect(auth.sentEmail, 'owner@example.com');
      expect(auth.sentPassword, ' old password ');
    },
  );
  test('invalid registration never reaches Auth', () async {
    await expectLater(
      service.signUp(email: 'bad', password: 'weak', fullName: ''),
      throwsA(isA<AuthActionException>()),
    );
    expect(auth.signups, 0);
  });
  test('registration without a session waits for verification', () async {
    final response = await service.signUp(
      email: ' STUDENT@EXAMPLE.COM ',
      password: 'GoodPass8!',
      fullName: ' 陈俊 ',
    );
    expect(response.session, isNull);
    expect(service.hasSession, false);
    expect(auth.sentMetadata, {'full_name': '陈俊'});
  });
  test(
    'duplicate account errors remain actionable without public lookup',
    () async {
      auth.error = const AuthException(
        'Duplicate',
        code: 'user_already_exists',
      );
      await expectLater(
        service.signUp(
          email: 'a@example.com',
          password: 'GoodPass8!',
          fullName: 'A',
        ),
        throwsA(isA<AuthException>()),
      );
      expect(authErrorMessage(auth.error!), contains('already exists'));
    },
  );
  test(
    'empty registration response does not claim a verification email was sent',
    () async {
      auth.signupResponse = AuthResponse();
      await expectLater(
        service.signUp(
          email: 'student@example.com',
          password: 'GoodPass8!',
          fullName: 'Test',
        ),
        throwsA(isA<AuthActionException>()),
      );
      expect(service.hasSession, false);
    },
  );
  test('five credential failures cause a temporary client cooldown', () async {
    auth.error = const AuthException(
      'Bad credentials',
      code: 'invalid_credentials',
    );
    for (var i = 0; i < 5; i++) {
      await expectLater(
        service.signIn(email: 'a@example.com', password: 'wrong'),
        throwsA(isA<AuthException>()),
      );
    }
    auth.error = null;
    await expectLater(
      service.signIn(email: 'a@example.com', password: 'right'),
      throwsA(isA<AuthActionException>()),
    );
    expect(auth.passwordLogins, 5);
    now = now.add(const Duration(seconds: 31));
    await service.signIn(email: 'a@example.com', password: 'right');
    expect(auth.passwordLogins, 6);
  });
  test(
    'repeated submit cannot create concurrent authentication requests',
    () async {
      auth.pendingLogin = Completer<AuthResponse>();
      final pending = service.signIn(
        email: 'a@example.com',
        password: 'password',
      );
      await expectLater(
        service.signInWithGoogle(),
        throwsA(isA<AuthActionException>()),
      );
      auth.pendingLogin!.complete(AuthResponse(session: testSession()));
      await pending;
      expect(auth.passwordLogins, 1);
      expect(auth.googleLogins, 0);
    },
  );
  test(
    'Google authenticates the original linked ID, not its Google email',
    () async {
      expect(await service.signInWithGoogle(), GoogleAuthResult.authenticated);
      expect(auth.currentUser!.id, 'original-user');
      expect(auth.currentUser!.email, 'owner@example.com');
      expect(auth.signups, 0);
    },
  );
  test('Google cancellation does not authenticate', () async {
    final cancelled = AuthService(
      auth,
      googleAuthenticate:
          () async =>
              throw const GoogleSignInException(
                code: GoogleSignInExceptionCode.canceled,
              ),
    );
    addTearDown(cancelled.dispose);
    expect(await cancelled.signInWithGoogle(), GoogleAuthResult.cancelled);
    expect(service.hasSession, false);
  });
  test('reset and resend enforce email cooldowns', () async {
    await service.sendPasswordReset(' A@EXAMPLE.COM ');
    await expectLater(
      service.sendPasswordReset('a@example.com'),
      throwsA(isA<AuthActionException>()),
    );
    await service.resendVerification('a@example.com');
    await expectLater(
      service.resendVerification('a@example.com'),
      throwsA(isA<AuthActionException>()),
    );
    expect(auth.resets, 1);
    expect(auth.resends, 1);
  });
  test('ordinary sessions cannot use the reset-password action', () async {
    auth.currentSession = testSession();
    await expectLater(
      service.updatePassword('GoodPass8!'),
      throwsA(isA<AuthActionException>()),
    );
    expect(auth.updates, 0);
    auth.emit(AuthChangeEvent.passwordRecovery);
    await service.updatePassword('GoodPass8!');
    expect(auth.updates, 1);
    expect(service.isRecovering, false);
  });
  test(
    'cold-start callback is handled after service subscribes and only once',
    () async {
      final handler = AuthLinkHandler(service);
      final uri = Uri.parse('jmnotes://reset-password?code=test-code');
      await handler.handle(uri);
      await handler.handle(uri);
      expect(auth.callbacks, 1);
      expect(service.isRecovering, true);
      await handler.handle(Uri.parse('other://reset-password?code=ignored'));
      expect(auth.callbacks, 1);
    },
  );
  test(
    'invalid callback displays a safe error without a recovery grant',
    () async {
      auth.error = const AuthException('Expired token', code: 'otp_expired');
      await AuthLinkHandler(
        service,
      ).handle(Uri.parse('jmnotes://reset-password?code=expired'));
      expect(service.isRecovering, false);
      expect(service.callbackError, contains('expired'));
    },
  );
  test('background refresh errors preserve an expired saved session', () {
    auth.currentSession = testSession()..expiresAt = 1;
    var notifications = 0;
    service.addListener(() => notifications++);
    for (var i = 0; i < 3; i++) {
      auth.events.addError(AuthRetryableFetchException(message: 'offline'));
    }
    expect(service.hasSession, isTrue);
    expect(service.callbackError, isNull);
    expect(notifications, 0);
  });
  test('background errors do not revoke a confirmed recovery flow', () {
    auth.currentSession = testSession();
    auth.emit(AuthChangeEvent.passwordRecovery);
    auth.events.addError(AuthRetryableFetchException(message: 'offline'));
    expect(service.isRecovering, isTrue);
    expect(service.callbackError, isNull);
    auth.currentSession = null;
    auth.emit(AuthChangeEvent.signedOut);
    expect(service.hasSession, isFalse);
    expect(service.isRecovering, isFalse);
  });
  test(
    'offline logout still clears local state and persisted credentials',
    () async {
      auth.currentSession = testSession();
      auth.logoutError = Exception('offline');
      var cleared = false;
      final local = AuthService(
        auth,
        clearLocalSession: () async => cleared = true,
      );
      addTearDown(local.dispose);
      expect(await local.signOut(), false);
      expect(auth.currentSession, isNull);
      expect(cleared, true);
    },
  );
  test('raw authentication responses are never shown to users', () {
    expect(
      authErrorMessage(const AuthException('secret-server-detail')),
      isNot(contains('secret-server-detail')),
    );
  });
}
