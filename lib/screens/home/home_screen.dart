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
import '../../data/page_model.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/create_new_sheet.dart';
import '../../data/library_item.dart';
import '../../widgets/library/library_browser.dart';
import '../settings/cloud_backup_sheet.dart';
import '../folders/widgets/create_edit_folder_sheet.dart';
import '../pages/notebooks/notebook_creation_dialog.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.userId,
    this.favouritesOnly = false,
  });

  final bool favouritesOnly;

  final String userId;

  static const List<CreateOption> _createOptions = [
    CreateOption(
      value: 'folder',
      icon: Icons.folder_outlined,
      label: 'Folder',
      description: 'Organize related pages together',
    ),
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

  Future<void> _showCreateMenu(BuildContext context, WidgetRef ref) async {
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
            title: 'Create New',
            options: _createOptions,
          ),
    );
    if (selected == null || !context.mounted) return;

    if (selected == 'folder') {
      await _createFolder(context, ref);
      return;
    }
    if (selected == PageType.quicknote) {
      final page = await ref
          .read(notebookRepositoryProvider)
          .createQuickNote(userId: userId);
      if (context.mounted) _openHomePage(context, page);
      return;
    }
    if (selected == PageType.notebook) {
      final options = await showNotebookCreationDialog(context);
      if (options == null || !context.mounted) return;
      final page = await ref
          .read(notebookRepositoryProvider)
          .createNotebook(
            userId: userId,
            title: options.title.isEmpty ? null : options.title,
            size: options.size,
            orientation: options.orientation,
            defaultPaperTemplate: options.paperTemplate,
          );
      if (context.mounted) _openHomePage(context, page);
      return;
    }

    final page = await ref
        .read(textDocRepositoryProvider)
        .createPage(userId: userId, pageType: selected);
    if (context.mounted) _openHomePage(context, page);
  }

  Future<void> _createFolder(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<FolderFormResult>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (_) => const CreateEditFolderSheet(),
    );
    if (result == null) return;

    await ref
        .read(folderRepositoryProvider)
        .createFolder(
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

  Future<void> _confirmDeleteFolder(
    BuildContext context,
    WidgetRef ref,
    Folder folder,
  ) async {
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
    }
  }

  void _openFolder(BuildContext context, Folder folder) {
    // `extra` hands the object straight through so FolderScreen doesn't
    // need to refetch it; folder_detail_loader.dart falls back to a lookup
    // if extra isn't available (e.g. on a deep link).
    context.push('/folders/${folder.id}', extra: folder);
  }

  void _openHomePage(BuildContext context, NotePage page) {
    context.go('/pages/${page.pageType}/${page.id}', extra: page);
  }

  Future<void> _renamePage(
    BuildContext context,
    WidgetRef ref,
    NotePage page,
  ) async {
    final controller = TextEditingController(text: page.pageTitle ?? '');
    final title = await showDialog<String>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Rename page'),
            content: TextField(controller: controller, autofocus: true),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed:
                    () => Navigator.pop(dialogContext, controller.text.trim()),
                child: const Text('Save'),
              ),
            ],
          ),
    );
    if (title != null) {
      await ref
          .read(textDocRepositoryProvider)
          .editPage(page, pageTitle: title);
    }
  }

  Future<void> _confirmDeletePage(
    BuildContext context,
    WidgetRef ref,
    NotePage page,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Delete page?'),
            content: Text('"${page.displayTitle}" will be removed.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(foldersProvider);
    final pages = ref.watch(
      favouritesOnly ? libraryPagesProvider : homePagesProvider,
    );
    final profile = ref.watch(profileProvider).valueOrNull;
    final avatar = ref.watch(libraryAvatarProvider).valueOrNull;
    final notification = ref.watch(syncErrorProvider).valueOrNull;
    ref.listen<AsyncValue<String>>(syncErrorProvider, (_, next) {
      final message = next.valueOrNull;
      if (message != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    });
    return Scaffold(
      body: LibraryBrowser(
        key: ValueKey('library_$userId'),
        userId: userId,
        favouritesOnly: favouritesOnly,
        items: [
          for (final folder in folders.valueOrNull ?? <Folder>[])
            LibraryItem.folder(folder),
          for (final page in pages.valueOrNull ?? <NotePage>[])
            LibraryItem.page(page),
        ],
        loading: folders.isLoading || pages.isLoading,
        error:
            folders.hasError || pages.hasError ? 'Library unavailable' : null,
        online: ref.watch(isOnlineProvider).valueOrNull ?? true,
        notification: notification,
        profileName: profile?.fullName ?? '',
        avatarUrl: avatar,
        onCreate: () => _showCreateMenu(context, ref),
        onOpen:
            (item) =>
                item.folder != null
                    ? _openFolder(context, item.folder!)
                    : _openHomePage(context, item.page!),
        onRename:
            (item) =>
                item.folder != null
                    ? _editFolder(context, ref, item.folder!)
                    : _renamePage(context, ref, item.page!),
        onDelete:
            (item) =>
                item.folder != null
                    ? _confirmDeleteFolder(context, ref, item.folder!)
                    : _confirmDeletePage(context, ref, item.page!),
        onFavourite: (item, value) async {
          if (item.folder != null) {
            await ref
                .read(folderRepositoryProvider)
                .editFolder(item.folder!, isBookmarked: value);
          } else {
            await ref
                .read(textDocRepositoryProvider)
                .editPage(item.page!, isBookmarked: value);
          }
        },
        onRefresh: () async {
          await Future.wait([
            ref.read(folderRepositoryProvider).syncAll(userId),
            ref.read(textDocRepositoryProvider).syncAll(userId),
            ref.read(notebookRepositoryProvider).syncAll(userId),
          ]);
          ref.invalidate(foldersProvider);
          ref.invalidate(
            favouritesOnly ? libraryPagesProvider : homePagesProvider,
          );
        },
        onCloud: () => showCloudBackupStatus(context),
        onProfile:
            () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              builder:
                  (sheetContext) => SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            profile?.fullName ?? 'Your account',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            profile?.email ?? '',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          ListTile(
                            leading: const Icon(Icons.manage_accounts_outlined),
                            title: const Text('Account settings'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () {
                              Navigator.pop(sheetContext);
                              context.go('/settings');
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
            ),
      ),
    );
  }
}
