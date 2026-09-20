import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/models.dart';
import 'package:jm_notes/main.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/providers/backup_provider.dart';
import 'package:jm_notes/router/app_router.dart';
import 'package:jm_notes/services/auth_service.dart';
import 'package:jm_notes/services/sync_preference_service.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/theme/app_text_scaler.dart';
import 'package:jm_notes/widgets/common/jm_logo.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support/fake_auth_client.dart';

double contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return ((first > second ? first : second) + 0.05) /
      ((first > second ? second : first) + 0.05);
}

void main() {
  test('text size preserves the system nonlinear accessibility curve', () {
    const system = _NonlinearTestScaler();
    const adjusted = AppTextScaler(system, 1.15);
    expect(adjusted.scale(12), closeTo(system.scale(12) * 1.15, 0.001));
    expect(adjusted.scale(40), closeTo(system.scale(40) * 1.15, 0.001));
    expect(adjusted.scale(12) / 12, isNot(adjusted.scale(40) / 40));
  });

  testWidgets(
    'system theme reacts live and explicit device choices survive account changes',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = SyncPreferenceService.instance;
      await preferences.initializeForUser(null);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final auth = FakeAuthClient();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith(
            (ref) => ref.watch(authServiceProvider).auth.currentUser,
          ),
          authServiceProvider.overrideWith((_) => AuthService(auth)),
          backupControllerProvider.overrideWith((_) => null),
          libraryAvatarProvider.overrideWith((_) async => null),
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
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const JMNotesApp(),
        ),
      );
      await tester.pumpAndSettle();
      final title = find.text('Welcome back');
      expect(Theme.of(tester.element(title)).brightness, Brightness.dark);
      expect(
        MediaQuery.textScalerOf(tester.element(title)).scale(16),
        closeTo(22.4, 0.001),
      );
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(title)).brightness, Brightness.light);
      auth.currentSession = testSession();
      auth.emit(AuthChangeEvent.signedIn);
      await tester.pumpAndSettle();
      final router = container.read(appRouterProvider);
      router.go('/settings');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Theme'), 200);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();
      final darkChoice = find.byKey(const ValueKey('theme_choice_dark'));
      await tester.ensureVisible(darkChoice);
      await tester.tap(darkChoice);
      await tester.pumpAndSettle();
      expect(preferences.themeMode, AppThemeMode.dark);
      await tester.scrollUntilVisible(find.text('Text size'), 200);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Text size'));
      await tester.pumpAndSettle();
      final largeChoice = find.byKey(const ValueKey('text_size_choice_large'));
      await tester.ensureVisible(largeChoice);
      await tester.tap(largeChoice);
      await tester.pumpAndSettle();
      expect(preferences.uiTextScale, UiTextScale.large);
      await container.read(authServiceProvider).signOut();
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(title)).brightness, Brightness.dark);
      expect(
        MediaQuery.textScalerOf(tester.element(title)).scale(16),
        closeTo(22.4 * 1.15, 0.001),
      );
      auth.currentSession = testSession('second-user');
      auth.emit(AuthChangeEvent.signedIn);
      await tester.pumpAndSettle();
      expect(preferences.themeMode, AppThemeMode.dark);
      expect(preferences.uiTextScale, UiTextScale.large);
      expect(preferences.pendingRemoteValues, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test(
    'dark text, links, buttons and validation colors have readable contrast',
    () {
      final theme = AppTheme.darkTheme;
      final scheme = theme.colorScheme;
      for (final pair in [
        (scheme.onSurface, theme.scaffoldBackgroundColor),
        (AppColors.textSecondaryDark, theme.scaffoldBackgroundColor),
        (scheme.primary, theme.scaffoldBackgroundColor),
        (scheme.onPrimary, scheme.primary),
        (scheme.onSurface, theme.inputDecorationTheme.fillColor!),
        (scheme.error, theme.inputDecorationTheme.fillColor!),
        (scheme.onErrorContainer, scheme.errorContainer),
      ]) {
        expect(contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
      }
    },
  );

  testWidgets(
    'actual app keeps dark appearance through logout and auth navigation',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = SyncPreferenceService.instance;
      await preferences.initializeForUser('original-user');
      await preferences.setThemeModeByUser(AppThemeMode.dark);
      await preferences.setUiTextScaleByUser(UiTextScale.large);
      final auth = FakeAuthClient()..currentSession = testSession();
      final service = AuthService(auth);
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith(
            (ref) => ref.watch(authServiceProvider).auth.currentUser,
          ),
          authServiceProvider.overrideWith((_) => service),
          backupControllerProvider.overrideWith((_) => null),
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
          child: const JMNotesApp(),
        ),
      );
      await tester.pumpAndSettle();
      await service.signOut();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/auth/login');
      expect(container.read(appThemeModeProvider), AppThemeMode.dark);
      expect(container.read(uiTextScaleProvider), UiTextScale.large);
      for (final route in [
        '/auth/login',
        '/auth/signup',
        '/auth/forgot-password',
        '/auth/update-password',
        '/auth/callback-error',
      ]) {
        router.go(route);
        await tester.pumpAndSettle();
        final logo = find.byType(JMLogoWidget);
        final theme = Theme.of(tester.element(logo));
        expect(theme.brightness, Brightness.dark);
        expect(theme.scaffoldBackgroundColor, AppColors.backgroundDark);
        final rich = tester.widget<RichText>(
          find.descendant(of: logo, matching: find.byType(RichText)).last,
        );
        final spans = (rich.text as TextSpan).children!.cast<TextSpan>();
        for (final span in spans) {
          expect(
            contrast(span.style!.color!, theme.scaffoldBackgroundColor),
            greaterThanOrEqualTo(4.5),
          );
        }
        final overlays = tester
            .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
              find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            );
        expect(
          overlays.any(
            (region) =>
                region.value.statusBarIconBrightness == Brightness.light,
          ),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      }
      router.go('/auth/signup');
      await tester.pumpAndSettle();
      for (final entry
          in [
            'Test User',
            'new@example.com',
            'GoodPass8!',
            'GoodPass8!',
          ].asMap().entries) {
        await tester.enterText(
          find.byType(TextFormField).at(entry.key),
          entry.value,
        );
      }
      await tester.ensureVisible(find.text('Create Account'));
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      expect(find.text('Check your email'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.text('Check your email'))).brightness,
        Brightness.dark,
      );
      // Light can still be selected and propagates to the same signed-out screen.
      await preferences.setThemeModeByUser(AppThemeMode.light);
      container.read(appThemeModeProvider.notifier).state =
          preferences.themeMode;
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('Check your email'))).brightness,
        Brightness.light,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

class _NonlinearTestScaler extends TextScaler {
  const _NonlinearTestScaler();
  @override
  double scale(double fontSize) => fontSize * (fontSize < 20 ? 1.8 : 1.3);
  @override
  double get textScaleFactor => 1.8;
}
