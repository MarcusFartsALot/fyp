import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:crypto/crypto.dart';
import '../data/folder_model.dart';
import '../data/library_item.dart';
import '../data/notebook_element.dart';
import '../data/notebook_model.dart';
import '../data/notebook_page_model.dart';
import '../data/notebook_page_settings.dart';
import '../data/page_model.dart';
import '../data/quicknote_model.dart';
import '../data/text_document_model.dart';
import '../data/table_embed_model.dart';
import '../local/local_database.dart';
import '../widgets/notebook/notebook_text_editor.dart';
import 'search_models.dart';

abstract interface class SearchSource {
  Future<SearchLibrary> load(String userId);
  Future<Map<String, List<SearchText>>> cachedForUnits(
    String userId,
    List<SearchUnit> units,
  );

  Future<Uint8List?> thumbnail(String userId, SearchUnit unit);
  Future<void> save(
    String userId,
    SearchUnit unit,
    List<SearchText> text,
    Uint8List? preview, {
    bool complete = true,
  });
}

class LocalSearchSource implements SearchSource {
  LocalSearchSource(this.database);
  final LocalDatabase database;
  @override
  Future<SearchLibrary> load(String userId) async {
    final snapshot = await database.backupSnapshot(
      userId,
      includeAnnotations: false,
    );
    final library = await buildSearchLibrary(userId, snapshot);
    await database.pruneSearchCache(
      userId,
      library.units.map((u) => u.id).toSet(),
    );
    return library;
  }

  @override
  Future<Map<String, List<SearchText>>> cachedForUnits(
    String userId,
    List<SearchUnit> units,
  ) async {
    if (units.isEmpty) return {};
    final fingerprints = {for (final unit in units) unit.id: unit.fingerprint};
    final result = <String, List<SearchText>>{};
    for (final row in await database.readSearchTexts(userId)) {
      final id = row['unit_id'] as String;
      if (fingerprints[id] != row['fingerprint']) continue;
      final text = _decodeCached(row);
      if (text != null) result[id] = text;
    }
    return result;
  }

