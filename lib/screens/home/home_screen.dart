// lib/screens/home/home_screen.dart
//
// Home now doubles as the folder list: it shows every folder the user has
// (offline-first, from local SQLite) and is the entry point for creating a
// Folder, Quicknote, Notebook, or Text Doc. Tapping a folder opens
// FolderScreen — the "inside the folder" view where pages get created.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/folder_model.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/create_new_sheet.dart';
import '../../widgets/folders/folder_card.dart';
import '../folders/widgets/create_edit_folder_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.userId});

  final String userId;

  static const List<CreateOption> _createOptions = [
    CreateOption(
      value: 'folder',
      icon: Icons.folder_outlined,
      label: 'Folder',
      description: 'Organize related pages together',
    ),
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

  Future<void> _showCreateMenu(BuildContext context, WidgetRef ref) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const CreateNewSheet(
        title: 'Create New',
        options: _createOptions,
      ),
    );
    if (selected == null || !context.mounted) return;

    if (selected == 'folder') {
      await _createFolder(context, ref);
    } else {
      // Quicknote / Notebook / Text Doc creation is the next piece of work —
      // these page types get created *inside* a folder (see FolderScreen).
      _showComingSoon(context, selected);
    }
  }

  Future<void> _createFolder(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<FolderFormResult>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const CreateEditFolderSheet(),
    );
    if (result == null) return;

    await ref.read(folderRepositoryProvider).createFolder(
      userId: userId,
      folderName: result.name,
      icon: result.icon,
      color: result.color,
    );
  }

  Future<void> _editFolder(
      BuildContext context,
      WidgetRef ref,
      Folder folder,
      ) async {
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

  Future<void> _confirmDeleteFolder(
      BuildContext context,
      WidgetRef ref,
      Folder folder,
      ) async {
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
    }
  }

  void _showComingSoon(BuildContext context, String value) {
    final label = switch (value) {
      'quicknote' => 'Quicknote',
      'notebook' => 'Notebook',
      'textdoc' => 'Text Doc',
      _ => value,
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label creation is coming soon.')),
    );
  }

  void _openFolder(BuildContext context, Folder folder) {
    // `extra` hands the object straight through so FolderScreen doesn't
    // need to refetch it; folder_detail_loader.dart falls back to a lookup
    // if extra isn't available (e.g. on a deep link).
    context.push('/folders/${folder.id}', extra: folder);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foldersAsync = ref.watch(foldersProvider);
    final isOnline = ref.watch(isOnlineProvider).value ?? true;

    return Scaffold(
      appBar: AppBar(
        title: const Text('J&M Notes'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Icon(
              isOnline ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
              size: 20,
              color: isOnline ? AppColors.success : AppColors.textSecondary,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => context.go('/settings'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateMenu(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Create New'),
      ),
      body: foldersAsync.when(
        data: (folders) {
          if (folders.isEmpty) {
            return _EmptyHome(onCreate: () => _showCreateMenu(context, ref));
          }
          return RefreshIndicator(
            onRefresh: () => ref.read(folderRepositoryProvider).syncAll(userId),
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 1.05,
              ),
              itemCount: folders.length,
              itemBuilder: (context, i) {
                final folder = folders[i];
                return FolderCard(
                  folder: folder,
                  onTap: () => _openFolder(context, folder),
                  onEdit: () => _editFolder(context, ref, folder),
                  onDelete: () => _confirmDeleteFolder(context, ref, folder),
                );
              },
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load folders: $e')),
      ),
    );
  }
}

class _EmptyHome extends StatelessWidget {
  final VoidCallback onCreate;

  const _EmptyHome({required this.onCreate});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.home_outlined, size: 80, color: AppColors.textDisabled),
            const SizedBox(height: 20),
            Text('Welcome to J&M', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              'Create a folder, quicknote, notebook, or text doc to get started.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add),
              label: const Text('Create New'),
            ),
          ],
        ),
      ),
    );
  }
}