import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/app_notification.dart';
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
          useRootNavigator: true,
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
                      padding: EdgeInsets.fromLTRB(
                        20,
                        0,
                        20,
                        24 + MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: inbox.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (_, index) {
                        final item = inbox.items[index];
                        final expanded = _expandedIds.contains(item.id);
                        final unread = !inbox.isRead(item.id);
                        return _AnnouncementCard(
                          item: item,
                          expanded: expanded,
                          onRead:
                              unread
                                  ? () => unawaited(inbox.markRead([item.id]))
                                  : null,
                          onToggleExpanded: () {
                            setState(() {
                              if (expanded) {
                                _expandedIds.remove(item.id);
                              } else {
                                _expandedIds.add(item.id);
                              }
                            });
                          },
                        );
                      },
                    ),
          ),
        ],
      ),
    );
  }
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({
    required this.item,
    required this.expanded,
    required this.onRead,
    required this.onToggleExpanded,
  });

  static const _previewLines = 2;
  // Limit spacing fixes to joined words in prose so URLs and version numbers
  // can be displayed as written.
  static final _joinedSentence = RegExp(
    r'(^|\s)\p{Ll}{3,}[.!?](?=\p{Lu}\p{Ll}+\s)',
    unicode: true,
  );

  final AppAnnouncement item;
  final bool expanded;
  final VoidCallback? onRead;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unread = onRead != null;
    final body = item.body.trim().replaceAllMapped(
      _joinedSentence,
      (match) => '${match[0]} ',
    );
    final publishedAt = item.publishedAt?.toLocal();
    final date =
        publishedAt == null
            ? 'Update'
            : MaterialLocalizations.of(context).formatMediumDate(publishedAt);

    return Material(
      color: colors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color:
              unread
                  ? colors.primary.withValues(alpha: .45)
                  : colors.outlineVariant.withValues(alpha: .5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('notification_${item.id}'),
        onTap: onRead,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bodyStyle = theme.textTheme.bodyMedium;
              final defaultText = DefaultTextStyle.of(context);
              final effectiveStyle = defaultText.style.merge(bodyStyle);
              final painter = TextPainter(
                text: TextSpan(
                  text: body,
                  style:
                      MediaQuery.boldTextOf(context)
                          ? effectiveStyle.merge(
                            const TextStyle(fontWeight: FontWeight.bold),
                          )
                          : effectiveStyle,
                ),
                maxLines: _previewLines,
                ellipsis: '…',
                textScaler: MediaQuery.textScalerOf(context),
                textDirection: Directionality.of(context),
                locale: Localizations.maybeLocaleOf(context),
              )..layout(maxWidth: constraints.maxWidth);
              final canExpand = painter.didExceedMaxLines;
              painter.dispose();
              final showFullBody = canExpand && expanded;

              return AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.topCenter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            date,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (unread)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.primaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              child: Text(
                                'New',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.onPrimaryContainer,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(item.title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(
                      body,
                      textAlign: TextAlign.start,
                      maxLines: showFullBody ? null : _previewLines,
                      overflow:
                          showFullBody
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                      softWrap: true,
                      locale: Localizations.maybeLocaleOf(context),
                      style:
                          showFullBody
                              ? bodyStyle?.copyWith(height: 1.55)
                              : bodyStyle,
                    ),
                    if (canExpand)
                      TextButton(
                        style: TextButton.styleFrom(
                          alignment: AlignmentDirectional.centerStart,
                          padding: EdgeInsets.zero,
                        ),
                        onPressed: () {
                          onRead?.call();
                          onToggleExpanded();
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(showFullBody ? 'Show less' : 'Expand'),
                            const SizedBox(width: 4),
                            Icon(
                              showFullBody
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
