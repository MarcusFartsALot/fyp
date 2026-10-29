import 'package:shared_preferences/shared_preferences.dart';
import '../data/models.dart';

/// Device appearance is mirrored to the signed-in profile. Sync consent is
/// account-specific; remote appearance never changes this phone's selection.
class SyncPreferenceService {
  SyncPreferenceService._();
  static final SyncPreferenceService instance = SyncPreferenceService._();
  SharedPreferences? _preferences;
  String? _activeUserId;
  bool _enabled = true;
  bool _syncPending = false;
  bool _themePending = false;
  bool _textScalePending = false;
  AppThemeMode _themeMode = AppThemeMode.system;
  UiTextScale _uiTextScale = UiTextScale.medium;

  bool get isEnabled => _enabled;
  String? get activeUserId => _activeUserId;
  AppThemeMode get themeMode => _themeMode;
  UiTextScale get uiTextScale => _uiTextScale;
  bool get hasPendingRemoteUpdate =>
      _syncPending || _themePending || _textScalePending;
  bool canSync({bool manual = false}) => manual || _enabled;

  Future<void> initializeForUser(String? userId) async {
    final preferences = await SharedPreferences.getInstance();
    _preferences = preferences;
    if (_activeUserId != userId) {
      _themePending = false;
      _textScalePending = false;
    }
    _activeUserId = userId;
    // Migrate an older signed-in installation once. Existing device preferences
    // always win over another account's legacy appearance.
    _themeMode = AppThemeMode.fromValue(
      preferences.getString(_deviceThemeKey) ??
          (userId == null
              ? null
              : preferences.getString('profile_theme_mode_$userId')),
    );
    _uiTextScale = UiTextScale.fromValue(
      preferences.getString(_deviceTextScaleKey) ??
          (userId == null
              ? null
              : preferences.getString('profile_text_scale_$userId')),
    );
    _enabled =
        userId == null
            ? true
            : preferences.getBool(_enabledKey(userId)) ?? true;
    _syncPending =
        userId == null
            ? false
            : preferences.getBool(_syncPendingKey(userId)) ?? false;
    await _persistDeviceAppearance();
  }

  /// Reconcile against persisted device values after login/reconnection. This
  /// also recovers an unsent appearance change after the app was closed offline.
  Future<void> adoptRemoteProfile(UserProfile profile) async {
    if (profile.id != _activeUserId) return;
    _themePending = profile.themeMode != _themeMode;
    _textScalePending = profile.uiTextScale != _uiTextScale;
    await adoptRemoteValue(profile.syncEnabled);
  }

  Future<void> adoptRemoteValue(bool value) async {
    final userId = _activeUserId;
    if (userId == null || _syncPending) return;
    _preferences ??= await SharedPreferences.getInstance();
    if (_activeUserId != userId || _syncPending) return;
    _enabled = value;
    await _preferences!.setBool(_enabledKey(userId), value);
  }

  Future<void> setByUser(bool value) async {
    _preferences ??= await SharedPreferences.getInstance();
    final userId = _activeUserId;
    _enabled = value;
    _syncPending = userId != null;
    if (userId == null) return;
    await _preferences!.setBool(_enabledKey(userId), value);
    await _preferences!.setBool(_syncPendingKey(userId), true);
  }

  Future<void> setThemeModeByUser(AppThemeMode value) async {
    _preferences ??= await SharedPreferences.getInstance();
    _themeMode = value;
    _themePending = _activeUserId != null;
    await _preferences!.setString(_deviceThemeKey, value.value);
  }

  Future<void> setUiTextScaleByUser(UiTextScale value) async {
    _preferences ??= await SharedPreferences.getInstance();
    _uiTextScale = value;
    _textScalePending = _activeUserId != null;
    await _preferences!.setString(_deviceTextScaleKey, value.value);
  }

  Future<void> markRemoteUpdateComplete() async {
    _preferences ??= await SharedPreferences.getInstance();
    final userId = _activeUserId;
    _syncPending = false;
    if (userId != null) {
      await _preferences!.setBool(_syncPendingKey(userId), false);
    }
  }

  Map<String, dynamic> get pendingRemoteValues => {
    if (_syncPending) 'sync_status': _enabled,
    if (_themePending) 'theme_mode': _themeMode.value,
    if (_textScalePending) 'ui_text_scale': _uiTextScale.value,
  };

  Future<void> markPendingRemoteValuesComplete(
    Map<String, dynamic> sent, {
    required String userId,
  }) async {
    _preferences ??= await SharedPreferences.getInstance();
    if (_activeUserId != userId) return;
    // An earlier save must not acknowledge a newer choice or another account.
    if (sent['theme_mode'] == _themeMode.value) _themePending = false;
    if (sent['ui_text_scale'] == _uiTextScale.value) _textScalePending = false;
    if (sent['sync_status'] == _enabled) await markRemoteUpdateComplete();
  }

  UserProfile resolveProfile(UserProfile remote) => remote.copyWith(
    themeMode: _themeMode,
    uiTextScale: _uiTextScale,
    syncEnabled: _enabled,
  );

  Map<String, Object> debugSnapshot() => {
    'theme_mode': _themeMode.value,
    'ui_text_scale': _uiTextScale.value,
    'sync_status': _enabled,
    'pending': hasPendingRemoteUpdate,
  };

  static const _deviceThemeKey = 'device_theme_mode';
  static const _deviceTextScaleKey = 'device_ui_text_scale';
  String _enabledKey(String userId) => 'cloud_sync_enabled_$userId';
  String _syncPendingKey(String userId) => 'cloud_sync_pending_$userId';

  Future<void> _persistDeviceAppearance() async {
    final theme = _themeMode.value;
    final textScale = _uiTextScale.value;
    final preferences = _preferences!;
    await Future.wait([
      if (preferences.getString(_deviceThemeKey) != theme)
        preferences.setString(_deviceThemeKey, theme),
      if (preferences.getString(_deviceTextScaleKey) != textScale)
        preferences.setString(_deviceTextScaleKey, textScale),
    ]);
  }
}
