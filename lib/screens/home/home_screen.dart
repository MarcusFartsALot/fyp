// lib/screens/home/home_screen.dart
//
// Home now doubles as the folder list: it shows every folder the user has
// (offline-first, from local SQLite) and is the entry point for creating a
// Folder, Quicknote, Notebook, or Text Doc. Tapping a folder opens
// FolderScreen — the "inside the folder" view where pages get created.

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/folder_model.dart';
import '../../data/page_model.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/create_new_sheet.dart';
import '../../widgets/common/jm_surface_card.dart';
import '../../widgets/folders/folder_card.dart';
import '../../widgets/pages/page_card.dart';
import '../debug/local_db_debug_screen.dart';
import '../folders/widgets/create_edit_folder_sheet.dart';
import '../pages/notebooks/notebook_creation_dialog.dart';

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
    final foldersAsync = ref.watch(foldersProvider);
    final homePagesAsync = ref.watch(homePagesProvider);
    final isOnline = ref.watch(isOnlineProvider).value ?? true;

    // Surfaces sync failures (RLS rejections, FK violations, etc.) directly
    // on screen instead of only in debug logs — this is an event stream, so
    // `ref.listen` (fires once per error) not `ref.watch` (would rebuild).
    ref.listen<AsyncValue<String>>(syncErrorProvider, (previous, next) {
      final message = next.valueOrNull;
      if (message == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppColors.error,
          duration: const Duration(seconds: 6),
        ),
      );
    });

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72 + (MediaQuery.textScalerOf(context).scale(20) - 20),
        title: Row(
          children: [
            const JMIconBadge(
              icon: Icons.auto_stories_outlined,
              size: 42,
              iconSize: 21,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'J&M Notes',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    'SMART NOTE WORKSPACE',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.secondaryTextOf(context),
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Icon(
              isOnline ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
              size: 20,
              color:
                  isOnline
                      ? AppColors.success
                      : AppColors.secondaryTextOf(context),
            ),
          ),
          if (kDebugMode)
            IconButton(
              icon: const Icon(Icons.storage_outlined),
              tooltip: 'Inspect local DB (debug)',
              onPressed:
                  () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const LocalDbDebugScreen(),
                    ),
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
      body: homePagesAsync.when(
        data:
            (homePages) => foldersAsync.when(
              data: (folders) {
                if (folders.isEmpty && homePages.isEmpty) {
                  return _EmptyHome(
                    onCreate: () => _showCreateMenu(context, ref),
                  );
                }
                return RefreshIndicator(
                  onRefresh:
                      () => ref.read(folderRepositoryProvider).syncAll(userId),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    children: [
                      if (folders.isNotEmpty) ...[
                        JMSectionLabel(
                          title: 'Folders',
                          trailing:
                              '${folders.length} ${folders.length == 1 ? 'folder' : 'folders'}',
                        ),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final textScale =
                                MediaQuery.textScalerOf(context).scale(14) / 14;
                            final minTileWidth =
                                156 * textScale.clamp(1.0, 1.5);
                            final columns = ((constraints.maxWidth + 14) /
                                    (minTileWidth + 14))
                                .floor()
                                .clamp(1, 6);
                            return GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    mainAxisSpacing: 14,
                                    crossAxisSpacing: 14,
                                    mainAxisExtent: 112 + 64 * textScale,
                                  ),
                              itemCount: folders.length,
                              itemBuilder: (context, i) {
                                final folder = folders[i];
                                return FolderCard(
                                  folder: folder,
                                  onTap: () => _openFolder(context, folder),
                                  onEdit:
                                      () => _editFolder(context, ref, folder),
                                  onDelete:
                                      () => _confirmDeleteFolder(
                                        context,
                                        ref,
                                        folder,
                                      ),
                                );
                              },
                            );
                          },
                        ),
                      ],
                      if (homePages.isNotEmpty) ...[
                        JMSectionLabel(
                          title: 'My notes',
                          trailing:
                              '${homePages.length} ${homePages.length == 1 ? 'page' : 'pages'}',
                        ),
                        ...homePages.map(
                          (page) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: PageCard(
                              page: page,
                              onTap: () => _openHomePage(context, page),
                              onRename: () => _renamePage(context, ref, page),
                              onDelete:
                                  () => _confirmDeletePage(context, ref, page),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error:
                  (e, _) => Center(child: Text('Could not load folders: $e')),
            ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load notes: $e')),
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
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: JMSurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const JMIconBadge(
                  icon: Icons.auto_stories_outlined,
                  size: 64,
                  iconSize: 30,
                ),
                const SizedBox(height: 20),
                Text(
                  'Welcome to J&M',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'Create a folder, quicknote, notebook, or text doc to get started.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.secondaryTextOf(context),
                  ),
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
        ),
      ),
    );
  }
}
