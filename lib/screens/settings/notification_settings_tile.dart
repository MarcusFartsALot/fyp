import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../providers/notification_provider.dart';

class NotificationSettingsTile extends ConsumerStatefulWidget {
  const NotificationSettingsTile({super.key, required this.userId});
  final String userId;
  @override
  ConsumerState<NotificationSettingsTile> createState() =>
      _NotificationSettingsTileState();
}

class _NotificationSettingsTileState
    extends ConsumerState<NotificationSettingsTile>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    final service = ref.read(notificationServiceProvider(widget.userId));
    await service.ready;
    final blocked = service.enabled && !await service.alerts.allowed();
    if (mounted && blocked != _blocked) setState(() => _blocked = blocked);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _change(bool value) async {
    setState(() => _busy = true);
    try {
      final saved = await ref
          .read(notificationServiceProvider(widget.userId))
          .setEnabled(value);
      if (!saved && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Allow notifications in your phone settings to receive background alerts',
            ),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: openAppSettings,
            ),
          ),
        );
      }
      await _checkPermission();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save this setting; please try again'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(notificationServiceProvider(widget.userId));
    return SwitchListTile(
      key: const ValueKey('settings_background_alerts'),
      contentPadding: EdgeInsets.zero,
      secondary: Icon(
        Icons.notifications_outlined,
        size: 23,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(
        'Background alerts',
        style: Theme.of(
          context,
        ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      thumbIcon: WidgetStateProperty.resolveWith(
        (states) => Icon(
          states.contains(WidgetState.selected)
              ? Icons.check_rounded
              : Icons.close_rounded,
          size: 16,
        ),
      ),
      subtitle: DefaultTextStyle.merge(
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        child:
            _blocked
                ? const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Blocked in phone settings — your in-app inbox stays available',
                    ),
                    TextButton(
                      onPressed: openAppSettings,
                      child: Text('Open phone settings'),
                    ),
                  ],
                )
                : Text(
                  service.alerts.supported
                      ? 'Receive alerts outside the app'
                      : 'Background alerts are available on Android; your in-app inbox stays available',
                ),
      ),
      value: service.enabled,
      onChanged: _busy || !service.alerts.supported ? null : _change,
    );
  }
}
