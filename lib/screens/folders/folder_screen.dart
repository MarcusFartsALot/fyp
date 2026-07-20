// lib/screens/folders/folder_screen.dart
//
// The "inside the folder" view. This is where pages (quicknotes,
// notebooks, text docs) that belong to this folder get created and listed
// — folder_id on those pages will point back to `folder.id`. There is no
// "Folder" option in this screen's create menu: folders can't be nested.
//
// Editing/deleting the folder itself is also available here (via the "..."
// menu) as a convenience, in addition to the same actions on the Home grid.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/folder_model.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/create_new_sheet.dart';
import 'widgets/create_edit_folder_sheet.dart';

class FolderScreen extends ConsumerWidget {
  final Folder folder;

  const FolderScreen({super.key, required this.folder});

  static const List<CreateOption> _pageTypeOptions = [
    CreateOption(
      value: 'quicknote',
      icon: Icons.bolt_outlined,
      label: 'Quicknote',
      description: 'Capture a fast voice or text note',
    ),
    CreateOption(
      value: 'notebook',
      icon: Icons.menu_book_outlined,
      label: 'Notebook',
      description: 'Start a structured notebook page',
    ),
    CreateOption(
      value: 'textdoc',
      icon: Icons.description_outlined,
      label: 'Text Doc',
      description: 'Write a plain text document',
    ),
  ];

  Future<void> _showCreatePageMenu(BuildContext context) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const CreateNewSheet(
        title: 'Add to Folder',
        options: _pageTypeOptions,
      ),
    );
    if (selected == null || !context.mounted) return;

    // TODO: page creation (quicknote/notebook/textdoc) hooks in here next,
    // inserting with folder_id = folder.id through the same offline-first
    // pattern as FolderRepository.
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Page creation is coming soon.')),
    );
  }

  Future<void> _editFolder(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<FolderFormResult>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => CreateEditFolderSheet(existing: folder),
    );
    if (result == null) return;

    await ref.read(folderRepositoryProvider).editFolder(
      folder,
      folderName: result.name,
      icon: result.icon,
      color: result.color,
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete folder?'),
        content: Text(
          '"${folder.folderName}" and everything inside it will be removed. '
              "This can't be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(folderRepositoryProvider).deleteFolder(folder);
      if (context.mounted) context.pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = folder.displayColor;

    return Scaffold(
      appBar: AppBar(
        title: Text(folder.folderName),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'edit') _editFolder(context, ref);
              if (value == 'delete') _confirmDelete(context, ref);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit Folder')),
              PopupMenuItem(value: 'delete', child: Text('Delete Folder')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreatePageMenu(context),
        icon: const Icon(Icons.add),
        label: const Text('New Page'),
      ),
      // TODO: replace with a list/grid of this folder's pages
      // (ref.watch a pagesForFolderProvider(folder.id) once pages exist).
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(folder.displayIcon, color: color, size: 32),
              ),
              const SizedBox(height: 20),
              Text('This folder is empty', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                'Add a quicknote, notebook, or text doc to get started.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}