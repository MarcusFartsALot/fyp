import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/models.dart';

void main() {
  final createdAt = DateTime.utc(2026, 8, 9, 1);
  final updatedAt = DateTime.utc(2026, 8, 9, 2);

  Map<String, dynamic> profileMap({
    Object? uiTextScale = 'medium',
    Object? themeMode = 'light',
    bool syncStatus = true,
  }) =>
      {
        'id': 'profile-id',
        'full_name': 'Marcus',
        'email': 'marcus@example.com',
        'ui_text_scale': uiTextScale,
        'theme_mode': themeMode,
        'app_language': 'en',
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  test('profile preferences default invalid values safely', () {
    final profile = UserProfile.fromMap(
      profileMap(uiTextScale: 'x-large', themeMode: 'system'),
    );

    expect(profile.uiTextScale, UiTextScale.medium);
    expect(profile.themeMode, AppThemeMode.light);
  });

  test('profile payload uses the renamed and constrained preference fields',
      () {
    final profile = UserProfile.fromMap(
      profileMap(
        uiTextScale: 'large',
        themeMode: 'dark',
        syncStatus: false,
      ),
    );
    final payload = profile.toMap();

    expect(profile.uiTextScale, UiTextScale.large);
    expect(profile.themeMode, AppThemeMode.dark);
    expect(profile.syncEnabled, isFalse);
    expect(payload['ui_text_scale'], 'large');
    expect(payload['theme_mode'], 'dark');
    expect(payload['sync_status'], isFalse);
    expect(payload, isNot(contains('font_size')));
    expect(payload, isNot(contains('layout_preference')));
    expect(payload, isNot(contains('high_contrast')));
    expect(payload, isNot(contains('reduce_motion')));
  });

  test('legacy font_size is read during the database migration window', () {
    final map = profileMap()..remove('ui_text_scale');
    map['font_size'] = 'large';

    expect(UserProfile.fromMap(map).uiTextScale, UiTextScale.large);
  });

  test('sync defaults to enabled for older profile payloads', () {
    final map = profileMap()..remove('sync_status');

    expect(UserProfile.fromMap(map).syncEnabled, isTrue);
  });
}
