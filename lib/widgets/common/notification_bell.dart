import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../data/app_notification.dart';
import '../../providers/notification_provider.dart';

class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key, required this.userId});
  final String userId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(
      notificationServiceProvider(userId).select((s) => s.unread),
    );
    return IconButton(
      tooltip: 'Notifications',
      icon: Semantics(
        label:
            unread > 0
                ? '$unread unread notifications'
                : 'No unread notifications',
        child: SizedBox(
          width: 26,
          height: 26,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              const Icon(Icons.notifications_none_rounded),
              if (unread > 0)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Container(
                    key: const ValueKey('notification_unread_dot'),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE65054),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Theme.of(context).colorScheme.surface,
                        width: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      onPressed:
          () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            useSafeArea: true,
            constraints: const BoxConstraints(maxWidth: 640),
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
  final _seen = <String>{};
  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(notificationServiceProvider(widget.userId));
    // Read only entries actually presented in this open inbox. Future events
    // still become unread when the sheet is closed.
    if (inbox.items.any((item) => !item.read && !_seen.contains(item.id))) {
      _seen.addAll(inbox.items.map((item) => item.id));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(inbox.markAllRead());
      });
    }
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .72,
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Text(
              'Notifications',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (inbox.items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    textStyle: Theme.of(context).textTheme.labelLarge,
                  ),
                  onPressed: inbox.clear,
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  label: const Text('Clear notifications'),
                ),
              ),
            ),
          Expanded(
            child:
                inbox.items.isEmpty
                    ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.notifications_none_rounded,
                              size: 36,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'You’re all caught up',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Export updates and sync notices will appear here',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    )
                    : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                      itemCount: inbox.items.length,
                      separatorBuilder:
                          (_, __) => const Divider(
                            indent: 64,
                            endIndent: 16,
                            height: 1,
                          ),
                      itemBuilder: (_, index) {
                        final item = inbox.items[index];
                        final deleteBackground = Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          decoration: BoxDecoration(
                            color: colors.error,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            color: colors.onError,
                          ),
                        );
                        return Dismissible(
                          key: ValueKey('notification_${item.id}'),
                          direction: DismissDirection.endToStart,
                          background: deleteBackground,
                          onDismissed: (_) => unawaited(inbox.remove(item.id)),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            leading: CircleAvatar(
                              backgroundColor: colors.primary.withValues(
                                alpha: .12,
                              ),
                              child: Icon(
                                item.kind == NotificationKind.export
                                    ? Icons.task_alt_rounded
                                    : Icons.sync_problem_rounded,
                                color: colors.primary,
                              ),
                            ),
                            title: Text(
                              item.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.body),
                                  const SizedBox(height: 8),
                                  Text(
                                    DateFormat(
                                      'd MMM, h:mm a',
                                    ).format(item.createdAt.toLocal()),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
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
