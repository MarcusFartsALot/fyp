// lib/screens/notebooks/notebooks_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/notebook/notebook_card.dart';
import '../../widgets/notebook/create_new_sheet.dart';

class NotebooksScreen extends ConsumerWidget {
  const NotebooksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notebooksAsync = ref.watch(notebooksProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: notebooksAsync.when(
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
              return _NotebooksLandingEmpty(
                notebookCount: notebooks.length,
                maxFreeNotebooks: 3,
              );
            }

            return RefreshIndicator(
              onRefresh: () => ref.refresh(notebooksProvider.future),
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: _TopBar()),
                  SliverToBoxAdapter(child: _FilterRow(count: notebooks.length)),

                  // Recent Pages section
                  const SliverToBoxAdapter(child: _RecentPagesSection()),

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
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => CreateNewSheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('New'),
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

// ── Top bar (search / bell / avatar) ────────────────────────────────────────

class _TopBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // NOTE: swap the CircleAvatar child below for fetched profile initials
    // once you point this at your real profile provider, e.g.:
    //   final profileAsync = ref.watch(profileProvider);
    // We didn't have providers.dart in this session to confirm the
    // provider name, so this uses a plain icon for now to avoid a
    // build-breaking guess.
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Row(
        children: [
          const Spacer(),
          _CircleIconButton(
            icon: Icons.search,
            onTap: () => context.push('/search'),
          ),
          const SizedBox(width: 10),
          _CircleIconButton(
            icon: Icons.notifications_none_rounded,
            onTap: () {},
          ),
          const SizedBox(width: 10),
          const CircleAvatar(
            radius: 18,
            backgroundColor: AppColors.primary,
            child: Icon(Icons.person, color: Colors.white, size: 18),
          ),
        ],
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _CircleIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceVariant,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Icon(icon, size: 20),
        ),
      ),
    );
  }
}

// ── Filter row ("All" pill + page title) ────────────────────────────────────

class _FilterRow extends StatelessWidget {
  final int count;
  const _FilterRow({required this.count});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Row(
        children: [
          Text(
            'Documents',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

// ── Empty landing state (image 1) ───────────────────────────────────────────

class _NotebooksLandingEmpty extends ConsumerWidget {
  final int notebookCount;
  final int maxFreeNotebooks;

  const _NotebooksLandingEmpty({
    required this.notebookCount,
    required this.maxFreeNotebooks,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _TopBar()),
        SliverToBoxAdapter(child: _FilterRow(count: notebookCount)),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _EmptyIllustration(),
                const SizedBox(height: 28),
                Text(
                  'Ready to fill your library with life?',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Add a notebook, import a document,\nor start a quick note to get going.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.textTheme.bodySmall?.color,
                  ),
                ),
                const SizedBox(height: 28),
                _UpgradeBanner(
                  notebookCount: notebookCount,
                  maxFreeNotebooks: maxFreeNotebooks,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Simple line-art style illustration built from shapes/icons, since we
/// can't bundle the reference app's custom artwork. Swap for a real asset
/// (e.g. an SVG in assets/) whenever one is available.
class _EmptyIllustration extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = AppColors.primary;

    return SizedBox(
      height: 180,
      width: 240,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 10,
            bottom: 20,
            child: Transform.rotate(
              angle: -0.18,
              child: Icon(Icons.photo_outlined,
                  size: 56, color: color.withOpacity(0.35)),
            ),
          ),
          Positioned(
            right: 10,
            bottom: 24,
            child: Transform.rotate(
              angle: 0.12,
              child: Icon(Icons.folder_outlined,
                  size: 56, color: color.withOpacity(0.35)),
            ),
          ),
          Container(
            width: 110,
            height: 130,
            decoration: BoxDecoration(
              color: color.withOpacity(0.10),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withOpacity(0.4), width: 2),
            ),
            child: Center(
              child: Icon(Icons.menu_book_rounded, size: 44, color: color),
            ),
          ),
          Positioned(
            top: 0,
            child: Icon(Icons.cloud_outlined,
                size: 40, color: color.withOpacity(0.25)),
          ),
        ],
      ),
    );
  }
}

class _UpgradeBanner extends StatelessWidget {
  final int notebookCount;
  final int maxFreeNotebooks;

  const _UpgradeBanner({
    required this.notebookCount,
    required this.maxFreeNotebooks,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.menu_book_outlined, size: 20, color: theme.iconTheme.color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$notebookCount of $maxFreeNotebooks notebooks created',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Upgrade to create unlimited notebooks.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {},
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text('Upgrade', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () {},
            child: const Text('Not now'),
          ),
        ],
      ),
    );
  }
}

// ── Recent Pages section ────────────────────────────────────────────────────

class _RecentPagesSection extends ConsumerWidget {
  const _RecentPagesSection();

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