  List<SearchText>? _decodeCached(Map<String, Object?> row) {
    try {
      return (jsonDecode(row['content'] as String) as List)
          .map((e) => SearchText.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List?> thumbnail(String userId, SearchUnit unit) =>
      database.readSearchThumbnail(userId, unit.id, unit.fingerprint);
  @override
  Future<void> save(
    String userId,
    SearchUnit unit,
    List<SearchText> text,
    Uint8List? preview, {
    bool complete = true,
  }) => database.writeSearchCache(
    userId,
    unit.id,
    unit.fingerprint,
    jsonEncode(text.map((t) => t.toJson()).toList()),
    preview,
    complete: complete,
  );
}

/// Pure account filtering and content extraction, shared by local and future
/// remote sources. No note text is sent to a server by this source.
Future<SearchLibrary> buildSearchLibrary(
  String userId,
  Map<String, List<Map<String, Object?>>> snapshot, {
  bool includeOutlines = true,
}) async {
  final items = <LibraryItem>[];
  final units = <SearchUnit>[];
  final assetStamps = <String, Future<List<Object>>>{};

  Future<String> fingerprint(Object data, List<String> paths) async {
    final metadata = await Future.wait([
      for (final path in paths)
        assetStamps.putIfAbsent(path, () => _assetStamp(path)),
    ]);
    return sha256
        .convert(utf8.encode(jsonEncode(['search-v1-en', data, metadata])))
        .toString();
  }

  for (final row in snapshot['folders'] ?? []) {
    final folder = Folder.fromLocalMap(row);
    if (folder.userId == userId && folder.deletedAt == null) {
      items.add(LibraryItem.folder(folder));
    }
  }
  final notebooks = {
    for (final r in snapshot['notebooks'] ?? [])
      r['page_id']: Notebook.fromLocalMap(r),
  };
  final sheets = <String, List<NotebookPage>>{};
  for (final row in snapshot['notebook_pages'] ?? []) {
    final page = NotebookPage.fromLocalMap(row);
    if (page.deletedAt == null &&
        !NotebookPageSettings.of(page.elements).trashed) {
      sheets.putIfAbsent(page.notebookId, () => []).add(page);
    }
  }
  final docs = {
    for (final r in snapshot['text_documents'] ?? [])
      r['page_id']: TextDocument.fromLocalMap(r),
  };
  final quicknotes = {
    for (final r in snapshot['quicknotes'] ?? [])
      r['page_id']: QuickNote.fromLocalMap(r),
  };
  for (final row in snapshot['pages'] ?? []) {
    final page = NotePage.fromLocalMap(row);
    if (page.userId != userId || page.deletedAt != null) continue;
    final item = LibraryItem.page(page);
    items.add(item);
    final notebook = notebooks[page.id];
    if (notebook != null) {
      final pages = sheets[page.id] ?? [];
      pages.sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
      for (var index = 0; index < pages.length; index++) {
        final sheet = pages[index];
        final settings = NotebookPageSettings.of(sheet.elements);
        final text = <SearchText>[
          if (includeOutlines && settings.outline.trim().isNotEmpty)
            SearchText(settings.outline),
          for (final element in sheet.elements.whereType<TextElement>())
            SearchText(
              notebookDisplayText(element),
              element: element,
              bounds:
                  element.rotation == 0
                      ? rotateSearchRect(
                        Rect.fromLTWH(
                          element.x,
                          element.y,
                          element.width,
                          element.height,
                        ),
                        settings.quarterTurns,
                      )
                      : null,
            ),
        ];
        final paths =
            sheet.elements
                .whereType<ImageElement>()
                .map((i) => i.localPath ?? '')
                .toList();
        if (sheet.backgroundType == NotebookBackgroundType.pdf) {
          paths.add(notebook.localPdfPath ?? '');
        }
        units.add(
          SearchUnit(
            item: item,
            id: sheet.id,
            number: index + 1,
            fingerprint: await fingerprint([
              sheet.toLocalMap(),
              notebook.toLocalMap(),
            ], paths),
            text: text,
            notebook: notebook,
            sheet: sheet,
          ),
        );
      }
    } else {
      final doc = docs[page.id];
      final images = <String>[];
      final text = StringBuffer();
      final tables = <SearchText>[];
      var hasBodyText = false;
      if (doc != null) {
        for (final op in doc.contentDelta.whereType<Map>()) {
          final insert = op['insert'];
          if (insert is String) {
            text.write(insert);
            hasBodyText |= insert.trim().isNotEmpty;
          }
          if (insert is Map) {
            if (insert['image'] is String) {
              images.add(insert['image'] as String);
            }
            final table =
                JMTableEmbedData.tryFromDeltaInsert(insert) ??
                JMTableEmbedData.tryFromData(insert[jmNotesTableEmbedType]);
            text.write('\uFFFC');
            if (table != null) {
              tables.add(
                SearchText(
                  table.rows.map((r) => r.join(' ')).join('\n'),
                  tableIndex: tables.length,
                ),
              );
            }
          }
        }
        if (!hasBodyText && images.isEmpty && tables.isEmpty) {
          text.clear();
          text.write(doc.plainText);
        }
      } else {
        text.write(quicknotes[page.id]?.contentText ?? '');
      }
      units.add(
        SearchUnit(
          item: item,
          id: page.id,
          number: 1,
          fingerprint:
              images.isEmpty
                  ? ''
                  : await fingerprint('textdoc-images-v2', images),
          text: [SearchText(text.toString()), ...tables],
          imagePaths: images,
        ),
      );
    }
  }
  items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  return SearchLibrary(items, units);
}

Future<List<Object>> _assetStamp(String path) async {
  try {
    final stat =
        await File(
          path.startsWith('file:') ? Uri.parse(path).toFilePath() : path,
        ).stat();
    return [path, stat.size, stat.modified.millisecondsSinceEpoch];
  } catch (_) {
    return [path, 'unavailable'];
  }
}
