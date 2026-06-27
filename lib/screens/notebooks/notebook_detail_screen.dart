// lib/screens/notebooks/notebook_detail_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/page/page_list_tile.dart';

class NotebookDetailScreen extends ConsumerWidget {
  final String notebookId;
  final String notebookName;
  final String notebookColorHex;

  const NotebookDetailScreen({
    super.key,
    required this.notebookId,
    required this.notebookName,
    required this.notebookColorHex,
  });

  Color get _color {
    final h = notebookColorHex.replaceFirst('#', '');
    return Color(int.parse('FF$h', radix: 16));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pagesAsync = ref.watch(notebookPagesProvider(notebookId));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => context.pop(),
        ),
        title: Row(
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(color: _color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                notebookName,
                style: Theme.of(context).textTheme.titleLarge,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.more_vert),
            onPressed: () => _showNotebookMenu(context),
          ),
        ],
      ),
      body: pagesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (pages) {
          if (pages.isEmpty) {
            return EmptyState(
              icon: Icons.note_add_outlined,
              title: 'No notes yet',
              subtitle: 'Tap the button below to start capturing your first note.',
              actionLabel: 'New Note',
              onAction: () => _createNewPage(context, ref),
            );
          }

          return RefreshIndicator(
            onRefresh: () => ref.refresh(notebookPagesProvider(notebookId).future),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
              itemCount: pages.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final page = pages[index];
                return PageListTile(
                  page: page,
                  onTap: () => context.push(
                    '/pages/${page.id}?title=${Uri.encodeComponent(page.title)}',
                  ),
                  onDelete: () => _deletePage(context, ref, page),
                  onToggleBookmark: () => _toggleBookmark(ref, page),
                  notebookColor: _color,
                );
              },
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _createNewPage(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New Note'),
        backgroundColor: _color,
        foregroundColor: Colors.white,
      ),
    );
  }

  Future<void> _createNewPage(BuildContext context, WidgetRef ref) async {
    final service = ref.read(supabaseServiceProvider);
    final date = DateFormat('MMM d, yyyy – h:mm a').format(DateTime.now());

    final page = await service.createPage(
      notebookId: notebookId,
      title: 'Note – $date',
    );

    if (context.mounted) {
      await context.push('/pages/${page.id}/capture?notebookId=$notebookId');
      ref.refresh(notebookPagesProvider(notebookId));
    }
  }

  Future<void> _deletePage(
      BuildContext context,
      WidgetRef ref,
      NotePage page,
      ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Note?'),
        content: Text('Delete "${page.title}"? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(supabaseServiceProvider).deletePage(page.id);
      ref.refresh(notebookPagesProvider(notebookId));
    }
  }

  Future<void> _toggleBookmark(WidgetRef ref, NotePage page) async {
    await ref.read(supabaseServiceProvider).toggleBookmark(page.id, !page.isBookmarked);
    ref.refresh(notebookPagesProvider(notebookId));
  }

  void _showNotebookMenu(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Wrap(
        children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Rename notebook'),
            onTap: () => Navigator.pop(context),
          ),
          ListTile(
            leading: const Icon(Icons.color_lens_outlined),
            title: const Text('Change color'),
            onTap: () => Navigator.pop(context),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: AppColors.error),
            title: const Text('Delete notebook', style: TextStyle(color: AppColors.error)),
            onTap: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}