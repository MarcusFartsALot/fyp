// lib/widgets/folders/folder_card.dart
//
// Shared folder tile used in the Home screen grid. Tapping the card opens
// the folder; the "..." menu handles edit/delete for the folder itself.

import 'package:flutter/material.dart';
import '../../data/folder_model.dart';
import '../../theme/app_theme.dart';
import '../common/jm_surface_card.dart';

class FolderCard extends StatelessWidget {
  final Folder folder;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const FolderCard({
    super.key,
    required this.folder,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final color = folder.displayColor;

    return JMSurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              JMIconBadge(icon: folder.displayIcon, color: color),
              PopupMenuButton<String>(
                tooltip: 'Folder actions',
                icon: Icon(
                  Icons.more_horiz,
                  size: 22,
                  color: AppColors.secondaryTextOf(context),
                ),
                onSelected: (value) {
                  if (value == 'edit') onEdit();
                  if (value == 'delete') onDelete();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          const Spacer(),
          Text(
            folder.folderName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            folder.isPendingSync ? 'Folder · Pending sync' : 'Folder',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.secondaryTextOf(context),
                ),
          ),
        ],
      ),
    );
  }
}
