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
import '../../widgets/common/library_action.dart';
import '../../data/library_item.dart';
import '../../widgets/library/library_browser.dart';
import '../settings/cloud_backup_sheet.dart';
import '../settings/profile_sheet.dart';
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
      value: 'live_transcription',
      icon: Icons.mic_outlined,
      label: 'Live Transcription',
      description: 'Transcribe speech with your local computer',
    ),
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
    if (selected == 'live_transcription') {
      context.push('/transcription');
      return;
    }

    if (selected == 'folder') {
      await _createFolder(context, ref);
      return;
    }
    if (selected == PageType.quicknote) {
      final page = await ref
          .read(notebookRepositoryProvider)
          .createQuickNote(userId: userId, isFavourite: favouritesOnly);
      if (context.mounted) _openHomePage(context, page);
      return;
    }
    if (selected == PageType.notebook) {
      final options = await showNotebookCreationDialog(context, userId: userId);
      if (options == null || !context.mounted) return;
      final page = await ref
          .read(notebookRepositoryProvider)
          .createNotebook(
            userId: userId,
            isFavourite: favouritesOnly,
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
        .createPage(
          userId: userId,
          pageType: selected,
          isFavourite: favouritesOnly,
        );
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
          isFavourite: favouritesOnly,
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
            title: const Text('Move folder to Trash?'),
            content: Text(
              '"${folder.folderName}" and everything inside it will move to Trash and can be restored '
              "You can restore it from Trash Bin",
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
            title: const Text('Move document to Trash?'),
            content: Text(
              '"${page.displayTitle}" will move to Trash and can be restored',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(foldersProvider);
    final pages = ref.watch(
      favouritesOnly ? libraryPagesProvider : homePagesProvider,
    );
    final profile = ref.watch(profileProvider).valueOrNull;
    final avatar = ref.watch(libraryAvatarProvider).valueOrNull;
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
        profileName: profile?.fullName ?? '',
        avatarUrl: avatar,
        onCreate:
            () =>
                runLibraryAction(context, () => _showCreateMenu(context, ref)),
        onSearch: () => context.push('/search'),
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
                    ? runLibraryAction(
                      context,
                      () => _confirmDeleteFolder(context, ref, item.folder!),
                    )
                    : runLibraryAction(
                      context,
                      () => _confirmDeletePage(context, ref, item.page!),
                    ),
        onFavourite: (item, value) async {
          if (item.folder != null) {
            await ref
                .read(folderRepositoryProvider)
                .editFolder(item.folder!, isFavourite: value);
          } else {
            await ref
                .read(textDocRepositoryProvider)
                .editPage(item.page!, isFavourite: value);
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
        onProfile: () => showLibraryProfile(context, userId),
      ),
    );
  }
}
