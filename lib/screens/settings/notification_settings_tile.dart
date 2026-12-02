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
  var _status = const BackgroundNotificationStatus();
  bool? _pendingEnabled;
  int _changeId = 0;

  bool get _selected => _pendingEnabled ?? (_status.enabled && _status.allowed);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  Future<BackgroundNotificationStatus?> _readStatus() async {
    try {
      return await BackgroundNotificationService.status();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> _refresh() async {
    if (_pendingEnabled != null) return;
    final change = _changeId;
    final status = await _readStatus();
    if (!mounted || change != _changeId || status == null) return;
    setState(() => _status = status);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _change(bool enabled) async {
    if (_pendingEnabled == false || _selected == enabled) return;
    final change = ++_changeId;
    setState(() => _pendingEnabled = enabled);

    bool? saved;
    try {
      saved = await BackgroundNotificationService.setEnabled(enabled);
    } catch (_) {
      // Reconcile with Android after a failed Firebase subscription.
    }
    if (!mounted || change != _changeId) return;
    final status = await _readStatus();
    if (!mounted || change != _changeId) return;
    setState(() {
      _status =
          status ?? (saved == true ? _status.withEnabled(enabled) : _status);
      _pendingEnabled = null;
    });
    if (saved == true) return;

    final denied = saved == false && enabled && !_status.allowed;
    if (denied) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Allow notifications in your phone settings.'),
          action: SnackBarAction(label: 'Settings', onPressed: openAppSettings),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled
                ? 'Could not turn on background alerts. Try again.'
                : 'Could not turn off background alerts. Try again.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canChange = _status.configured && _pendingEnabled != false;
    return SettingsTile(
      icon: Icons.notifications_outlined,
      title: 'Background alerts',
      subtitle:
          !_status.configured
              ? 'Background alerts are unavailable on this build.'
              : _pendingEnabled == true
              ? 'Turning on alerts…'
              : !_status.allowed
              ? 'Allow alerts in phone settings.'
              : 'Get updates when the app is closed.',
      onTap: canChange ? () => _change(!_selected) : null,
      trailing: Switch(
        key: const ValueKey('settings_background_alerts'),
        value: _selected,
        thumbIcon: WidgetStateProperty.resolveWith(
          (states) => Icon(
            states.contains(WidgetState.selected)
                ? Icons.check_rounded
                : Icons.close_rounded,
            size: 16,
          ),
        ),
        onChanged: canChange ? _change : null,
      ),
    );
  }
}
