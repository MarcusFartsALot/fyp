import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/page_model.dart';
import '../../../local/local_database.dart';
import '../../../providers/providers.dart';
import 'quicknote_editor_screen.dart';

class QuickNoteEditorLoader extends ConsumerStatefulWidget {
  const QuickNoteEditorLoader({
    super.key,
    required this.pageId,
    this.initialPage,
  });

  final String pageId;
  final NotePage? initialPage;

  @override
  ConsumerState<QuickNoteEditorLoader> createState() =>
      _QuickNoteEditorLoaderState();
}

class _QuickNoteEditorLoaderState extends ConsumerState<QuickNoteEditorLoader> {
  Future<NotePage?>? _pageFuture;

  @override
  void initState() {
    super.initState();
    if (widget.initialPage == null) _reload();
  }

  void _reload() {
    _pageFuture = LocalDatabase.instance.getPageById(widget.pageId);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return _error('Sign in to open this quick note.');

    final page = widget.initialPage;
    if (page != null) return _editorFor(page, user.id);
    return FutureBuilder<NotePage?>(
      future: _pageFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return _error(
            'Could not load the quick note: ${snapshot.error}',
            onRetry: () => setState(_reload),
          );
        }
        final loadedPage = snapshot.data;
        if (loadedPage == null) return _error('Quick note not found');
        return _editorFor(loadedPage, user.id);
      },
    );
  }

  Widget _editorFor(NotePage page, String currentUserId) {
    if (page.deletedAt != null || page.userId != currentUserId) {
      return _error('This quick note is unavailable.');
    }
    return page.pageType == PageType.quicknote
        ? QuickNoteEditorScreen(page: page)
        : _error('This page is not a quick note');
  }

  Widget _error(String message, {VoidCallback? onRetry}) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, textAlign: TextAlign.center),
                if (onRetry != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
}
