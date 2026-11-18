import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../services/background_notification_service.dart';
import 'settings_tile.dart';

class NotificationSettingsTile extends StatefulWidget {
  const NotificationSettingsTile({super.key});

  @override
  State<NotificationSettingsTile> createState() =>
      _NotificationSettingsTileState();
}

class _NotificationSettingsTileState extends State<NotificationSettingsTile>
    with WidgetsBindingObserver {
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
    try {
      final status = await BackgroundNotificationService.status();
      if (!mounted) return;
      setState(() {
        _configured = status.configured;
        _enabled = status.enabled;
        _allowed = status.allowed;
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
      final saved = await BackgroundNotificationService.setEnabled(enabled);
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
  Widget build(BuildContext context) => SettingsTile(
    icon: Icons.notifications_outlined,
    title: 'Background alerts',
    subtitle:
        !_configured
            ? 'Background alerts are unavailable on this build.'
            : !_allowed
            ? 'Allow alerts in phone settings.'
            : 'Get updates when the app is closed.',
    onTap:
        !_configured || _busy ? null : () => _change(!(_enabled && _allowed)),
    trailing: Switch(
      key: const ValueKey('settings_background_alerts'),
      value: _enabled && _allowed,
      thumbIcon: WidgetStateProperty.resolveWith(
        (states) => Icon(
          states.contains(WidgetState.selected)
              ? Icons.check_rounded
              : Icons.close_rounded,
          size: 16,
        ),
      ),
      onChanged: !_configured || _busy ? null : _change,
    ),
  );
}
