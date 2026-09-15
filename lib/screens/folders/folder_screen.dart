// lib/screens/folders/folder_screen.dart
//
// The "inside the folder" view. Quick notes, text documents, and notebooks
// get created and listed here, each tagged with
// folder_id = folder.id. There is no "Folder" option in the create menu:
// folders can't be nested.
//
// Editing/deleting the folder itself is also available here (via the "..."
// menu) as a convenience, in addition to the same actions on the Home grid.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/folder_model.dart';
import '../../data/page_model.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/create_new_sheet.dart';
import '../../widgets/common/jm_surface_card.dart';
import '../../widgets/pages/page_card.dart';
import '../pages/notebooks/notebook_creation_dialog.dart';
import 'widgets/create_edit_folder_sheet.dart';

class FolderScreen extends ConsumerWidget {
  final Folder folder;

  const FolderScreen({super.key, required this.folder});

  static const List<CreateOption> _pageTypeOptions = [
    CreateOption(
      value: PageType.quicknote,
      icon: Icons.bolt_outlined,
      label: 'Quicknote',
      description: 'Start writing on narrow-ruled paper',
    ),
    CreateOption(
      value: PageType.notebook,
      icon: Icons.menu_book_outlined,
      label: 'Notebook',
      description: 'Start a structured notebook page',
    ),
    CreateOption(
      value: PageType.textdoc,
      icon: Icons.description_outlined,
      label: 'Text Doc',
      description: 'Write a plain text document',
    ),
  ];

  Future<void> _showCreatePageMenu(
    BuildContext context,
    WidgetRef ref,
    String userId,
  ) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder:
          (_) => const CreateNewSheet(
            title: 'Add to Folder',
            options: _pageTypeOptions,
          ),
    );
    if (selected == null || !context.mounted) return;

    if (selected == PageType.quicknote) {
      final page = await ref
          .read(notebookRepositoryProvider)
          .createQuickNote(userId: userId, folderId: folder.id);
      if (context.mounted) _openPage(context, page);
      return;
    }

    if (selected == PageType.notebook) {
      final options = await showNotebookCreationDialog(context);
      if (options == null || !context.mounted) return;
      final page = await ref
          .read(notebookRepositoryProvider)
          .createNotebook(
            userId: userId,
            folderId: folder.id,
            title: options.title.isEmpty ? null : options.title,
            size: options.size,
            orientation: options.orientation,
            defaultPaperTemplate: options.paperTemplate,
          );
      if (context.mounted) _openPage(context, page);
      return;
    }

    final page = await ref
        .read(textDocRepositoryProvider)
        .createPage(userId: userId, folderId: folder.id, pageType: selected);

    if (!context.mounted) return;
    _openPage(context, page);
  }

  void _openPage(BuildContext context, NotePage page) {
    context.go(
      '/folders/${folder.id}/pages/${page.pageType}/${page.id}',
      extra: page,
    );
  }

  Future<void> _renamePage(
    BuildContext context,
    WidgetRef ref,
    NotePage page,
  ) async {
    final ctrl = TextEditingController(text: page.pageTitle ?? '');
    final newTitle = await showDialog<String>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Rename page'),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Page title'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                child: const Text('Save'),
              ),
            ],
          ),
    );
    if (newTitle == null) return;
    await ref
        .read(textDocRepositoryProvider)
        .editPage(page, pageTitle: newTitle);
  }

  Future<void> _confirmDeletePage(
    BuildContext context,
    WidgetRef ref,
    NotePage page,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Delete page?'),
            content: Text(
              '"${page.displayTitle}" will be removed. This can\'t be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'Delete',
                  style: TextStyle(color: AppColors.error),
                ),
              ),
            ],
          ),
    );
    if (confirmed == true) {
      await ref.read(textDocRepositoryProvider).deletePage(page);
    }
  }

  Future<void> _editFolder(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<FolderFormResult>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (_) => CreateEditFolderSheet(existing: folder),
    );
    if (result == null) return;

    await ref
        .read(folderRepositoryProvider)
        .editFolder(
          folder,
          folderName: result.name,
          icon: result.icon,
          color: result.color,
        );
  }

  Future<void> _confirmDeleteFolder(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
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
                child: const Text(
                  'Delete',
                  style: TextStyle(color: AppColors.error),
                ),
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
    final user = ref.watch(currentUserProvider);
    final color = folder.displayColor;

    if (user == null) return const SizedBox.shrink();
    final userId = user.id;

    final pagesAsync = ref.watch(pagesForFolderProvider(folder.id));

    // Same pattern as Home: surface page sync failures as SnackBars.
    ref.listen<AsyncValue<String>>(textDocSyncErrorProvider, (previous, next) {
      final message = next.valueOrNull;
      if (message == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: AppColors.error),
      );
    });

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Row(
          children: [
            JMIconBadge(
              icon: folder.displayIcon,
              color: color,
              size: 38,
              iconSize: 20,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                folder.folderName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'edit') _editFolder(context, ref);
              if (value == 'delete') _confirmDeleteFolder(context, ref);
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit Folder')),
                  PopupMenuItem(value: 'delete', child: Text('Delete Folder')),
                ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreatePageMenu(context, ref, userId),
        icon: const Icon(Icons.add),
        label: const Text('New Page'),
      ),
      body: pagesAsync.when(
        data: (pages) {
          if (pages.isEmpty) {
            return _EmptyFolder(
              color: color,
              icon: folder.displayIcon,
              onCreate: () => _showCreatePageMenu(context, ref, userId),
            );
          }
          return RefreshIndicator(
            onRefresh:
                () => ref.read(textDocRepositoryProvider).syncAll(userId),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
              children: [
                JMSectionLabel(
                  title: 'Pages',
                  trailing:
                      '${pages.length} ${pages.length == 1 ? 'page' : 'pages'}',
                ),
                ...pages.map(
                  (page) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PageCard(
                      page: page,
                      onTap: () => _openPage(context, page),
                      onRename: () => _renamePage(context, ref, page),
                      onDelete: () => _confirmDeletePage(context, ref, page),
                      onFavourite: () async {
                        try {
                          await ref
                              .read(textDocRepositoryProvider)
                              .editPage(page, isBookmarked: !page.isBookmarked);
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Could not save favourite. Please try again.',
                                ),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load pages: $e')),
      ),
    );
  }
}

class _EmptyFolder extends StatelessWidget {
  final Color color;
  final IconData icon;
  final VoidCallback onCreate;

  const _EmptyFolder({
    required this.color,
    required this.icon,
    required this.onCreate,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: JMSurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              JMIconBadge(icon: icon, color: color, size: 64, iconSize: 30),
              const SizedBox(height: 20),
              Text(
                'This folder is empty',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                'Add a quicknote, notebook, or text doc to get started.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.secondaryTextOf(context),
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onCreate,
                icon: const Icon(Icons.add),
                label: const Text('New Page'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
