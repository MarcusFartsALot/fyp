// lib/screens/notebooks/notebooks_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/notebook/notebook_card.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/jm_app_bar.dart';

class NotebooksScreen extends ConsumerWidget {
  const NotebooksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notebooksAsync = ref.watch(notebooksProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: JMAppBar(
        title: 'J&M Notes',
        showLogo: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.grid_view_rounded),
            onPressed: () {},
            tooltip: 'Change view',
          ),
        ],
      ),
      body: notebooksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: AppColors.error),
              const SizedBox(height: 12),
              Text('Failed to load notebooks: $e'),
              TextButton(
                onPressed: () => ref.refresh(notebooksProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
        data: (notebooks) {
          if (notebooks.isEmpty) {
            return EmptyState(
              icon: Icons.book_outlined,
              title: 'No notebooks yet',
              subtitle: 'Create your first notebook to start organizing your notes.',
              actionLabel: 'Create Notebook',
              onAction: () => context.push('/notebooks/new'),
            );
          }

          return RefreshIndicator(
            onRefresh: () => ref.refresh(notebooksProvider.future),
            child: CustomScrollView(
              slivers: [
                // Recent Pages section
                SliverToBoxAdapter(
                  child: _RecentPagesSection(),
                ),

                // Notebooks grid header
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Text(
                          'Notebooks',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${notebooks.length} total',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),

                // Notebooks grid
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid(
                    delegate: SliverChildBuilderDelegate(
                          (context, index) => NotebookCard(
                        notebook: notebooks[index],
                        onTap: () {
                          final nb = notebooks[index];
                          context.push(
                            '/notebooks/${nb.id}'
                                '?name=${Uri.encodeComponent(nb.name)}'
                                '&color=${Uri.encodeComponent(nb.colorHex)}',
                          );
                        },
                        onDelete: () => _deleteNotebook(context, ref, notebooks[index]),
                        onEdit: () => _editNotebook(context, ref, notebooks[index]),
                      ),
                      childCount: notebooks.length,
                    ),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      mainAxisExtent: 160,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                  ),
                ),

                const SliverPadding(padding: EdgeInsets.only(bottom: 100)),
              ],
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/notebooks/new'),
        icon: const Icon(Icons.add),
        label: const Text('New Notebook'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
    );
  }

  Future<void> _deleteNotebook(
      BuildContext context,
      WidgetRef ref,
      Notebook notebook,
      ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Notebook?'),
        content: Text(
          'This will delete "${notebook.name}" and all its notes. This cannot be undone.',
        ),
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
      await ref.read(supabaseServiceProvider).deleteNotebook(notebook.id);
      ref.refresh(notebooksProvider);
    }
  }

  void _editNotebook(BuildContext context, WidgetRef ref, Notebook notebook) {
    // Navigate to edit (reuse CreateNotebookScreen with existing data)
    // Implementation deferred to CreateNotebookScreen
  }
}

// ── Recent Pages Section ───────────────────────────────────────────────────

class _RecentPagesSection extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pagesAsync = ref.watch(allPagesProvider);

    return pagesAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (pages) {
        if (pages.isEmpty) return const SizedBox.shrink();
        final recent = pages.take(5).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Text(
                'Recent Notes',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SizedBox(
              height: 100,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: recent.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final page = recent[index];
                  return _RecentPageChip(page: page);
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }
}

class _RecentPageChip extends StatelessWidget {
  final NotePage page;
  const _RecentPageChip({required this.page});

  @override
  Widget build(BuildContext context) {
    final color = _colorFromHex(page.notebookColorHex ?? '#4F8EF7');

    return GestureDetector(
      onTap: () => context.push(
        '/pages/${page.id}?title=${Uri.encodeComponent(page.title)}',
      ),
      child: Container(
        width: 150,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    page.notebookName ?? '',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Text(
              page.title,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (page.isBookmarked)
              const Icon(Icons.bookmark, size: 14, color: AppColors.warning),
          ],
        ),
      ),
    );
  }

  Color _colorFromHex(String hex) {
    final h = hex.replaceFirst('#', '');
    return Color(int.parse('FF$h', radix: 16));
  }
}