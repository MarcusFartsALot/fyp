// lib/data/data.dart
// All data matching the Supabase schema exactly

// ── Enums ─────────────────────────────────────────────────────────────────

enum ProcessingStatus { pending, processing, completed, failed }

enum DeviceType { raybanMeta, manual, upload }

enum NoiseEnvironment { quiet, moderate, loud }

enum ExportFormat { pdf, docx, markdown, txt }

enum AppThemeMode {
  system,
  light,
  dark;

  String get value => name;

  String get label => switch (this) {
    AppThemeMode.system => 'System default',
    AppThemeMode.light => 'Light',
    AppThemeMode.dark => 'Dark',
  };

  static AppThemeMode fromValue(Object? value) => switch (value) {
    'light' => AppThemeMode.light,
    'dark' => AppThemeMode.dark,
    _ => AppThemeMode.system,
  };
}

enum UiTextScale {
  small('small', 0.9),
  medium('medium', 1.0),
  large('large', 1.15);

  const UiTextScale(this.value, this.factor);

  final String value;
  final double factor;

  String get label => switch (this) {
    UiTextScale.small => 'Small',
    UiTextScale.medium => 'System default',
    UiTextScale.large => 'Large',
  };

  static UiTextScale fromValue(Object? value) => switch (value) {
    'small' => UiTextScale.small,
    'large' => UiTextScale.large,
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
  final UiTextScale uiTextScale;
  final AppThemeMode themeMode;
  final String appLanguage;
  final bool syncEnabled;
  final DateTime createdAt;
  final DateTime updatedAt;

  const UserProfile({
    required this.id,
    required this.fullName,
    required this.email,
    this.uiTextScale = UiTextScale.medium,
    this.themeMode = AppThemeMode.light,
    this.appLanguage = 'en',
    this.syncEnabled = true,
    required this.createdAt,
    required this.updatedAt,
  });

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      id: map['id'] as String,
      fullName: map['full_name'] as String,
      email: map['email'] as String,
      uiTextScale: UiTextScale.fromValue(
        map['ui_text_scale'] ?? map['font_size'],
      ),
      themeMode: AppThemeMode.fromValue(map['theme_mode']),
      appLanguage: map['app_language'] as String? ?? 'en',
      syncEnabled: map['sync_status'] as bool? ?? true,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'full_name': fullName,
    'email': email,
    'ui_text_scale': uiTextScale.value,
    'theme_mode': themeMode.value,
    'app_language': appLanguage,
    'sync_status': syncEnabled,
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  UserProfile copyWith({
    String? fullName,
    UiTextScale? uiTextScale,
    AppThemeMode? themeMode,
    String? appLanguage,
    bool? syncEnabled,
  }) => UserProfile(
    id: id,
    fullName: fullName ?? this.fullName,
    email: email,
    uiTextScale: uiTextScale ?? this.uiTextScale,
    themeMode: themeMode ?? this.themeMode,
    appLanguage: appLanguage ?? this.appLanguage,
    syncEnabled: syncEnabled ?? this.syncEnabled,
    createdAt: createdAt,
    updatedAt: DateTime.now().toUtc(),
  );
}
