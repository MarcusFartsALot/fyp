import 'package:flutter/material.dart';

import '../../../data/page_model.dart';
import '../../../local/local_database.dart';
import 'notebooks_editor_screen.dart';

class NotebooksEditorLoader extends StatelessWidget {
  const NotebooksEditorLoader({
    super.key,
    required this.pageId,
    this.initialPage,
  });

  final String pageId;
  final NotePage? initialPage;

  @override
  Widget build(BuildContext context) {
    final page = initialPage;
    if (page != null) return _editorFor(page);
    return FutureBuilder<NotePage?>(
      future: LocalDatabase.instance.getPageById(pageId),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final loadedPage = snapshot.data;
        if (loadedPage == null) return _error('Notebook not found');
        return _editorFor(loadedPage);
      },
    );
  }

  Widget _editorFor(NotePage page) => page.pageType == PageType.notebook
      ? NotebooksEditorScreen(page: page)
      : _error('This page is not a notebook');

  Widget _error(String message) =>
      Scaffold(body: Center(child: Text(message)));
}
