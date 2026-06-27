// lib/widgets/page/page_list_tile.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../models/models.dart';
import '../../theme/app_theme.dart';

class PageListTile extends StatelessWidget {
  final NotePage page;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onToggleBookmark;
  final Color notebookColor;

  const PageListTile({
    super.key,
    required this.page,
    required this.onTap,
    required this.onDelete,
    required this.onToggleBookmark,
    required this.notebookColor,
  });

  @override
  Widget build(BuildContext context) {
    final timeAgo = timeago.format(page.updatedAt);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE8EAED)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            // Color indicator
            Container(
              width: 4,
              height: 52,
              decoration: BoxDecoration(
                color: notebookColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 14),

            // Content
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          page.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (page.isBookmarked)
                        const Icon(Icons.bookmark,
                            size: 16, color: AppColors.warning),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      // Processing status badge
                      _StatusBadge(status: page.processingStatus),
                      const SizedBox(width: 8),
                      Text(
                        timeAgo,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Actions
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert,
                  color: AppColors.textSecondary, size: 20),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              onSelected: (v) {
                if (v == 'bookmark') onToggleBookmark();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'bookmark',
                  child: Row(
                    children: [
                      Icon(
                        page.isBookmarked
                            ? Icons.bookmark_remove_outlined
                            : Icons.bookmark_add_outlined,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Text(page.isBookmarked
                          ? 'Remove bookmark'
                          : 'Add bookmark'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline,
                          color: AppColors.error, size: 18),
                      SizedBox(width: 10),
                      Text('Delete',
                          style: TextStyle(color: AppColors.error)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final ProcessingStatus status;
  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (status) {
      ProcessingStatus.completed => (AppColors.success, 'AI Notes Ready'),
      ProcessingStatus.processing => (AppColors.warning, 'Processing…'),
      ProcessingStatus.failed => (AppColors.error, 'Failed'),
      ProcessingStatus.pending => (AppColors.textDisabled, 'Draft'),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}