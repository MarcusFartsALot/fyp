import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/library_item.dart';
import '../../local/local_database.dart';
import '../../providers/providers.dart';
import '../../widgets/library/library_preview.dart';

final trashItemsProvider = FutureProvider.autoDispose
    .family<List<LibraryItem>, String>((ref, userId) async {
      ref.watch(foldersProvider);
      ref.watch(libraryPagesProvider);
      final local = LocalDatabase.instance;
      return [
        for (final folder in await local.getTrashedFolders(userId))
          LibraryItem.folder(folder),
        for (final page in await local.getTrashedPages(userId))
          LibraryItem.page(page),
      ];
    });

Future<void> showTrashBin(BuildContext context, String userId) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => TrashSheet(userId: userId),
    );

class TrashSheet extends ConsumerStatefulWidget {
  const TrashSheet({super.key, required this.userId});
  final String userId;
  @override
  ConsumerState<TrashSheet> createState() => _TrashSheetState();
}

class _TrashSheetState extends ConsumerState<TrashSheet> {
  bool _busy = false;
  Future<void> _act(LibraryItem item, {bool permanent = false}) async {
    if (permanent) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder:
            (ctx) => AlertDialog(
              title: const Text('Delete permanently?'),
              content: Text(
                '“${item.name}”${item.folder != null ? ' and its documents' : ''} will be permanently deleted. This cannot be undone.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Delete permanently'),
                ),
              ],
            ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      if (item.userId != widget.userId) {
        throw StateError('This item belongs to another account.');
      }
      if (item.folder != null) {
        final repo = ref.read(folderRepositoryProvider);
        if (permanent) {
          await repo.permanentlyDeleteFolder(item.folder!);
        } else {
          await repo.restoreFolder(item.folder!);
        }
      } else {
        final repo = ref.read(textDocRepositoryProvider);
        if (permanent) {
          await repo.permanentlyDeletePage(item.page!);
        } else {
          await repo.restorePage(item.page!);
        }
      }
      ref.invalidate(trashItemsProvider(widget.userId));
      ref.invalidate(homePagesProvider);
      ref.invalidate(libraryPagesProvider);
      ref.invalidate(foldersProvider);
      ref.invalidate(pagesForFolderProvider);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not complete this action. $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(trashItemsProvider(widget.userId));
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .78,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Trash Bin',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close Trash Bin',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Restore items to your library, or delete them permanently. Restoring a folder also restores access to its documents.',
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: items.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error:
                    (e, s) => Center(
                      child: TextButton(
                        onPressed:
                            () => ref.invalidate(
                              trashItemsProvider(widget.userId),
                            ),
                        child: const Text('Could not load Trash. Retry'),
                      ),
                    ),
                data:
                    (items) =>
                        items.isEmpty
                            ? const Center(child: Text('Trash Bin is empty'))
                            : RefreshIndicator(
                              onRefresh: () async {
                                await ref
                                    .read(folderRepositoryProvider)
                                    .syncAll(widget.userId, manual: true);
                                await ref
                                    .read(textDocRepositoryProvider)
                                    .syncAll(widget.userId, manual: true);
                                ref.invalidate(
                                  trashItemsProvider(widget.userId),
                                );
                              },
                              child: ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: [
                                  for (final item in items)
                                    ListTile(
                                      leading: SizedBox(
                                        width: 42,
                                        height: 54,
                                        child: LibraryPreview(item: item),
                                      ),
                                      title: Text(item.name),
                                      subtitle: Text(
                                        item.folder != null
                                            ? 'Folder and its documents'
                                            : 'Document',
                                      ),
                                      trailing: PopupMenuButton<String>(
                                        enabled: !_busy,
                                        tooltip:
                                            'Trash actions for ${item.name}',
                                        onSelected:
                                            (value) => _act(
                                              item,
                                              permanent: value == 'delete',
                                            ),
                                        itemBuilder:
                                            (_) => const [
                                              PopupMenuItem(
                                                value: 'restore',
                                                child: Text('Restore'),
                                              ),
                                              PopupMenuItem(
                                                value: 'delete',
                                                child: Text(
                                                  'Delete permanently',
                                                ),
                                              ),
                                            ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
