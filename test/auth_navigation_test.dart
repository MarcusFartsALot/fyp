import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/router/app_router.dart';
import 'package:jm_notes/services/auth_link_handler.dart';
import 'package:jm_notes/services/auth_service.dart';
import 'package:jm_notes/services/secure_auth_storage.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/fake_auth_client.dart';

void main() {
  for (final resent in [false, true]) {
    testWidgets('signup confirmation stays signed out (resent: $resent)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final pkceStorage = SecurePkceStorage(projectRef: 'project');
      await pkceStorage.setItem(
        key: 'supabase.auth.token-code-verifier',
        value: 'test-verifier',
      );
      final auth = FakeAuthClient();
      final service = AuthService(auth);
      final container = ProviderContainer(
        overrides: [authServiceProvider.overrideWith((_) => service)],
      );
      addTearDown(container.dispose);
      addTearDown(auth.events.close);
      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      router.go('/auth/email-confirmed');
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);

      final user = {
        ...testUser().toJson(),
        'email_confirmed_at': '2026-12-02T00:00:00Z',
      };
      final requests = <String>[];
      final handler = AuthLinkHandler(
        service,
        createLinkClient:
            () => GoTrueClient(
              url: 'https://example.supabase.co/auth/v1',
              asyncStorage: pkceStorage,
              autoRefreshToken: false,
              httpClient: MockClient((request) async {
                final action = request.url.pathSegments.last;
                requests.add(action);
                if (action == 'logout') {
                  expect(request.url.queryParameters['scope'], 'local');
                  return http.Response('', 204);
                }
                if (action == 'token') {
                  expect(
                    jsonDecode(request.body)['code_verifier'],
                    'test-verifier',
                  );
                  return http.Response(
                    jsonEncode({...testSession().toJson(), 'user': user}),
                    200,
                  );
                }
                expect(request.headers['authorization'], 'Bearer test-token');
                return http.Response(jsonEncode(user), 200);
              }),
            ),
      );
      final link = Uri.parse(
        resent
            ? 'jmnotes://auth-callback#access_token=test-token&type=signup'
            : 'jmnotes://auth-callback?code=test-code',
      );
      await handler.handle(link);
      await handler.handle(link);
      await tester.pumpAndSettle();
      expect(requests, [resent ? 'user' : 'token', 'logout']);
      expect(find.text('Email confirmed'), findsOneWidget);
      expect(auth.currentSession, isNull);
      expect(auth.callbacks, 0);
      await tester.tap(find.text('Back to Sign In'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);

      await handler.handle(
        Uri.parse(
          'jmnotes://auth-callback#error=access_denied&error_code=otp_expired',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Could not open account link'), findsOneWidget);
      expect(find.text('Email confirmed'), findsNothing);
    });
  }

  for (final action in ['update password', 'cancel', 'reject signup code']) {
    testWidgets('native recovery stays separate from login: $action', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final pkceStorage = SecurePkceStorage(projectRef: 'project');
      await pkceStorage.setItem(
        key: 'supabase.auth.token-code-verifier',
        value:
            action == 'reject signup code'
                ? 'test-verifier'
                : 'test-verifier/passwordRecovery',
      );
      final auth = FakeAuthClient();
      final service = AuthService(auth);
      final container = ProviderContainer(
        overrides: [authServiceProvider.overrideWith((_) => service)],
      );
      addTearDown(container.dispose);
      addTearDown(auth.events.close);
      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      final requests = <String>[];
      final recoverySession = testSession('recovering-user');
      final handler = AuthLinkHandler(
        service,
        createLinkClient:
            () => GoTrueClient(
              url: 'https://example.supabase.co/auth/v1',
              asyncStorage: pkceStorage,
              autoRefreshToken: false,
              httpClient: MockClient((request) async {
                final endpoint = request.url.pathSegments.last;
                requests.add(endpoint);
                switch (endpoint) {
                  case 'token':
                    expect(
                      jsonDecode(request.body)['code_verifier'],
                      'test-verifier',
                    );
                    return http.Response(
                      jsonEncode(recoverySession.toJson()),
                      200,
                    );
                  case 'user':
                    expect(request.method, 'PUT');
                    expect(
                      request.headers['authorization'],
                      'Bearer test-token',
                    );
                    expect(jsonDecode(request.body)['password'], 'GoodPass8!');
                    return http.Response(
                      jsonEncode(recoverySession.user.toJson()),
                      200,
                    );
                  case 'logout':
                    expect(request.url.queryParameters['scope'], 'local');
                    return http.Response('', 204);
                  default:
                    throw StateError('Unexpected Auth request');
                }
              }),
            ),
      );
      final link = Uri.parse('jmnotes://reset-password?code=test-code');
      await handler.handle(link);
      await handler.handle(link);
      await tester.pumpAndSettle();
      expect(auth.currentSession, isNull);
      expect(auth.callbacks, 0);
      if (action == 'reject signup code') {
        expect(find.text('Could not open account link'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
        expect(requests, ['token', 'logout']);
        return;
      }

      expect(find.text('Create new password'), findsOneWidget);
      expect(find.byTooltip('Show password'), findsNWidgets(2));
      router.go('/home');
      await tester.pumpAndSettle();
      expect(find.text('Create new password'), findsOneWidget);
      if (action == 'update password') {
        await tester.enterText(find.byType(TextFormField).at(0), 'GoodPass8!');
        await tester.enterText(find.byType(TextFormField).at(1), 'WrongPass8!');
        await tester.ensureVisible(find.text('Update Password'));
        await tester.tap(find.text('Update Password'));
        await tester.pumpAndSettle();
        expect(find.text('Passwords do not match'), findsOneWidget);
        expect(requests, ['token']);
        await tester.enterText(find.byType(TextFormField).at(1), 'GoodPass8!');
        await tester.ensureVisible(find.text('Update Password'));
        await tester.tap(find.text('Update Password'));
        await tester.pumpAndSettle();
        expect(requests, ['token', 'user', 'logout']);
        expect(find.text('Password updated'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
      }
      await tester.ensureVisible(find.text('Back to Sign In'));
      await tester.tap(find.text('Back to Sign In'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      expect(auth.updates, 0);
      expect(auth.currentSession, isNull);
      expect(service.isRecovering, false);
      if (action == 'cancel') expect(requests, ['token', 'logout']);
    });
  }

  for (final offline in [false, true]) {
    testWidgets(
      'settings logout returns quietly to login (offline: $offline)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final auth = FakeAuthClient()..currentSession = testSession();
        if (offline) auth.logoutError = Exception('synthetic network failure');
        var cleared = false;
        final service = AuthService(
          auth,
          clearLocalSession: () async {
            cleared = true;
          },
        );
        final container = ProviderContainer(
          overrides: [
            authServiceProvider.overrideWith((_) => service),
            currentUserProvider.overrideWith((ref) {
              ref.watch(authStateProvider);
              return ref.read(authServiceProvider).auth.currentUser;
            }),
            profileProvider.overrideWith((_) async => null),
            googleAccountStatusProvider.overrideWith((_) async => null),
            homePagesProvider.overrideWith((_) => Stream.value([])),
            foldersProvider.overrideWith((_) => Stream.value([])),
            isOnlineProvider.overrideWith((_) => Stream.value(!offline)),
            syncErrorProvider.overrideWith((_) => const Stream.empty()),
            syncEnabledProvider.overrideWith((_) => false),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(auth.events.close);
        final router = container.read(appRouterProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.lightTheme,
              routerConfig: router,
            ),
          ),
        );
        router.go('/settings');
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Sign Out'), 200);
        await Scrollable.ensureVisible(
          tester.element(find.text('Sign Out')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sign Out'));
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/auth/login');
        expect(auth.currentSession, isNull);
        expect(cleared, isTrue);
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('protected routes follow sign-in, recovery and sign-out events', (
    tester,
  ) async {
    final auth = FakeAuthClient();
    final service = AuthService(auth);
    final container = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWith((_) => service),
        currentUserProvider.overrideWith((ref) {
          ref.watch(authStateProvider);
          return ref.read(authServiceProvider).auth.currentUser;
        }),
        profileProvider.overrideWith((_) async => null),
        googleAccountStatusProvider.overrideWith((_) async => null),
        homePagesProvider.overrideWith((_) => Stream.value([])),
        foldersProvider.overrideWith((_) => Stream.value([])),
        isOnlineProvider.overrideWith((_) => Stream.value(true)),
        syncErrorProvider.overrideWith((_) => const Stream.empty()),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(auth.events.close);
    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/auth/login');
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/auth/login');
    auth.currentSession = testSession();
    auth.emit(AuthChangeEvent.signedIn);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/home');
    for (var attempt = 0; attempt < 3; attempt++) {
      auth.events.addError(AuthRetryableFetchException(message: 'offline'));
      await tester.pump(const Duration(seconds: 10));
      expect(router.routeInformationProvider.value.uri.path, '/home');
      expect(find.text('Could not open account link'), findsNothing);
    }
    auth.emit(AuthChangeEvent.tokenRefreshed);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/home');
    auth.emit(AuthChangeEvent.passwordRecovery);
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      '/auth/update-password',
    );
    router.go('/home');
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      '/auth/update-password',
    );
    await service.signOut();
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/auth/login');
    service.reportCallbackError(
      const AuthException('Expired', code: 'otp_expired'),
    );
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      '/auth/callback-error',
    );
    await tester.tap(find.text('Back to Sign In'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/auth/login');
    expect(tester.takeException(), isNull);
  });
}
