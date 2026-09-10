import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';

/// Stores the cloud-sync preference locally so repositories can honor it
/// without depending on widget state or a live network connection.
class SyncPreferenceService {
  SyncPreferenceService._();

  static final SyncPreferenceService instance = SyncPreferenceService._();

  SharedPreferences? _preferences;
  String? _activeUserId;
  bool _enabled = true;
  AppThemeMode _themeMode = AppThemeMode.light;
  UiTextScale _uiTextScale = UiTextScale.medium;
  bool _syncPending = false;
  bool _themePending = false;
  bool _textScalePending = false;

  bool get isEnabled => _enabled;
  String? get activeUserId => _activeUserId;
  AppThemeMode get themeMode => _themeMode;
  UiTextScale get uiTextScale => _uiTextScale;
  bool get hasPendingRemoteUpdate =>
      _syncPending || _themePending || _textScalePending;

  bool canSync({bool manual = false}) => manual || _enabled;

  Future<void> initializeForUser(String? userId) async {
    _preferences = await SharedPreferences.getInstance();
    _activeUserId = userId;
    if (userId == null) {
      _enabled = true;
      _themeMode = AppThemeMode.fromValue(
        _preferences!.getString(_deviceThemeKey),
      );
      _uiTextScale = UiTextScale.fromValue(
        _preferences!.getString(_deviceTextScaleKey),
      );
      _syncPending = false;
      _themePending = false;
      _textScalePending = false;
      return;
    }

    _enabled = _preferences!.getBool(_enabledKey(userId)) ?? true;
    _themeMode = AppThemeMode.fromValue(
      _preferences!.getString(_themeModeKey(userId)),
    );
    _uiTextScale = UiTextScale.fromValue(
      _preferences!.getString(_textScaleKey(userId)),
    );
    _syncPending = _preferences!.getBool(_syncPendingKey(userId)) ?? false;
    _themePending = _preferences!.getBool(_themePendingKey(userId)) ?? false;
    _textScalePending =
        _preferences!.getBool(_textScalePendingKey(userId)) ?? false;
    await _persistDeviceAppearance();
  }

  /// Applies each server value unless that individual local field is waiting
  /// to be written back. This prevents a stale profile response from undoing
  /// an offline choice while still accepting newer values for other fields.
  Future<void> adoptRemoteProfile(UserProfile profile) async {
    _preferences ??= await SharedPreferences.getInstance();
    final userId = _activeUserId;
    if (userId == null || profile.id != userId) return;
    if (!_syncPending) {
      _enabled = profile.syncEnabled;
      await _preferences!.setBool(_enabledKey(userId), _enabled);
    }
    if (!_themePending) {
      _themeMode = profile.themeMode;
      await _preferences!.setString(_themeModeKey(userId), _themeMode.value);
    }
    if (!_textScalePending) {
      _uiTextScale = profile.uiTextScale;
      await _preferences!.setString(_textScaleKey(userId), _uiTextScale.value);
    }
    await _persistDeviceAppearance();
  }

  /// Backwards-compatible sync-only adoption used by older call sites/tests.
  Future<void> adoptRemoteValue(bool value) async {
    final userId = _activeUserId;
    if (userId == null || _syncPending) return;
    _preferences ??= await SharedPreferences.getInstance();
    _enabled = value;
    await _preferences!.setBool(_enabledKey(userId), value);
  }

  Future<void> setByUser(bool value) async {
    _preferences ??= await SharedPreferences.getInstance();
    final userId = _activeUserId;
    _enabled = value;
    _syncPending = true;
    if (userId == null) return;
    await _preferences!.setBool(_enabledKey(userId), value);
    await _preferences!.setBool(_syncPendingKey(userId), true);
  }

  Future<void> setThemeModeByUser(AppThemeMode value) async {
    _preferences ??= await SharedPreferences.getInstance();
    final userId = _activeUserId;
    _themeMode = value;
    _themePending = userId != null;
    await _persistDeviceAppearance();
    if (userId == null) return;
    await _preferences!.setString(_themeModeKey(userId), value.value);
    await _preferences!.setBool(_themePendingKey(userId), true);
  }

  Future<void> setUiTextScaleByUser(UiTextScale value) async {
    _preferences ??= await SharedPreferences.getInstance();
    final userId = _activeUserId;
    _uiTextScale = value;
    _textScalePending = userId != null;
    await _persistDeviceAppearance();
    if (userId == null) return;
    await _preferences!.setString(_textScaleKey(userId), value.value);
    await _preferences!.setBool(_textScalePendingKey(userId), true);
  }

  Future<void> markRemoteUpdateComplete() async {
    _preferences ??= await SharedPreferences.getInstance();
    final userId = _activeUserId;
    _syncPending = false;
    if (userId == null) return;
    await _preferences!.setBool(_syncPendingKey(userId), false);
  }

  /// Values that still need to be patched to `public.profiles`.
  Map<String, dynamic> get pendingRemoteValues => {
    if (_themePending) 'theme_mode': _themeMode.value,
    if (_textScalePending) 'ui_text_scale': _uiTextScale.value,
    if (_syncPending) 'sync_status': _enabled,
  };

  /// Clears only values that still equal the values successfully sent. If a
  /// user changes a setting while an earlier request is in flight, the newer
  /// value remains pending for the next request.
  Future<void> markPendingRemoteValuesComplete(
    Map<String, dynamic> sent,
  ) async {
    _preferences ??= await SharedPreferences.getInstance();
    final userId = _activeUserId;
    if (sent['theme_mode'] == _themeMode.value) {
      _themePending = false;
      if (userId != null) {
        await _preferences!.setBool(_themePendingKey(userId), false);
      }
    }
    if (sent['ui_text_scale'] == _uiTextScale.value) {
      _textScalePending = false;
      if (userId != null) {
        await _preferences!.setBool(_textScalePendingKey(userId), false);
      }
    }
    if (sent['sync_status'] == _enabled) {
      _syncPending = false;
      if (userId != null) {
        await _preferences!.setBool(_syncPendingKey(userId), false);
      }
    }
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

  String _enabledKey(String userId) => 'cloud_sync_enabled_$userId';
  // Appearance only: signed-out screens never inherit account data or sync flags.
  static const _deviceThemeKey = 'device_theme_mode';
  static const _deviceTextScaleKey = 'device_ui_text_scale';

  Future<void> _persistDeviceAppearance() async {
    final theme = _themeMode.value;
    final textScale = _uiTextScale.value;
    await _preferences!.setString(_deviceThemeKey, theme);
    await _preferences!.setString(_deviceTextScaleKey, textScale);
  }

  String _themeModeKey(String userId) => 'profile_theme_mode_$userId';
  String _textScaleKey(String userId) => 'profile_text_scale_$userId';
  String _syncPendingKey(String userId) => 'cloud_sync_pending_$userId';
  String _themePendingKey(String userId) => 'profile_theme_pending_$userId';
  String _textScalePendingKey(String userId) =>
      'profile_text_scale_pending_$userId';
}
