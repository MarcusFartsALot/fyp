import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/models.dart';

void main() {
  final createdAt = DateTime.utc(2026, 8, 9, 1);
  final updatedAt = DateTime.utc(2026, 8, 9, 2);

  Map<String, dynamic> profileMap({
    Object? uiTextScale = 'medium',
    Object? themeMode = 'light',
  }) =>
      {
        'id': 'profile-id',
        'full_name': 'Marcus',
        'email': 'marcus@example.com',
        'ui_text_scale': uiTextScale,
        'theme_mode': themeMode,
        'layout_preference': 'standard',
        'app_language': 'en',
        'high_contrast': false,
        'reduce_motion': false,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  test('profile preferences default invalid values safely', () {
    final profile = UserProfile.fromMap(
      profileMap(uiTextScale: 'invalid', themeMode: 'system'),
    );

    expect(profile.uiTextScale, UiTextScale.medium);
    expect(profile.themeMode, AppThemeMode.light);
  });

  test('profile payload uses the renamed and constrained preference fields',
      () {
    final profile = UserProfile.fromMap(
      profileMap(uiTextScale: 'x-large', themeMode: 'dark'),
    );
    final payload = profile.toMap();

    expect(profile.uiTextScale, UiTextScale.extraLarge);
    expect(profile.themeMode, AppThemeMode.dark);
    expect(payload['ui_text_scale'], 'x-large');
    expect(payload['theme_mode'], 'dark');
    expect(payload, isNot(contains('font_size')));
  });

  test('legacy font_size is read during the database migration window', () {
    final map = profileMap()..remove('ui_text_scale');
    map['font_size'] = 'large';

    expect(UserProfile.fromMap(map).uiTextScale, UiTextScale.large);
  });
}
