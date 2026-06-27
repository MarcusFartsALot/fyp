// lib/screens/bookmarks/bookmarks_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/jm_app_bar.dart';
import '../../widgets/page/page_list_tile.dart';

class BookmarksScreen extends ConsumerWidget {
  const BookmarksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookmarksAsync = ref.watch(bookmarkedPagesProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const JMAppBar(title: 'Bookmarks'),
      body: bookmarksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (pages) {
          if (pages.isEmpty) {
            return const EmptyState(
              icon: Icons.bookmark_border_outlined,
              title: 'No bookmarks yet',
              subtitle:
              'Bookmark notes to find them quickly here.',
            );
          }

          return RefreshIndicator(
            onRefresh: () =>
                ref.refresh(bookmarkedPagesProvider.future),
            child: ListView.separated(
              padding:
              const EdgeInsets.fromLTRB(16, 12, 16, 80),
              itemCount: pages.length,
              separatorBuilder: (_, __) =>
              const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final page = pages[i];
                return PageListTile(
                  page: page,
                  onTap: () => context.push(
                    '/pages/${page.id}?title=${Uri.encodeComponent(page.title)}',
                  ),
                  onDelete: () {},
                  onToggleBookmark: () async {
                    await ref
                        .read(supabaseServiceProvider)
                        .toggleBookmark(page.id, false);
                    ref.refresh(bookmarkedPagesProvider);
                  },
                  notebookColor: _colorFromHex(
                      page.notebookColorHex ?? '#4F8EF7'),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Color _colorFromHex(String hex) {
    final h = hex.replaceFirst('#', '');
    return Color(int.parse('FF$h', radix: 16));
  }
}