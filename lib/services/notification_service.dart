import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../data/app_notification.dart';

/// OS alerts are separate from the always-available local inbox.
class NotificationAlerts {
  static const _channel = MethodChannel('jm_notes/notifications');
  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  Future<bool> allowed() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('allowed') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> request() async {
    if (!supported) return false;
    await Permission.notification.request();
    return allowed();
  }

  Future<void> show(AppNotification item) async {
    if (!await allowed()) return;
    await _channel.invokeMethod<void>('show', {
      'id': item.id.hashCode & 0x7fffffff,
      'title': item.title,
      'body': item.body,
    });
  }

  Future<void> clear() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('clear');
    } on PlatformException {
      /* The local inbox remains available. */
    } on MissingPluginException {
      /* Unsupported host. */
    }
  }
}

class NotificationService extends ChangeNotifier {
  NotificationService(this.userId, {NotificationAlerts? alerts})
    : alerts = alerts ?? NotificationAlerts() {
    ready = _load();
  }
  final String userId;
  final NotificationAlerts alerts;
  late final Future<void> ready;
  SharedPreferences? _prefs;
  List<AppNotification> _items = [];
  bool enabled = false, _disposed = false;
  bool active = true;
  Future<void> _writes = Future.value();
  String get _key => 'notifications_v1_$userId';
  List<AppNotification> get items => List.unmodifiable(_items);
  int get unread => _items.where((item) => !item.read).length;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      enabled = _prefs!.getBool('${_key}_alerts') ?? false;
      for (final raw in _prefs!.getStringList(_key) ?? <String>[]) {
        try {
          _items.add(
            AppNotification.fromJson(jsonDecode(raw) as Map<String, dynamic>),
          );
        } catch (_) {
          /* Skip an obsolete or damaged entry, not the whole inbox. */
        }
      }
      _items = _items.take(100).toList();
    } catch (_) {
      // Storage must not block access to the in-memory inbox or document export.
    }
    _notify();
  }

  Future<void> _persist() {
    final entries = _items.map((item) => jsonEncode(item.toJson())).toList();
    final allow = enabled;
    return _writes = _writes.catchError((Object _) {}).then((_) async {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setStringList(_key, entries);
      await _prefs!.setBool('${_key}_alerts', allow);
    });
  }

  Future<bool> setEnabled(bool value) async {
    await ready;
    if (value && !await alerts.request()) return false;
    final previous = enabled;
    enabled = value;
    try {
      await _persist();
    } catch (_) {
      enabled = previous;
      rethrow;
    }
    _notify();
    if (!value) await alerts.clear();
    return true;
  }

  Future<void> add({
    required String title,
    required String body,
    required NotificationKind kind,
  }) async {
    await ready;
    if (_disposed || !active) return;
    final now = DateTime.now();
    if (_items.any(
      (item) =>
          item.title == title &&
          item.body == body &&
          now.difference(item.createdAt) < const Duration(seconds: 30),
    )) {
      return;
    }
    final item = AppNotification(
      id: const Uuid().v4(),
      title: title,
      body: body,
      createdAt: now,
      kind: kind,
    );
    _items = [item, ..._items].take(100).toList();
    _notify();
    await _persistQuietly();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (enabled &&
        active &&
        !_disposed &&
        (lifecycle == AppLifecycleState.paused ||
            lifecycle == AppLifecycleState.hidden)) {
      try {
        await alerts.show(item);
      } on PlatformException {
        /* OS delivery must not fail the completed task. */
      } on MissingPluginException {
        /* Unsupported host. */
      }
    }
  }

  Future<void> markAllRead() async {
    await ready;
    if (unread == 0) return;
    _items = _items.map((item) => item.markRead()).toList();
    _notify();
    await _persistQuietly();
    if (active) await alerts.clear();
  }

  Future<void> clear() async {
    await ready;
    _items.clear();
    _notify();
    await _persistQuietly();
    if (active) await alerts.clear();
  }

  Future<void> remove(String id) async {
    await ready;
    _items.removeWhere((item) => item.id == id);
    _notify();
    await _persistQuietly();
  }

  Future<void> pdfReady(String title) => add(
    title: 'PDF ready',
    body: '“$title” has been prepared as a PDF',
    kind: NotificationKind.export,
  );

  Future<void> pdfExported(String title) => add(
    title: 'PDF exported',
    body: '“$title” was saved as a PDF',
    kind: NotificationKind.export,
  );

  Future<void> _persistQuietly() async {
    try {
      await _persist();
    } catch (_) {
      debugPrint('Notification history could not be saved on this device.');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
