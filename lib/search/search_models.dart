import 'dart:ui';
import '../data/library_item.dart';
import '../data/notebook_element.dart';
import '../data/notebook_model.dart';
import '../data/notebook_page_model.dart';

enum SearchTextKind { typed, handwriting, image }

class SearchText {
  const SearchText(
    this.text, {
    this.bounds,
    this.kind = SearchTextKind.typed,
    this.imageIndex,
    this.element,
    this.tableIndex,
  });
  final String text;

  /// Normalized coordinates in the displayed page, not the editor viewport.
  final Rect? bounds;
  final SearchTextKind kind;
  final int? imageIndex;
  final TextElement? element;
  final int? tableIndex;
  Map<String, dynamic> toJson() => {
    'text': text,
    'kind': kind.name,
    if (imageIndex != null) 'imageIndex': imageIndex,
    if (bounds != null)
      'rect': [bounds!.left, bounds!.top, bounds!.width, bounds!.height],
  };
  factory SearchText.fromJson(Map<String, dynamic> map) {
    final r = map['rect'] as List?;
    return SearchText(
      map['text'] as String,
      kind: SearchTextKind.values.firstWhere((k) => k.name == map['kind']),
      imageIndex: map['imageIndex'] as int?,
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
  bool get needsRecognition => sheet != null || imagePaths.isNotEmpty;
  List<SearchText> text;
}

class SearchLibrary {
  const SearchLibrary(this.items, this.units);
  final List<LibraryItem> items;
  final List<SearchUnit> units;
}

class SearchPageMatch {
  SearchPageMatch(this.unit, List<SearchText> matches, RegExp pattern)
    : occurrences = [
        for (final text in matches)
          for (final (index, hit) in pattern.allMatches(text.text).indexed)
            SearchOccurrence(text, hit.start, hit.end, index),
      ];
  final SearchUnit unit;
  final List<SearchOccurrence> occurrences;
}

class SearchOccurrence {
  const SearchOccurrence(this.source, this.start, this.end, this.index);
  final SearchText source;
  final int start, end, index;

  String get text => source.text.substring(start, end);
  String get before => _context(0, start, leading: true);
  String get after => _context(end, source.text.length);

  String _context(int from, int to, {bool leading = false}) {
    const radius = 45;
    final truncated = to - from > radius;
    final fragment = source.text
        .substring(
          truncated && leading ? to - radius : from,
          truncated && !leading ? from + radius : to,
        )
        .replaceAll(RegExp(r'[\s\uFFFC]+'), ' ');
    return '${truncated && leading ? '…' : ''}$fragment${truncated && !leading ? '…' : ''}';
  }
}

RegExp searchPattern(String query) =>
    RegExp(RegExp.escape(query.trim()), caseSensitive: false, unicode: true);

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

  SearchResults forType(String type) => SearchResults(
    titles.where((item) => item.type == type).toList(),
    folders.where((item) => item.type == type).toList(),
    documents.where((match) => match.item.type == type).toList(),
  );
}

SearchResults searchLibrary(SearchLibrary library, String query) {
  if (query.trim().isEmpty) return const SearchResults([], [], []);
  final pattern = searchPattern(query);
  final titles =
      library.items
          .where((item) => item.page != null && pattern.hasMatch(item.name))
          .toList();
  final folders =
      library.items
          .where((item) => item.folder != null && pattern.hasMatch(item.name))
          .toList();
  final byDocument = <String, SearchDocumentMatch>{};
  for (final unit in library.units) {
    final matches = unit.text.where((t) => pattern.hasMatch(t.text)).toList();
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
                        word.imageIndex == line.imageIndex &&
                        word.bounds != null &&
                        word.text.length < line.text.length &&
                        line.bounds!
                            .inflate(.002)
                            .contains(word.bounds!.center),
                  ),
            )
            .toSet();
    matches.removeWhere(redundant.contains);
    final typedRegions = [
      for (final match in matches)
        if (match.element != null && match.bounds != null) match.bounds!,
    ];
    matches.removeWhere(
      (match) =>
          match.kind == SearchTextKind.image &&
          match.bounds != null &&
          typedRegions.any((region) => region.contains(match.bounds!.center)),
    );
    if (matches.isEmpty) continue;
    byDocument
        .putIfAbsent(unit.item.id, () => SearchDocumentMatch(unit.item, []))
        .pages
        .add(SearchPageMatch(unit, matches, pattern));
  }
  final documents = [
    for (final item in library.items)
      if (item.page != null)
        if (byDocument[item.id] case final match?) match,
  ];
  return SearchResults(titles, folders, documents);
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
