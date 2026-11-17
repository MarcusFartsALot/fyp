import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class NotificationSettingsTile extends StatefulWidget {
  const NotificationSettingsTile({super.key});

  @override
  State<NotificationSettingsTile> createState() =>
      _NotificationSettingsTileState();
}

class _NotificationSettingsTileState extends State<NotificationSettingsTile>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('jm_notes/notifications');
  bool _configured = false;
  bool _enabled = false;
  bool _allowed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await _channel.invokeMapMethod<String, bool>('status');
      if (!mounted || status == null) return;
      setState(() {
        _configured = status['configured'] ?? false;
        _enabled = status['enabled'] ?? false;
        _allowed = status['allowed'] ?? false;
      });
    } on MissingPluginException {
      // Background announcements require an Android build with the native bridge.
    } on PlatformException {
      // The feed in the app remains available.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _change(bool enabled) async {
    setState(() => _busy = true);
    try {
      if (enabled && !_allowed) await Permission.notification.request();
      if (!mounted) return;
      final saved = await _channel.invokeMethod<bool>('setEnabled', {
        'enabled': enabled,
      });
      await _refresh();
      if (!mounted || saved == true) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Allow notifications in your phone settings.'),
          action: SnackBarAction(label: 'Settings', onPressed: openAppSettings),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update background notifications.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: const ValueKey('settings_background_alerts'),
    contentPadding: EdgeInsets.zero,
    title: const Text('Background notifications'),
    subtitle: Text(
      !_configured
          ? 'Background alerts are unavailable on this build.'
          : _enabled && !_allowed
          ? 'Notifications are blocked in phone settings.'
          : 'Get developer announcements when the app is closed.',
    ),
    value: _enabled,
    onChanged: !_configured || _busy ? null : _change,
  );
}
