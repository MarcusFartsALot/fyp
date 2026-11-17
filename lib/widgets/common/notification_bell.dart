import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/notification_provider.dart';
import 'jm_bottom_sheet.dart';

class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key, required this.userId});
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(
      notificationServiceProvider(userId).select((service) => service.unread),
    );
    return IconButton(
      tooltip: 'Notifications',
      icon: Semantics(
        label:
            unread == 0
                ? 'No unread notifications'
                : '$unread unread notifications',
        child: Badge(
          key: unread > 0 ? const ValueKey('notification_unread_dot') : null,
          isLabelVisible: unread > 0,
          child: const Icon(Icons.notifications_none_rounded),
        ),
      ),
      onPressed:
          () => showJMBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => NotificationSheet(userId: userId),
          ),
    );
  }
}

class NotificationSheet extends ConsumerStatefulWidget {
  const NotificationSheet({super.key, required this.userId});
  final String userId;

  @override
  ConsumerState<NotificationSheet> createState() => _NotificationSheetState();
}

class _NotificationSheetState extends ConsumerState<NotificationSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(notificationServiceProvider(widget.userId)).refresh(),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(notificationServiceProvider(widget.userId));
    if (inbox.unread > 0) {
      final ids = inbox.items.map((item) => item.id).toList();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(inbox.markRead(ids));
      });
    }

    final theme = Theme.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
            child: Text('Notifications', style: theme.textTheme.titleLarge),
          ),
          if (inbox.failed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Could not load the latest notifications.'),
                  TextButton(
                    onPressed: inbox.refresh,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          Expanded(
            child:
                inbox.loading
                    ? const Center(child: CircularProgressIndicator())
                    : inbox.items.isEmpty
                    ? inbox.failed
                        ? const SizedBox.shrink()
                        : const Center(child: Text('No notifications yet'))
                    : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                      itemCount: inbox.items.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, index) {
                        final item = inbox.items[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                item.body,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
          ),
        ],
      ),
    );
  }
}
