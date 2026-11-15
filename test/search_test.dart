import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/library_item.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/data/notebook_page_settings.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/search/search_controller.dart';
import 'package:jm_notes/search/search_models.dart';
import 'package:jm_notes/search/search_recognizer.dart';
import 'package:jm_notes/search/search_source.dart';
import 'package:jm_notes/search/search_issue.dart';
import 'package:jm_notes/widgets/search/search_match_widgets.dart';

final searchDate = DateTime.utc(2026, 9, 17);
NotePage searchPage(
  String id, {
  String owner = 'owner',
  String? title,
  String type = PageType.notebook,
  DateTime? deletedAt,
}) => NotePage(
  id: id,
  userId: owner,
  pageType: type,
  pageTitle: title ?? 'Chapter $id',
  folderId: 'folder',
  createdAt: searchDate,
  updatedAt: searchDate,
  deletedAt: deletedAt,
);

SearchLibrary sampleSearchLibrary() {
  final page = searchPage('book');
  final notebook = Notebook.empty(page.id, searchDate);
  final item = LibraryItem.page(page);
  return SearchLibrary(
    [
      item,
      LibraryItem.folder(
        Folder(
          id: 'folder',
          userId: 'owner',
          folderName: 'Chapter references',
          createdAt: searchDate,
          updatedAt: searchDate,
        ),
      ),
      LibraryItem.page(searchPage('typed', type: PageType.textdoc)),
    ],
    [
      for (var i = 0; i < 2; i++)
        SearchUnit(
          item: item,
          id: 'sheet-$i',
          number: i + 1,
          fingerprint: 'content-$i',
          notebook: notebook,
          sheet: NotebookPage.paper(
            id: 'sheet-$i',
            notebookId: page.id,
            pageNumber: i + 1,
            paperTemplate: PaperTemplate.blank,
            now: searchDate,
          ),
          text: [
            SearchText(
              'Chapter ${i + 1}: Image processing',
              bounds: const Rect.fromLTWH(.1, .15, .7, .08),
            ),
          ],
        ),
    ],
  );
}

class MemorySearchSource implements SearchSource {
  MemorySearchSource({this.build = sampleSearchLibrary});
  SearchLibrary Function() build;
  final entries =
      <String, ({String fingerprint, List<SearchText> text, bool complete})>{};
  final writes = <String>[];
  Uint8List? preview;
  int previewReads = 0;
  @override
  Future<SearchLibrary> load(String userId) async => build();
  @override
  Future<Map<String, List<SearchText>>> cachedForUnits(
    String userId,
    List<SearchUnit> units,
  ) async => {
    for (final unit in units)
      if (entries['$userId/${unit.id}'] case final entry?
          when entry.complete && entry.fingerprint == unit.fingerprint)
        unit.id: entry.text,
  };

  @override
  Future<Uint8List?> thumbnail(String userId, SearchUnit unit) async {
    previewReads++;
    return preview;
  }

  @override
  Future<void> save(
    String userId,
    SearchUnit unit,
    List<SearchText> text,
    Uint8List? preview, {
    bool complete = true,
  }) async {
    writes.add('$userId/${unit.id}');
    entries['$userId/${unit.id}'] = (
      fingerprint: unit.fingerprint,
      text: text,
      complete: complete,
    );
    if (preview != null) this.preview = preview;
  }
}

class FakeSearchRecognizer implements SearchRecognizer {
  FakeSearchRecognizer({
    this.result = const RecognitionResult([SearchText('Handwritten chapter')]),
    this.pending,
    this.version = 'fake-v1',
  });
  RecognitionResult result;
  Future<RecognitionResult>? pending;
  int calls = 0;
  @override
  String version;
  @override
  Future<RecognitionResult> recognize(SearchUnit unit) async {
    calls++;
    return pending == null ? result : await pending!;
  }
}

