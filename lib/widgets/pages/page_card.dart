// lib/widgets/pages/page_card.dart
//
// List tile for a single page inside a folder. Icon/color vary by
// page_type; the "..." menu handles rename/delete for the page itself.

import 'package:flutter/material.dart';
import '../../data/page_model.dart';
import '../../theme/app_theme.dart';
import '../common/jm_surface_card.dart';

IconData iconForPageType(String pageType) => switch (pageType) {
  PageType.quicknote => Icons.bolt_outlined,
  PageType.notebook => Icons.menu_book_outlined,
  PageType.textdoc => Icons.description_outlined,
  _ => Icons.insert_drive_file_outlined,
};

String labelForPageType(String pageType) => switch (pageType) {
  PageType.quicknote => 'Quicknote',
  PageType.notebook => 'Notebook',
  PageType.textdoc => 'Text Doc',
  _ => pageType,
};

class PageCard extends StatelessWidget {
  final NotePage page;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback? onFavourite;

  const PageCard({
    super.key,
    required this.page,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
    this.onFavourite,
  });

  @override
  Widget build(BuildContext context) {
    final icon = iconForPageType(page.pageType);

    return JMSurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
      child: Row(
        children: [
          JMIconBadge(icon: icon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  page.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        labelForPageType(page.pageType),
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.secondaryTextOf(context),
                        ),
                      ),
                    ),
                    if (page.isPendingSync) ...[
                      const SizedBox(width: 7),
                      Icon(
                        Icons.cloud_off_outlined,
                        size: 13,
                        color: AppColors.secondaryTextOf(context),
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          'Pending sync',
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(
                            color: AppColors.secondaryTextOf(context),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (onFavourite != null)
            IconButton(
              tooltip:
                  page.isBookmarked
                      ? 'Remove from Favourites'
                      : 'Add to Favourites',
              onPressed: onFavourite,
              icon: Icon(
                page.isBookmarked
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                color: page.isBookmarked ? const Color(0xffe4ad35) : null,
              ),
            ),
          PopupMenuButton<String>(
            tooltip: 'Page actions',
            icon: Icon(
              Icons.more_horiz,
              size: 22,
              color: AppColors.secondaryTextOf(context),
            ),
            onSelected: (value) {
              if (value == 'rename') onRename();
              if (value == 'delete') onDelete();
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
          ),
        ],
      ),
    );
  }
}
