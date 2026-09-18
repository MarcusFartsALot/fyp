import 'dart:ui';
import '../data/library_item.dart';
import '../data/notebook_model.dart';
import '../data/notebook_page_model.dart';

enum SearchTextKind { typed, handwriting, image }

class SearchText {
  const SearchText(this.text, {this.bounds, this.kind = SearchTextKind.typed});
  final String text;

  /// Normalized coordinates in the displayed page, not the editor viewport.
  final Rect? bounds;
  final SearchTextKind kind;
  Map<String, dynamic> toJson() => {
    'text': text,
    'kind': kind.name,
    if (bounds != null)
      'rect': [bounds!.left, bounds!.top, bounds!.width, bounds!.height],
  };
  factory SearchText.fromJson(Map<String, dynamic> map) {
    final r = map['rect'] as List?;
    return SearchText(
      map['text'] as String,
      kind: SearchTextKind.values.firstWhere((k) => k.name == map['kind']),
      bounds:
          r == null
              ? null
              : Rect.fromLTWH(
                (r[0] as num).toDouble(),
                (r[1] as num).toDouble(),
                (r[2] as num).toDouble(),
                (r[3] as num).toDouble(),
              ),
    );
  }
}

class SearchUnit {
  SearchUnit({
    required this.item,
    required this.id,
    required this.number,
    required this.fingerprint,
    required this.text,
    this.notebook,
    this.sheet,
    this.imagePaths = const [],
  });
  final LibraryItem item;
  final String id;
  String fingerprint;
  int previewRevision = 0;
  final int number;
  final Notebook? notebook;
  final NotebookPage? sheet;
  final List<String> imagePaths;
  List<SearchText> text;
}

class SearchLibrary {
  const SearchLibrary(this.items, this.units);
  final List<LibraryItem> items;
  final List<SearchUnit> units;
}

class SearchPageMatch {
  const SearchPageMatch(this.unit, this.matches);
  final SearchUnit unit;
  final List<SearchText> matches;
}

class SearchDocumentMatch {
  SearchDocumentMatch(this.item, this.pages);
  final LibraryItem item;
  final List<SearchPageMatch> pages;
}

class SearchResults {
  const SearchResults(this.titles, this.folders, this.documents);
  final List<LibraryItem> titles, folders;
  final List<SearchDocumentMatch> documents;
  int get pageCount => documents.fold(0, (n, d) => n + d.pages.length);
  int get documentCount =>
      {...titles.map((i) => i.id), ...documents.map((d) => d.item.id)}.length;
  int get totalCount => documentCount + folders.length;
}

SearchResults searchLibrary(
  SearchLibrary library,
  String query, {
  String? type,
}) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return const SearchResults([], [], []);
  bool allowed(LibraryItem item) => type == null || item.type == type;
  final titles =
      library.items
          .where(
            (i) =>
                i.page != null &&
                allowed(i) &&
                i.name.toLowerCase().contains(needle),
          )
          .toList();
  final folders =
      library.items
          .where(
            (i) =>
                i.folder != null &&
                allowed(i) &&
                i.name.toLowerCase().contains(needle),
          )
          .toList();
  final byDocument = <String, SearchDocumentMatch>{};
  for (final unit in library.units) {
    if (!allowed(unit.item)) continue;
    final matches =
        unit.text.where((t) => t.text.toLowerCase().contains(needle)).toList();
    // OCR returns words and lines. Prefer a word's tight rectangle when it
    // already matches, while retaining line rectangles for phrase searches.
    final redundant =
        matches
            .where(
              (line) =>
                  line.kind == SearchTextKind.image &&
                  line.bounds != null &&
                  matches.any(
                    (word) =>
                        !identical(line, word) &&
                        word.kind == SearchTextKind.image &&
                        word.bounds != null &&
                        word.text.length < line.text.length &&
                        line.bounds!
                            .inflate(.002)
                            .contains(word.bounds!.center),
                  ),
            )
            .toSet();
    matches.removeWhere(redundant.contains);
    if (matches.isEmpty) continue;
    byDocument
        .putIfAbsent(unit.item.id, () => SearchDocumentMatch(unit.item, []))
        .pages
        .add(SearchPageMatch(unit, matches));
  }
  return SearchResults(titles, folders, byDocument.values.toList());
}

String searchSnippet(String text, String query) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final index = clean.toLowerCase().indexOf(query.trim().toLowerCase());
  final start = index > 45 ? index - 45 : 0;
  final end = (start + 170).clamp(0, clean.length);
  return '${start > 0 ? '…' : ''}${clean.substring(start, end)}${end < clean.length ? '…' : ''}';
}

Rect rotateSearchRect(Rect rect, int turns) {
  var r = rect;
  for (var i = 0; i < turns % 4; i++) {
    r = Rect.fromLTWH(1 - r.bottom, r.left, r.height, r.width);
  }
  return r;
}
