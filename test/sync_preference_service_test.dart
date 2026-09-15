import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/models.dart';
import 'package:jm_notes/services/sync_preference_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'appearance survives logout and signed-out startup without carrying account sync flags',
    () async {
      SharedPreferences.setMockInitialValues({
        'profile_theme_mode_appearance-user': 'dark',
        'profile_text_scale_appearance-user': 'large',
        'cloud_sync_enabled_appearance-user': false,
      });
      final service = SyncPreferenceService.instance;
      await service.initializeForUser('appearance-user');
      await service.initializeForUser(null);
      expect(service.themeMode, AppThemeMode.dark);
      expect(service.uiTextScale, UiTextScale.large);
      expect(service.activeUserId, isNull);
      expect(service.isEnabled, isTrue);
      expect(service.pendingRemoteValues, isEmpty);
      final stored = await SharedPreferences.getInstance();
      expect(stored.getString('device_theme_mode'), 'dark');
      // Reload the saved signed-out values instead of relying on retained memory.
      await service.initializeForUser('another-user');
      expect(service.themeMode, AppThemeMode.dark);
      await service.initializeForUser('appearance-user');
      await service.initializeForUser(null);
      expect(service.themeMode, AppThemeMode.dark);
      await service.setThemeModeByUser(AppThemeMode.light);
      await service.initializeForUser(null);
      expect(service.themeMode, AppThemeMode.light);
      expect(service.pendingRemoteValues, isEmpty);
      await service.initializeForUser('appearance-user');
      expect(service.themeMode, AppThemeMode.light);
    },
  );

  test('sync preference defaults on and persists per user', () async {
    SharedPreferences.setMockInitialValues({});
    final service = SyncPreferenceService.instance;

    await service.initializeForUser('user-a');
    expect(service.isEnabled, isTrue);
    expect(service.canSync(), isTrue);

    await service.setByUser(false);
    await service.setThemeModeByUser(AppThemeMode.dark);
    await service.setUiTextScaleByUser(UiTextScale.large);
    expect(service.isEnabled, isFalse);
    expect(service.themeMode, AppThemeMode.dark);
    expect(service.uiTextScale, UiTextScale.large);
    expect(service.canSync(), isFalse);
    expect(service.canSync(manual: true), isTrue);
    expect(service.hasPendingRemoteUpdate, isTrue);

    final pending = service.pendingRemoteValues;
    expect(pending, {
      'sync_status': false,
      'theme_mode': 'dark',
      'ui_text_scale': 'large',
    });
    await service.markPendingRemoteValuesComplete(pending, userId: 'user-a');
    await service.initializeForUser('user-a');
    expect(service.isEnabled, isFalse);
    expect(service.themeMode, AppThemeMode.dark);
    expect(service.uiTextScale, UiTextScale.large);
    expect(service.hasPendingRemoteUpdate, isFalse);

    await service.initializeForUser('user-b');
    expect(service.isEnabled, isTrue);
    expect(service.themeMode, AppThemeMode.dark);
    expect(service.uiTextScale, UiTextScale.large);
  });

  test('remote adoption never overwrites device appearance', () async {
    SharedPreferences.setMockInitialValues({});
    final service = SyncPreferenceService.instance;
    await service.initializeForUser('pending-user');
    await service.setThemeModeByUser(AppThemeMode.dark);

    final remote = UserProfile(
      id: 'pending-user',
      fullName: 'Marcus',
      email: 'marcus@example.com',
      themeMode: AppThemeMode.light,
      uiTextScale: UiTextScale.large,
      syncEnabled: false,
      createdAt: DateTime.utc(2026, 8, 26),
      updatedAt: DateTime.utc(2026, 8, 26),
    );
    await service.adoptRemoteProfile(remote);

    expect(service.themeMode, AppThemeMode.dark);
    expect(service.uiTextScale, UiTextScale.medium);
    expect(service.isEnabled, isFalse);
    expect(service.pendingRemoteValues, {
      'theme_mode': 'dark',
      'ui_text_scale': 'medium',
    });
  });

  test(
    'fresh installs follow system and cloud profiles cannot replace defaults',
    () async {
      SharedPreferences.setMockInitialValues({});
      final service = SyncPreferenceService.instance;
      await service.initializeForUser(null);
      expect(service.themeMode, AppThemeMode.system);
      expect(service.uiTextScale, UiTextScale.medium);
      await service.initializeForUser('fresh-user');
      await service.adoptRemoteProfile(
        UserProfile(
          id: 'fresh-user',
          fullName: 'Test',
          email: 'test@example.com',
          themeMode: AppThemeMode.dark,
          uiTextScale: UiTextScale.large,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );
      expect(service.themeMode, AppThemeMode.system);
      expect(service.uiTextScale, UiTextScale.medium);
      await service.setThemeModeByUser(AppThemeMode.dark);
      await service.setThemeModeByUser(AppThemeMode.system);
      await service.initializeForUser(null);
      expect(service.themeMode, AppThemeMode.system);
      expect(service.pendingRemoteValues, isEmpty);
    },
  );

  test(
    'offline appearance is reconciled after restart without losing local choices',
    () async {
      SharedPreferences.setMockInitialValues({});
      final service = SyncPreferenceService.instance;
      await service.initializeForUser('offline-user');
      await service.setThemeModeByUser(AppThemeMode.dark);
      await service.setUiTextScaleByUser(UiTextScale.large);
      await service.initializeForUser(null);
      await service.initializeForUser('offline-user');
      await service.adoptRemoteProfile(_profile('offline-user'));
      expect(service.pendingRemoteValues, {
        'theme_mode': 'dark',
        'ui_text_scale': 'large',
      });
      await service.markPendingRemoteValuesComplete(
        service.pendingRemoteValues,
        userId: 'offline-user',
      );
      await service.adoptRemoteProfile(
        _profile('offline-user').copyWith(
          themeMode: AppThemeMode.dark,
          uiTextScale: UiTextScale.large,
        ),
      );
      expect(service.pendingRemoteValues, isEmpty);
    },
  );

  test(
    'save acknowledgements cannot clear a newer choice or another account',
    () async {
      SharedPreferences.setMockInitialValues({});
      final service = SyncPreferenceService.instance;
      await service.initializeForUser('first-user');
      await service.setThemeModeByUser(AppThemeMode.dark);
      final old = service.pendingRemoteValues;
      await service.setThemeModeByUser(AppThemeMode.system);
      await service.markPendingRemoteValuesComplete(old, userId: 'first-user');
      expect(service.pendingRemoteValues, {'theme_mode': 'system'});
      final system = service.pendingRemoteValues;
      await service.initializeForUser('second-user');
      await service.setThemeModeByUser(AppThemeMode.system);
      await service.markPendingRemoteValuesComplete(
        system,
        userId: 'first-user',
      );
      expect(service.pendingRemoteValues, {'theme_mode': 'system'});
      await service.adoptRemoteProfile(_profile('first-user'));
      expect(service.pendingRemoteValues, {'theme_mode': 'system'});
      await service.markPendingRemoteValuesComplete(
        system,
        userId: 'second-user',
      );
      expect(service.pendingRemoteValues, isEmpty);
    },
  );
}

UserProfile _profile(String id) => UserProfile(
  id: id,
  fullName: 'Test',
  email: 'test@example.com',
  themeMode: AppThemeMode.light,
  uiTextScale: UiTextScale.medium,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);
