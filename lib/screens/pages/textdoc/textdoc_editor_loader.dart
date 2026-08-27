import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/page_model.dart';
import '../../../local/local_database.dart';
import '../../../providers/providers.dart';
import 'textdoc_editor_screen.dart';

class TextDocEditorLoader extends ConsumerStatefulWidget {
  const TextDocEditorLoader({
    super.key,
    required this.pageId,
    this.initialPage,
  });

  final String pageId;
  final NotePage? initialPage;

  @override
  ConsumerState<TextDocEditorLoader> createState() =>
      _TextDocEditorLoaderState();
}

class _TextDocEditorLoaderState extends ConsumerState<TextDocEditorLoader> {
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
    if (user == null) return _error('Sign in to open this text document.');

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
            'Could not load the text document: ${snapshot.error}',
            onRetry: () => setState(_reload),
          );
        }
        final loadedPage = snapshot.data;
        if (loadedPage == null) return _error('Text document not found');
        return _editorFor(loadedPage, user.id);
      },
    );
  }

  Widget _editorFor(NotePage page, String currentUserId) {
    if (page.deletedAt != null || page.userId != currentUserId) {
      return _error('This text document is unavailable.');
    }
    return page.pageType == PageType.textdoc
        ? TextDocEditorScreen(page: page)
        : _error('This page is not a text document');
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
