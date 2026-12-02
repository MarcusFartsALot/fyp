import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class BackgroundNotificationStatus {
  const BackgroundNotificationStatus({
    this.configured = false,
    this.allowed = false,
    this.enabled = false,
    this.hasChoice = false,
  });
  final bool configured, allowed, enabled, hasChoice;

  BackgroundNotificationStatus withEnabled(bool value) =>
      BackgroundNotificationStatus(
        configured: configured,
        allowed: allowed,
        enabled: value,
        hasChoice: hasChoice,
      );
}

/// Device push preference and Android permission are independent of the inbox.
class BackgroundNotificationService {
  static const _channel = MethodChannel('jm_notes/notifications');
  static int _changeId = 0;

  static Future<BackgroundNotificationStatus> status() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const BackgroundNotificationStatus();
    }
    final value = await _channel.invokeMapMethod<String, bool>('status') ?? {};
    return BackgroundNotificationStatus(
      configured: value['configured'] ?? false,
      allowed: value['allowed'] ?? false,
      enabled: value['enabled'] ?? false,
      hasChoice: value['hasChoice'] ?? false,
    );
  }

  static Future<bool> setEnabled(bool enabled) async {
    final change = ++_changeId;
    if (enabled && !(await status()).allowed) {
      if (change != _changeId) return false;
      final permission = await Permission.notification.request();
      if (change != _changeId) return false;
      if (!permission.isGranted) {
        await _channel.invokeMethod<bool>('setEnabled', {'enabled': false});
        return false;
      }
    }
    if (change != _changeId) return false;
    return await _channel.invokeMethod<bool>('setEnabled', {
          'enabled': enabled,
        }) ??
        false;
  }
}
