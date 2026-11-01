import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jm_notes/data/models.dart';
import 'package:jm_notes/main.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/providers/backup_provider.dart';
import 'package:jm_notes/router/app_router.dart';
import 'package:jm_notes/screens/settings/settings_screen.dart';
import 'package:jm_notes/screens/settings/appearance_sheets.dart';
import 'package:jm_notes/services/account_presentation.dart';
import 'package:jm_notes/services/auth_service.dart';
import 'package:jm_notes/services/google_account_service.dart';
import 'package:jm_notes/services/sync_preference_service.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/common/account_avatar.dart';
import 'package:jm_notes/widgets/common/jm_surface_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support/fake_auth_client.dart';

User settingsUser({
  String id = 'owner',
  bool google = true,
  String? photo,
  String? stalePhoto,
}) =>
    User.fromJson({
      'id': id,
      'aud': 'authenticated',
      'email': '$id@example.com',
      'created_at': '2026-09-20T00:00:00Z',
      'app_metadata': <String, dynamic>{},
      'user_metadata': {'full_name': 'Jun Quan', 'avatar_url': stalePhoto},
      'identities': [
        {
          'id': id,
          'identity_id': 'email-$id',
          'user_id': id,
          'provider': 'email',
          'identity_data': {'email': '$id@example.com'},
        },
        if (google)
          {
            'id': 'google-$id',
            'identity_id': 'google-$id',
            'user_id': id,
            'provider': 'google',
            'identity_data': {'email': '$id@gmail.com', 'picture': photo},
          },
      ],
    })!;

class PendingStatusService implements GoogleAccountService {
  final requests = <Completer<GoogleAccountStatus>>[];
  @override
  Future<GoogleAccountStatus> fetchStatus() {
    final request = Completer<GoogleAccountStatus>();
    requests.add(request);
    return request.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('photos require a Google identity and a valid HTTPS URL', () {
    expect(
      googleProfilePhoto(settingsUser(photo: 'https://example.com/photo')),
      'https://example.com/photo',
    );
    expect(
      googleProfilePhoto(
        settingsUser(
          google: false,
          stalePhoto: 'https://example.com/old-google-photo',
        ),
      ),
      isNull,
    );
    expect(
      googleProfilePhoto(settingsUser(photo: 'http://example.com/photo')),
      isNull,
    );
    expect(
      googleProfilePhoto(settingsUser(photo: 'https:missing-host')),
      isNull,
    );
    expect(
      googleProfilePhoto(
        settingsUser(stalePhoto: 'https://example.com/metadata-photo'),
      ),
      'https://example.com/metadata-photo',
    );
    expect(googleProfilePhoto(null), isNull);
  });

  test(
    'cached linkage survives refresh and offline errors without crossing accounts',
    () async {
      final active = StateProvider<User?>((ref) => settingsUser());
      final service = PendingStatusService();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => ref.watch(active)),
          googleAccountServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);
      container.listen(googleAccountDisplayProvider, (_, next) {});
      expect(container.read(googleAccountDisplayProvider)?.isLinked, isTrue);
      expect(service.requests.length, 1);
      service.requests.first.complete(
        const GoogleAccountStatus(
          isLinked: true,
          userId: 'owner',
          email: 'current@gmail.com',
        ),
      );
      await container.read(googleAccountStatusProvider.future);
      container.invalidate(googleAccountStatusProvider);
      expect(
        container.read(googleAccountDisplayProvider)?.email,
        'current@gmail.com',
      );
      final failed = container.read(googleAccountStatusProvider.future);
      service.requests.last.completeError(StateError('offline'));
      await expectLater(failed, throwsStateError);
      expect(
        container.read(googleAccountDisplayProvider)?.email,
        'current@gmail.com',
      );

      container.invalidate(googleAccountStatusProvider);
      container.read(googleAccountDisplayProvider);
      final previousRequest = service.requests.last;
      container.read(active.notifier).state = settingsUser(
        id: 'second',
        google: false,
      );
      expect(container.read(googleAccountDisplayProvider)?.userId, 'second');
      expect(container.read(googleAccountDisplayProvider)?.isLinked, isFalse);
      previousRequest.complete(
        const GoogleAccountStatus(
          isLinked: true,
          userId: 'owner',
          email: 'must-not-leak@gmail.com',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(googleAccountDisplayProvider)?.isLinked, isFalse);
      container.read(active.notifier).state = null;
      expect(container.read(googleAccountDisplayProvider), isNull);
    },
  );

