import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/router/app_router.dart';
import 'package:jm_notes/services/auth_service.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/fake_auth_client.dart';

void main() {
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
