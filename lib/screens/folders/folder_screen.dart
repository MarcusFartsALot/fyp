import '../../widgets/common/library_action.dart';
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
import '../../data/library_item.dart';
import '../../widgets/library/library_browser.dart';
import '../home/home_shell.dart';
import '../settings/profile_sheet.dart';
import '../settings/cloud_backup_sheet.dart';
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
      final options = await showNotebookCreationDialog(context, userId: userId);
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
            title: const Text('Move document to Trash?'),
            content: Text(
              '"${page.displayTitle}" will move to Trash and can be restored.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'Move to Trash',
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
    final editing =
        ref
            .read(foldersProvider)
            .valueOrNull
            ?.where((f) => f.id == folder.id)
            .firstOrNull ??
        folder;
    final result = await showModalBottomSheet<FolderFormResult>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (_) => CreateEditFolderSheet(existing: editing),
    );
    if (result == null) return;

    await ref
        .read(folderRepositoryProvider)
        .editFolder(
          editing,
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
            title: const Text('Move folder to Trash?'),
            content: Text(
              '"${folder.folderName}" and everything inside it will move to Trash. '
              "You can restore them from Trash Bin.",
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'Move to Trash',
                  style: TextStyle(color: AppColors.error),
                ),
              ),
            ],
          ),
    );
    if (confirmed == true) {
      await ref.read(folderRepositoryProvider).deleteFolder(folder);
      ref.invalidate(homePagesProvider);
      ref.invalidate(libraryPagesProvider);
      if (context.mounted) context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null || user.id != folder.userId) {
      return const SizedBox.shrink();
    }
    final pages = ref.watch(pagesForFolderProvider(folder.id));
    final profile = ref.watch(profileProvider).valueOrNull;
    final avatar = ref.watch(libraryAvatarProvider).valueOrNull;
    final currentFolder =
        ref
            .watch(foldersProvider)
            .valueOrNull
            ?.where((f) => f.id == folder.id)
            .firstOrNull ??
        folder;
    return Scaffold(
      bottomNavigationBar: LibraryNavigationBar(
        selectedIndex: 0,
        onDestinationSelected:
            (index) => context.go(['/home', '/favourites', '/settings'][index]),
      ),
      body: LibraryBrowser(
        key: ValueKey('folder_${user.id}_${folder.id}'),
        userId: user.id,
        folderName: currentFolder.folderName,
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/home');
          }
        },
        folderActions: PopupMenuButton<String>(
          tooltip: 'Folder actions',
          icon: const Icon(Icons.more_horiz_rounded),
          position: PopupMenuPosition.under,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          onSelected: (value) {
            if (value == 'edit') {
              _editFolder(context, ref);
            } else {
              _confirmDeleteFolder(context, ref);
            }
          },
          itemBuilder:
              (_) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Edit folder'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.delete_outline_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: const Text('Move to Trash'),
                  ),
                ),
              ],
        ),
        items: [
          for (final page in pages.valueOrNull ?? <NotePage>[])
            LibraryItem.page(page),
        ],
        loading: pages.isLoading,
        error: pages.hasError ? 'Could not load folder' : null,
        profileName: profile?.fullName ?? '',
        avatarUrl: avatar,
        online: ref.watch(isOnlineProvider).valueOrNull ?? true,
        notification: ref.watch(textDocSyncErrorProvider).valueOrNull,
        onOpen: (item) => _openPage(context, item.page!),
        onRename: (item) => _renamePage(context, ref, item.page!),
        onDelete:
            (item) => runLibraryAction(
              context,
              () => _confirmDeletePage(context, ref, item.page!),
            ),
        onFavourite: (item, value) async {
          await ref
              .read(textDocRepositoryProvider)
              .editPage(item.page!, isFavourite: value);
        },
        onCreate:
            () => runLibraryAction(
              context,
              () => _showCreatePageMenu(context, ref, user.id),
            ),
        onRefresh: () async {
          await ref.read(textDocRepositoryProvider).syncAll(user.id);
          await ref.read(notebookRepositoryProvider).syncAll(user.id);
          ref.invalidate(pagesForFolderProvider(folder.id));
        },
        onCloud: () => showCloudBackupStatus(context),
        onProfile: () => showLibraryProfile(context, user.id),
      ),
    );
  }
}
