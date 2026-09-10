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
      expect(service.themeMode, AppThemeMode.light);
      await service.initializeForUser('appearance-user');
      await service.initializeForUser(null);
      expect(service.themeMode, AppThemeMode.dark);
      await service.setThemeModeByUser(AppThemeMode.light);
      await service.initializeForUser(null);
      expect(service.themeMode, AppThemeMode.light);
      expect(service.pendingRemoteValues, isEmpty);
      await service.initializeForUser('appearance-user');
      expect(service.themeMode, AppThemeMode.dark);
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
      'theme_mode': 'dark',
      'ui_text_scale': 'large',
      'sync_status': false,
    });
    await service.markPendingRemoteValuesComplete(pending);
    await service.initializeForUser('user-a');
    expect(service.isEnabled, isFalse);
    expect(service.themeMode, AppThemeMode.dark);
    expect(service.uiTextScale, UiTextScale.large);
    expect(service.hasPendingRemoteUpdate, isFalse);

    await service.initializeForUser('user-b');
    expect(service.isEnabled, isTrue);
    expect(service.themeMode, AppThemeMode.light);
    expect(service.uiTextScale, UiTextScale.medium);
  });

  test('remote adoption cannot overwrite a locally pending field', () async {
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
    expect(service.uiTextScale, UiTextScale.large);
    expect(service.isEnabled, isFalse);
    expect(service.pendingRemoteValues, {'theme_mode': 'dark'});
  });
}
