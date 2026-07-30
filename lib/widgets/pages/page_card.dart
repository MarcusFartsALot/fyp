// lib/widgets/pages/page_card.dart
//
// List tile for a single page inside a folder. Icon/color vary by
// page_type; the "..." menu handles rename/delete for the page itself.

import 'package:flutter/material.dart';
import '../../data/page_model.dart';
import '../../theme/app_theme.dart';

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

  const PageCard({
    super.key,
    required this.page,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final icon = iconForPageType(page.pageType);

    return Material(
      color: AppColors.cardBackground,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE8EAED)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: AppColors.primary, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      page.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text(
                          labelForPageType(page.pageType),
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if (page.isPendingSync) ...[
                          const SizedBox(width: 8),
                          Icon(Icons.cloud_off_outlined,
                              size: 12, color: AppColors.textSecondary),
                          const SizedBox(width: 3),
                          Text(
                            'Pending sync',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  if (value == 'rename') onRename();
                  if (value == 'delete') onDelete();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}