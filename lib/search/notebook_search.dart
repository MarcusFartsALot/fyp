import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/notebook_model.dart';
import '../data/notebook_page_model.dart';
import '../data/page_model.dart';
import 'search_controller.dart';
import 'search_models.dart';
import 'search_source.dart';

/// A snapshot of the open editor after pending edits have been saved.
/// It shares OCR fingerprints/cache with library search without loading or
/// pruning the rest of the account's library.
class NotebookSearchRequest {
  NotebookSearchRequest({
    required this.page,
    required this.notebook,
    required List<NotebookPage> pages,
  }) : pages = List.unmodifiable(pages);

  final NotePage page;
  final Notebook notebook;
  final List<NotebookPage> pages;

  Future<SearchLibrary> load() => buildSearchLibrary(page.userId, {
    'pages': [page.toLocalMap()],
    'notebooks': [notebook.toLocalMap()],
    'notebook_pages': [
      for (final sheet in pages)
        if (sheet.notebookId == page.id) sheet.toLocalMap(),
    ],
  }, includeOutlines: false);
}

final notebookSearchProvider = ChangeNotifierProvider.autoDispose
    .family<LibrarySearchController, NotebookSearchRequest>(
      (ref, request) => LibrarySearchController(
        request.page.userId,
        ref.read(searchSourceProvider),
        ref.watch(searchRecognizerProvider),
        loadLibrary: request.load,
      )..refresh(),
    );

/// Retain the surrounding OCR line in the snippet even when the preview uses
/// the smaller word rectangle for its highlight.
String notebookSearchExcerpt(SearchPageMatch match, String query) {
  final needle = query.trim().toLowerCase();
  final candidates =
      match.unit.text
          .where((text) => text.text.toLowerCase().contains(needle))
          .toList()
        ..sort((a, b) => b.text.length.compareTo(a.text.length));
  return candidates.isEmpty ? '' : searchSnippet(candidates.first.text, query);
}
