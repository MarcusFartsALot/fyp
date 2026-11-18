import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/notification_provider.dart';
import '../../services/background_notification_service.dart';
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
      onPressed: () async {
        try {
          final status = await BackgroundNotificationService.status();
          if (!context.mounted) return;
          if (status.configured && !status.hasChoice) {
            final allow = await showDialog<bool>(
              context: context,
              builder:
                  (dialogContext) => AlertDialog(
                    title: const Text('Get app updates?'),
                    content: const Text(
                      'Allow alerts when the app is closed. You can always read updates here.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Not now'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Allow'),
                      ),
                    ],
                  ),
            );
            if (allow != null) {
              await BackgroundNotificationService.setEnabled(allow);
            }
          }
        } catch (_) {
          // The inbox remains available without Android push setup.
        }
        if (!context.mounted) return;
        await showJMBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => NotificationSheet(userId: userId),
        );
      },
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
  final Set<String> _expandedIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(notificationServiceProvider(widget.userId)).resume(),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(notificationServiceProvider(widget.userId));
    final theme = Theme.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Notifications', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Updates about your app',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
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
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      itemCount: inbox.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (_, index) {
                        final item = inbox.items[index];
                        final expanded = _expandedIds.contains(item.id);
                        final unread = !inbox.isRead(item.id);
                        final publishedAt = item.publishedAt?.toLocal();
                        final date =
                            publishedAt == null
                                ? null
                                : MaterialLocalizations.of(
                                  context,
                                ).formatMediumDate(publishedAt);
                        return Material(
                          color: theme.colorScheme.surfaceContainerHigh,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(
                              color:
                                  unread
                                      ? theme.colorScheme.primary.withValues(
                                        alpha: .45,
                                      )
                                      : theme.colorScheme.outlineVariant
                                          .withValues(alpha: .5),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: ValueKey('notification_${item.id}'),
                            onTap: () {
                              setState(() {
                                if (expanded) {
                                  _expandedIds.remove(item.id);
                                } else {
                                  _expandedIds.add(item.id);
                                }
                              });
                              if (!expanded) {
                                unawaited(inbox.markRead([item.id]));
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: AnimatedSize(
                                duration: const Duration(milliseconds: 200),
                                alignment: Alignment.topCenter,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            date ?? 'Update',
                                            style: theme.textTheme.labelMedium
                                                ?.copyWith(
                                                  color:
                                                      theme
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                        if (unread)
                                          Text(
                                            'New',
                                            style: theme.textTheme.labelMedium
                                                ?.copyWith(
                                                  color:
                                                      theme.colorScheme.primary,
                                                ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      item.title,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      item.body,
                                      maxLines: expanded ? null : 2,
                                      overflow:
                                          expanded
                                              ? TextOverflow.visible
                                              : TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      expanded ? 'Show less' : 'Read update',
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(
                                            color: theme.colorScheme.primary,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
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
