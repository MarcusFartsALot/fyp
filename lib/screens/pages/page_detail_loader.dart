// lib/screens/pages/page_detail_loader.dart
//
// Resolves which page to show for the page-detail route. Normally the NotePage
// object is passed straight through via GoRouter's `extra` (no refetch
// needed); this is a fallback for deep links / hot restarts where `extra`
// isn't available. Unlike FolderDetailLoader this doesn't need Riverpod —
// a page is looked up directly by id, no folder context required.

import 'package:flutter/material.dart';
import '../../data/page_model.dart';
import '../../local/local_database.dart';
import '../notebook/notebook_editor_screen.dart';
import 'page_editor_screen.dart';

class PageDetailLoader extends StatelessWidget {
  final String pageId;
  final NotePage? initialPage;

  const PageDetailLoader({
    super.key,
    required this.pageId,
    this.initialPage,
  });

  @override
  Widget build(BuildContext context) {
    if (initialPage != null) {
      return _editorFor(initialPage!);
    }

    return FutureBuilder<NotePage?>(
      future: LocalDatabase.instance.getPageById(pageId),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final page = snapshot.data;
        if (page == null) {
          return const Scaffold(
            body: Center(child: Text('Page not found')),
          );
        }
        return _editorFor(page);
      },
    );
  }

  Widget _editorFor(NotePage page) => page.pageType == PageType.notebook
      ? NotebookEditorScreen(page: page)
      : PageEditorScreen(page: page);
}
