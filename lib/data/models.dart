// lib/data/data.dart
// All data matching the Supabase schema exactly

// ── Enums ─────────────────────────────────────────────────────────────────

enum ProcessingStatus { pending, processing, completed, failed }

enum DeviceType { raybanMeta, manual, upload }

enum NoiseEnvironment { quiet, moderate, loud }

enum ExportFormat { pdf, docx, markdown, txt }

enum AppThemeMode {
  light,
  dark;

  String get value => name;

  static AppThemeMode fromValue(Object? value) =>
      value == 'dark' ? AppThemeMode.dark : AppThemeMode.light;
}

enum UiTextScale {
  small('small', 0.9),
  medium('medium', 1.0),
  large('large', 1.15),
  extraLarge('x-large', 1.3);

  const UiTextScale(this.value, this.factor);

  final String value;
  final double factor;

  String get label => switch (this) {
        UiTextScale.small => 'Small',
        UiTextScale.medium => 'Medium',
        UiTextScale.large => 'Large',
        UiTextScale.extraLarge => 'X-Large',
      };

  static UiTextScale fromValue(Object? value) => switch (value) {
        'small' => UiTextScale.small,
        'large' => UiTextScale.large,
        'x-large' => UiTextScale.extraLarge,
        _ => UiTextScale.medium,
      };
}

extension ProcessingStatusX on ProcessingStatus {
  String get value => switch (this) {
        ProcessingStatus.pending => 'pending',
        ProcessingStatus.processing => 'processing',
        ProcessingStatus.completed => 'completed',
        ProcessingStatus.failed => 'failed',
      };

  static ProcessingStatus fromString(String v) => switch (v) {
        'processing' => ProcessingStatus.processing,
        'completed' => ProcessingStatus.completed,
        'failed' => ProcessingStatus.failed,
        _ => ProcessingStatus.pending,
      };
}

// ── Profile ───────────────────────────────────────────────────────────────

class UserProfile {
  final String id;
  final String fullName;
  final String email;
  final String? mobilePhone;
  final UiTextScale uiTextScale;
  final AppThemeMode themeMode;
  final String layoutPreference;
  final String appLanguage;
  final bool highContrast;
  final bool reduceMotion;
  final DateTime createdAt;
  final DateTime updatedAt;

  const UserProfile({
    required this.id,
    required this.fullName,
    required this.email,
    this.mobilePhone,
    this.uiTextScale = UiTextScale.medium,
    this.themeMode = AppThemeMode.light,
    this.layoutPreference = 'standard',
    this.appLanguage = 'en',
    this.highContrast = false,
    this.reduceMotion = false,
    required this.createdAt,
    required this.updatedAt,
  });

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      id: map['id'] as String,
      fullName: map['full_name'] as String,
      email: map['email'] as String,
      mobilePhone: map['mobile_phone'] as String?,
      uiTextScale: UiTextScale.fromValue(
        map['ui_text_scale'] ?? map['font_size'],
      ),
      themeMode: AppThemeMode.fromValue(map['theme_mode']),
      layoutPreference: map['layout_preference'] as String? ?? 'standard',
      appLanguage: map['app_language'] as String? ?? 'en',
      highContrast: map['high_contrast'] as bool? ?? false,
      reduceMotion: map['reduce_motion'] as bool? ?? false,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'full_name': fullName,
        'email': email,
        if (mobilePhone != null) 'mobile_phone': mobilePhone,
        'ui_text_scale': uiTextScale.value,
        'theme_mode': themeMode.value,
        'layout_preference': layoutPreference,
        'app_language': appLanguage,
        'high_contrast': highContrast,
        'reduce_motion': reduceMotion,
      };

  UserProfile copyWith({
    String? fullName,
    String? mobilePhone,
    UiTextScale? uiTextScale,
    AppThemeMode? themeMode,
    String? layoutPreference,
    String? appLanguage,
    bool? highContrast,
    bool? reduceMotion,
  }) =>
      UserProfile(
        id: id,
        fullName: fullName ?? this.fullName,
        email: email,
        mobilePhone: mobilePhone ?? this.mobilePhone,
        uiTextScale: uiTextScale ?? this.uiTextScale,
        themeMode: themeMode ?? this.themeMode,
        layoutPreference: layoutPreference ?? this.layoutPreference,
        appLanguage: appLanguage ?? this.appLanguage,
        highContrast: highContrast ?? this.highContrast,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
      );
}