void main() {
  testWidgets('notebook highlights cover each matched word inside a text box', (
    tester,
  ) async {
    final library = sampleSearchLibrary();
    final unit = library.units.first;
    const element = TextElement(
      id: 'words',
      x: .1,
      y: .2,
      width: .8,
      height: .5,
      zIndex: 0,
      fontSize: 8,
      text: 'Find fun here and more fun later.',
    );
    unit.text = [SearchText(element.text, element: element)];
    final hits =
        searchLibrary(library, 'fun').documents.single.pages.single.occurrences;
    expect(hits, hasLength(2));
    final first = searchOccurrenceBounds(unit, hits.first).single;
    final second = searchOccurrenceBounds(unit, hits.last).single;
    expect(first.width, lessThan(element.width / 2));
    expect(second.left, greaterThan(first.right));
  });

  test('plugin failures are not described as connection errors', () {
    expect(
      classifySearchError(MissingPluginException(), SearchIssue.modelDownload),
      SearchIssue.appUpdate,
    );
    expect(
      classifySearchError(
        TimeoutException('timed out'),
        SearchIssue.modelDownload,
      ),
      SearchIssue.modelDownload,
    );
    expect(
      classifySearchError(
        const FileSystemException(
          'missing',
          'private-path',
          OSError('missing', 2),
        ),
        SearchIssue.imageText,
      ),
      SearchIssue.missingAsset,
    );
    expect(
      classifySearchError(
        StateError('unsupported annotation'),
        SearchIssue.preview,
      ),
      SearchIssue.unsupportedContent,
    );
    expect(SearchIssue.appUpdate.canRetry, isFalse);
  });

  test(
    'page-specific issues survive indexing and disappear after a successful retry',
    () async {
      final source = MemorySearchSource();
      final recognizer = FakeSearchRecognizer(
        result: const RecognitionResult([], issues: [SearchIssue.appUpdate]),
      );
      final controller = LibrarySearchController('owner', source, recognizer);
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.incomplete, 2);
      expect(controller.problems.first.unit.number, 1);
      expect(controller.problems.first.issues, [SearchIssue.appUpdate]);
      expect(source.entries.values.every((e) => !e.complete), isTrue);
      recognizer.result = const RecognitionResult([]);
      await controller.refresh();
      expect(controller.problems, isEmpty);
    },
  );

  test(
    'groups matching pages, deduplicates titles, counts folders and filters types',
    () {
      final library = sampleSearchLibrary();
      final results = searchLibrary(library, 'CHAPTER');
      expect(results.titles, hasLength(2));
      expect(results.documents, hasLength(1));
      expect(results.pageCount, 2);
      expect(results.documentCount, 2);
      expect(results.totalCount, 3);
      expect(results.forType('folder').totalCount, 1);
      expect(results.forType(PageType.textdoc).documentCount, 1);
      expect(searchLibrary(library, ' ').totalCount, 0);
      expect(searchLibrary(library, '[.*]').totalCount, 0);
      expect(searchLibrary(library, 'Image processing').pageCount, 2);
    },
  );

  test(
    'word highlights stay tight and phrase highlights use OCR line boxes',
    () {
      final library = sampleSearchLibrary();
      library.units.first.text = const [
        SearchText(
          'Chapter',
          kind: SearchTextKind.image,
          bounds: Rect.fromLTWH(.1, .1, .2, .1),
        ),
        SearchText(
          'Chapter four',
          kind: SearchTextKind.image,
          bounds: Rect.fromLTWH(.1, .1, .6, .1),
        ),
      ];
      final word =
          searchLibrary(library, 'chapter').documents.first.pages.first;
      expect(word.occurrences, hasLength(1));
      expect(word.occurrences.single.source.text, 'Chapter');
      expect(
        searchLibrary(
          library,
          'Chapter four',
        ).documents.first.pages.first.occurrences.single.source.text,
        'Chapter four',
      );
    },
  );

  test(
    'source scopes ownership, searches nested content/tables and omits deleted or trashed sheets',
    () async {
      final notebook = searchPage('n');
      final quicknote = searchPage('q', type: PageType.quicknote);
      final textdoc = searchPage('t', type: PageType.textdoc);
      NotebookPage sheet(
        String id,
        String book,
        int number, {
        bool trash = false,
      }) => NotebookPage.paper(
        id: id,
        notebookId: book,
        pageNumber: number,
        paperTemplate: PaperTemplate.blank,
        now: searchDate,
      ).copyWith(
        elements: NotebookPageSettings(
          trashed: trash,
          quarterTurns: 1,
        ).apply(const [
          TextElement(
            id: 'text',
            x: .1,
            y: .2,
            width: .3,
            height: .1,
            zIndex: 1,
            text: 'Nested chapter',
          ),
        ], id),
      );
      final library = await buildSearchLibrary('owner', {
        'pages':
            [
              notebook,
              quicknote,
              textdoc,
              searchPage('other', owner: 'other'),
              searchPage('deleted', deletedAt: searchDate),
            ].map((p) => p.toLocalMap()).toList(),
        'notebooks': [
          Notebook.empty('n', searchDate).toLocalMap(),
          Notebook.empty('q', searchDate).toLocalMap(),
        ],
        'notebook_pages':
            [
              sheet('n1', 'n', 1, trash: true),
              sheet('n2', 'n', 2),
              sheet('q1', 'q', 1),
            ].map((s) => s.toLocalMap()).toList(),
        'text_documents': [
          TextDocument(
            pageId: 't',
            createdAt: searchDate,
            updatedAt: searchDate,
            contentDelta: [
              {'insert': 'Typed words\n'},
              {
                'insert': {
                  'jm_notes_table': {
                    'id': 'table',
                    'rows': [
                      ['Table chapter', 'Cell data'],
                    ],
                  },
                },
              },
            ],
          ).toLocalMap(),
        ],
      });
      expect(library.items.map((i) => i.id), unorderedEquals(['n', 'q', 't']));
      expect(
        library.units.map((u) => u.id),
        unorderedEquals(['n2', 'q1', 't']),
      );
      expect(library.units.first.number, 1);
      expect(library.units.first.text.single.bounds!.left, closeTo(.7, .0001));
      expect(searchLibrary(library, 'chapter').pageCount, 3);
      expect(searchLibrary(library, 'Cell data').documents.single.item.id, 't');
    },
  );

  test(
    'typed results precede OCR; completed cache is reused and recognizer upgrades rebuild it',
    () async {
      final source = MemorySearchSource();
      final pending = Completer<RecognitionResult>();
      final recognizer = FakeSearchRecognizer(pending: pending.future);
      final controller = LibrarySearchController('owner', source, recognizer);
      addTearDown(controller.dispose);
      final work = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(controller.indexing, isTrue);
      expect(
        searchLibrary(controller.library, 'Image processing').pageCount,
        2,
      );
      pending.complete(const RecognitionResult([SearchText('optics')]));
      await work;
      expect(searchLibrary(controller.library, 'optics').pageCount, 2);
      expect(recognizer.calls, 2);
      await controller.refresh();
      expect(recognizer.calls, 2);
      recognizer.version = 'fake-v2';
      await controller.refresh();
      expect(recognizer.calls, 4);
      source.build = () {
        final library = sampleSearchLibrary();
        library.units.first.fingerprint = 'edited';
        return library;
      };
      await controller.refresh();
      expect(recognizer.calls, 5);
    },
  );

  test('typed-only documents never enter the recognition queue', () async {
    final sample = sampleSearchLibrary();
    final item = sample.items.first;
    final source = MemorySearchSource(
      build:
          () => SearchLibrary(
            [item],
            [
              SearchUnit(
                item: item,
                id: item.id,
                number: 1,
                fingerprint: '',
                text: const [SearchText('Typed example')],
              ),
            ],
          ),
    );
    final recognizer = FakeSearchRecognizer();
    final controller = LibrarySearchController('owner', source, recognizer);
    addTearDown(controller.dispose);
    await controller.refresh();
    expect(recognizer.calls, 0);
    expect(searchLibrary(controller.library, 'Typed example').pageCount, 1);
  });

  test(
    'incomplete OCR retains a preview but retries; another account cannot reuse cache',
    () async {
      final source = MemorySearchSource();
      final recognizer = FakeSearchRecognizer(
        result: RecognitionResult(
          const [SearchText('partial')],
          preview: Uint8List.fromList([1]),
          complete: false,
        ),
      );
      final controller = LibrarySearchController('owner', source, recognizer);
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.incomplete, 2);
      expect(source.preview, [1]);
      expect(controller.library.units.first.previewRevision, 1);
      await controller.refresh();
      expect(recognizer.calls, 4);
      recognizer.result = const RecognitionResult([]);
      await controller.refresh();
      expect(
        await source.cachedForUnits('other', controller.library.units),
        isEmpty,
      );
    },
  );

  test(
    'closing search during recognition prevents late cache writes',
    () async {
      final source = MemorySearchSource();
      final pending = Completer<RecognitionResult>();
      final recognizer = FakeSearchRecognizer(pending: pending.future);
      final controller = LibrarySearchController('owner', source, recognizer);
      final work = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      controller.dispose();
      pending.complete(const RecognitionResult([SearchText('late')]));
      await work;
      expect(source.writes, isEmpty);
      expect(recognizer.calls, 1);
    },
  );

  test('ink grouping preserves writing order and splits separate lines', () {
    StrokeElement stroke(String id, double y, int z) => StrokeElement(
      id: id,
      tool: NotebookTool.pen,
      opacity: 1,
      color: '#000000',
      width: 2,
      zIndex: z,
      points: [NotebookPoint(x: .1, y: y), NotebookPoint(x: .2, y: y + .03)],
    );
    final lines = groupInkLines([
      stroke('last', .1, 3),
      stroke('first', .1, 1),
      stroke('second line', .5, 2),
    ]);
    expect(lines.map((l) => l.map((s) => s.id).toList()).toList(), [
      ['first', 'last'],
      ['second line'],
    ]);
  });
}
