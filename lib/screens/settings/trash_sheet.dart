import '../../widgets/common/jm_bottom_sheet.dart';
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
    showJMBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TrashSheet(userId: userId),
    );

class TrashSheet extends ConsumerStatefulWidget {
  const TrashSheet({super.key, required this.userId});
  final String userId;
  @override
  ConsumerState<TrashSheet> createState() => _TrashSheetState();
}

class _TrashSheetState extends ConsumerState<TrashSheet> {
  final Set<String> _pending = {};
  final Set<String> _completed = {};
  Future<void> _act(LibraryItem item, {bool permanent = false}) async {
    if (_pending.contains(item.key) || _completed.contains(item.key)) return;
    if (permanent) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder:
            (ctx) => AlertDialog(
              title: const Text('Delete permanently?'),
              content: Text(
                '“${item.name}”${item.folder != null ? ' and its documents' : ''} will be permanently deleted; this cannot be undone',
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
    if (!mounted || _pending.contains(item.key)) return;
    setState(() => _pending.add(item.key));
    try {
      if (item.userId != widget.userId) {
        throw StateError('This item belongs to another account');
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
      if (!mounted) return;
      setState(() => _completed.add(item.key));
      // Folder repositories already publish folders. Update the pages' local
      // snapshot too, without recreating providers and restarting cloud sync.
      if (item.folder != null) {
        await ref.read(textDocRepositoryProvider).refreshLocal(widget.userId);
      }
      if (mounted) ref.invalidate(trashItemsProvider(widget.userId));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not complete this action. $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _pending.remove(item.key));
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
            Expanded(
              child: items.when(
                skipLoadingOnReload: true,
                skipLoadingOnRefresh: true,
                loading: () => const Center(child: CircularProgressIndicator()),
                error:
                    (e, s) => Center(
                      child: TextButton(
                        onPressed:
                            () => ref.invalidate(
                              trashItemsProvider(widget.userId),
                            ),
                        child: const Text('Could not load Trash; Retry'),
                      ),
                    ),
                data:
                    (items) =>
                        items.every((item) => _completed.contains(item.key))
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
                                  const Padding(
                                    padding: EdgeInsets.all(20),
                                    child: Text(
                                      'Restore items to your library, or delete them permanently; Restoring a folder also restores access to its documents',
                                    ),
                                  ),
                                  for (final item in items.where(
                                    (item) => !_completed.contains(item.key),
                                  ))
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                        vertical: 12,
                                      ),
                                      child: Row(
                                        children: [
                                          LibraryRowPreview(item: item),
                                          const SizedBox(width: 16),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  item.name,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleSmall
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  item.folder != null
                                                      ? 'Folder and its documents'
                                                      : 'Document',
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodySmall?.copyWith(
                                                    color:
                                                        Theme.of(context)
                                                            .colorScheme
                                                            .onSurfaceVariant,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (_pending.contains(item.key))
                                            const SizedBox(
                                              width: 48,
                                              height: 48,
                                              child: Center(
                                                child: SizedBox(
                                                  width: 20,
                                                  height: 20,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                ),
                                              ),
                                            )
                                          else
                                            PopupMenuButton<String>(
                                              tooltip:
                                                  'Trash actions for ${item.name}',
                                              onSelected:
                                                  (value) => _act(
                                                    item,
                                                    permanent:
                                                        value == 'delete',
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