  testWidgets('app preloads status and refreshes before Settings opens', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await SyncPreferenceService.instance.initializeForUser('owner');
    final service = PendingStatusService();
    final auth = FakeAuthClient()..currentSession = testSession('owner');
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const Scaffold(body: Text('Documents')),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsScreen(),
        ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWith((ref) => settingsUser()),
        authServiceProvider.overrideWith((ref) => AuthService(auth)),
        appRouterProvider.overrideWithValue(router),
        backupControllerProvider.overrideWith((ref) => null),
        profileProvider.overrideWith((ref) async => null),
        googleAccountServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(router.dispose);
    addTearDown(auth.events.close);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const JMNotesApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    expect(service.requests.length, 1);
    service.requests.first.complete(
      const GoogleAccountStatus(
        isLinked: true,
        userId: 'owner',
        email: 'owner@gmail.com',
        emailSignInEmail: 'owner@example.com',
      ),
    );
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(service.requests.length, 2);
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.text('Linked with Google'), findsOneWidget);
    expect(find.text('Checking status…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    service.requests.last.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.text('Linked with Google'), findsOneWidget);
    expect(find.text('Status unavailable'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'fresh identity photo and unlink override older session metadata',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final service = PendingStatusService();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith(
            (ref) => settingsUser(photo: 'https://example.com/old-photo'),
          ),
          profileProvider.overrideWith((ref) async => null),
          syncEnabledProvider.overrideWith((ref) => true),
          googleAccountServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<AccountAvatar>(find.byType(AccountAvatar)).photoUrl,
        'https://example.com/old-photo',
      );
      service.requests.first.complete(
        const GoogleAccountStatus(
          isLinked: true,
          userId: 'owner',
          email: 'owner@gmail.com',
          photoUrl: 'https://example.com/fresh-photo',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<AccountAvatar>(find.byType(AccountAvatar)).photoUrl,
        'https://example.com/fresh-photo',
      );
      container.invalidate(googleAccountStatusProvider);
      container.read(googleAccountStatusProvider);
      await tester.pump();
      service.requests.last.complete(
        const GoogleAccountStatus(isLinked: false, userId: 'owner'),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<AccountAvatar>(find.byType(AccountAvatar)).photoUrl,
        isNull,
      );
      expect(find.text('Not linked'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  final boundary = GlobalKey();
  Future<void> render(WidgetTester tester, String name) async {
    if (Platform.environment['SETTINGS_PREVIEW'] != '1') return;
    await tester.runAsync(() async {
      final image = await (boundary.currentContext!.findRenderObject()!
              as RenderRepaintBoundary)
          .toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        'build/settings-$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> mount(
    WidgetTester tester, {
    bool dark = false,
    double scale = 1,
    Size size = const Size(390, 844),
    User? user,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final account = user ?? settingsUser();
    await SyncPreferenceService.instance.initializeForUser(account.id);
    await SyncPreferenceService.instance.setByUser(true);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (Platform.environment['SETTINGS_PREVIEW'] == '1') {
      await tester.runAsync(() async {
        for (final family in ['Inter', 'Roboto']) {
          await (FontLoader(family)..addFont(
            rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
          )).load();
        }
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          currentUserProvider.overrideWith((ref) => account),
          profileProvider.overrideWith((ref) async => null),
          googleAccountStatusProvider.overrideWith(
            (ref) async => GoogleAccountStatus.fromIdentities(
              account.identities!,
              userId: account.id,
            ),
          ),
          foldersProvider.overrideWith((ref) => Stream.value([])),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: RepaintBoundary(key: boundary, child: child!),
              ),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'email account uses a standard icon; failed Google photo falls back',
    (tester) async {
      await mount(
        tester,
        user: settingsUser(
          google: false,
          stalePhoto: 'https://example.com/removed-photo',
        ),
      );
      expect(
        tester.widget<AccountAvatar>(find.byType(AccountAvatar)).photoUrl,
        isNull,
      );
      expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
      await mount(
        tester,
        user: settingsUser(photo: 'https://example.com/photo'),
      );
      expect(
        tester.widget<AccountAvatar>(find.byType(AccountAvatar)).photoUrl,
        'https://example.com/photo',
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'settings and appearance pickers fit dark=$dark scale=$scale',
        (tester) async {
          await mount(
            tester,
            dark: dark,
            scale: scale,
            size: scale == 1 ? const Size(390, 844) : const Size(320, 568),
          );
          expect(
            find.byType(JMSurfaceCard),
            findsOneWidget,
            reason: 'Only Google linkage retains a card',
          );
          expect(find.text('Checking status…'), findsNothing);
          await render(tester, 'overview-$dark-$scale');
          await tester.scrollUntilVisible(find.text('Theme'), 200);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Theme'));
          await tester.pumpAndSettle();
          expect(find.byType(ThemePickerSheet), findsOneWidget);
          expect(tester.takeException(), isNull);
          await render(tester, 'theme-$dark-$scale');
          await tester.ensureVisible(
            find.byKey(const ValueKey('theme_choice_dark')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('theme_choice_dark')));
          await tester.pumpAndSettle();
          expect(SyncPreferenceService.instance.themeMode, AppThemeMode.dark);
          await tester.scrollUntilVisible(find.text('Text size'), 200);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Text size'));
          await tester.pumpAndSettle();
          expect(find.byType(TextSizePickerSheet), findsOneWidget);
          expect(tester.takeException(), isNull);
          await render(tester, 'text-$dark-$scale');
          await tester.ensureVisible(
            find.byKey(const ValueKey('text_size_choice_large')),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('text_size_choice_large')),
          );
          await tester.pumpAndSettle();
          expect(SyncPreferenceService.instance.uiTextScale, UiTextScale.large);
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('settings_auto_sync')),
            200,
          );
          await tester.pumpAndSettle();
          await render(tester, 'sync-$dark-$scale');
          await tester.tap(find.byKey(const ValueKey('settings_auto_sync')));
          await tester.pumpAndSettle();
          expect(SyncPreferenceService.instance.isEnabled, isFalse);
          expect(
            tester
                .widget<Switch>(
                  find.byKey(const ValueKey('settings_auto_sync')),
                )
                .value,
            isFalse,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
