import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/screens/auth/login_screen.dart';
import 'package:jm_notes/screens/auth/signup_screen.dart';
import 'package:jm_notes/screens/auth/forgot_password_screen.dart';
import 'package:jm_notes/screens/auth/update_password_screen.dart';
import 'package:jm_notes/services/auth_service.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/common/auth_form_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support/fake_auth_client.dart';

void main() {
  testWidgets('password starts hidden and eye icon reflects visibility', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AuthPasswordField(
            controller: controller,
            label: 'Password',
            validator: (_) => null,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'synthetic-password');
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).obscureText,
      true,
    );
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).obscureText,
      false,
    );
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).obscureText,
      true,
    );
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    expect(controller.text, 'synthetic-password');
  });

  Future<void> show(
    WidgetTester tester,
    Widget screen,
    FakeAuthClient auth, {
    double scale = 1,
  }) async {
    final service = AuthService(auth);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => screen),
        GoRoute(
          path: '/home',
          builder:
              (_, __) => const Scaffold(body: Text('Authenticated workspace')),
        ),
        GoRoute(path: '/auth/login', builder: (_, __) => const LoginScreen()),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(auth.events.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authServiceProvider.overrideWith((_) => service)],
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: router,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  for (final entry in [
    (screen: const LoginScreen(), emailIndex: 0, submit: 'Sign In'),
    (screen: const SignUpScreen(), emailIndex: 1, submit: 'Create Account'),
    (
      screen: const ForgotPasswordScreen(),
      emailIndex: 0,
      submit: 'Send Reset Link',
    ),
  ]) {
    testWidgets(
      '${entry.screen.runtimeType} waits for submission before validating',
      (tester) async {
        final auth = FakeAuthClient();
        await show(tester, entry.screen, auth);
        final email = find.byType(TextFormField).at(entry.emailIndex);
        await tester.enterText(email, 'abc');
        await tester.pumpAndSettle();
        expect(find.text('Enter a valid email address'), findsNothing);
        expect(find.text('Password is required'), findsNothing);
        // Moving focus away must not treat an unfinished address as a submission.
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(find.text('Enter a valid email address'), findsNothing);
        await tapText(tester, entry.submit);
        expect(find.text('Enter a valid email address'), findsOneWidget);
        expect(auth.passwordLogins + auth.signups + auth.resets, 0);
        await tester.enterText(email, 'abc@example.com');
        await tester.pumpAndSettle();
        expect(find.text('Enter a valid email address'), findsNothing);
        expect(auth.passwordLogins + auth.signups + auth.resets, 0);
      },
    );
  }

  for (final disguised in [false, true]) {
    testWidgets('duplicate signup stays on form (disguised: $disguised)', (
      tester,
    ) async {
      final auth = FakeAuthClient();
      if (disguised) {
        auth.signupResponse = AuthResponse(
          user: User.fromJson({
            ...testUser().toJson(),
            'identities': <dynamic>[],
          }),
        );
      } else {
        auth.error = const AuthException(
          'Duplicate',
          code: 'user_already_exists',
        );
      }
      await show(tester, const SignUpScreen(), auth);
      for (final input
          in [
            'Test User',
            'existing@example.com',
            'GoodPass8!',
            'GoodPass8!',
          ].asMap().entries) {
        await tester.enterText(
          find.byType(TextFormField).at(input.key),
          input.value,
        );
      }
      await tapText(tester, 'Create Account');
      expect(
        find.textContaining('An account with this email already exists'),
        findsOneWidget,
      );
      expect(find.text('Check your email'), findsNothing);
      expect(find.byType(TextFormField), findsNWidgets(4));
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'another@example.com',
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('An account with this email already exists'),
        findsNothing,
      );
    });
  }

  testWidgets('login validates input and offers resend for unverified email', (
    tester,
  ) async {
    final auth = FakeAuthClient();
    await show(tester, const LoginScreen(), auth);
    await tapText(tester, 'Sign In');
    expect(find.text('Email is required'), findsOneWidget);
    expect(auth.passwordLogins, 0);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'student+notes@example.education',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'existing-password',
    );
    auth.error = const AuthException('Unverified', code: 'email_not_confirmed');
    await tapText(tester, 'Sign In');
    expect(find.text('Resend verification email'), findsOneWidget);
    auth.error = null;
    await tapText(tester, 'Resend verification email');
    expect(auth.resends, 1);
    expect(find.textContaining('If verification is pending'), findsOneWidget);
  });
  testWidgets('signup confirms passwords then waits for email verification', (
    tester,
  ) async {
    final auth = FakeAuthClient();
    await show(tester, const SignUpScreen(), auth);
    await tester.enterText(find.byType(TextFormField).at(0), '陈俊');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'student@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'GoodPass8!');
    await tester.enterText(find.byType(TextFormField).at(3), 'Mismatch8!');
    await tester.pumpAndSettle();
    expect(find.text('Passwords do not match'), findsNothing);
    await tapText(tester, 'Create Account');
    expect(auth.signups, 0);
    expect(find.text('Passwords do not match'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(3), 'GoodPass8!');
    await tapText(tester, 'Create Account');
    expect(auth.signups, 1);
    expect(find.text('Check your email'), findsOneWidget);
    expect(
      find.textContaining('Open it on this device to confirm your email'),
      findsOneWidget,
    );
    expect(find.text('Authenticated workspace'), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Reset password'), findsNothing);
    expect(find.text('Already have an account? Sign in'), findsNothing);
    expect(find.text('Back to Sign In'), findsOneWidget);
    await tapText(tester, 'Resend verification email');
    expect(auth.resends, 1);
    await tapText(tester, 'Back to Sign In');
    expect(find.text('Welcome back'), findsOneWidget);
  });
  testWidgets('recovery response does not reveal whether an email exists', (
    tester,
  ) async {
    final auth = FakeAuthClient();
    await show(tester, const ForgotPasswordScreen(), auth);
    await tester.enterText(find.byType(TextFormField), 'someone@example.com');
    await tapText(tester, 'Send Reset Link');
    expect(auth.resets, 1);
    expect(find.textContaining('If an account is associated'), findsOneWidget);
  });
  testWidgets('invalid recovery route exposes no password form', (
    tester,
  ) async {
    await show(tester, const UpdatePasswordScreen(), FakeAuthClient());
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Request a new reset link'), findsOneWidget);
  });
  for (final screen in <Widget>[
    const LoginScreen(),
    const SignUpScreen(),
    const ForgotPasswordScreen(),
    const UpdatePasswordScreen(),
  ]) {
    testWidgets('${screen.runtimeType} fits narrow screen with large text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await show(tester, screen, FakeAuthClient(), scale: 2);
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 5; i++) {
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -240),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
