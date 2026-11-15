import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/data/notebook_page_settings.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/search/notebook_search.dart';
import 'package:jm_notes/search/search_controller.dart';
import 'package:jm_notes/search/search_issue.dart';
import 'package:jm_notes/search/search_models.dart';
import 'package:jm_notes/search/search_recognizer.dart';
import 'package:jm_notes/search/search_source.dart';
import 'package:jm_notes/services/notebook_export_service.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/notebook/notebook_search_sheet.dart';
import 'package:jm_notes/widgets/notebook/notebook_tool_sheets.dart';
import 'package:jm_notes/widgets/search/search_match_widgets.dart';
import 'search_test.dart'
    show MemorySearchSource, FakeSearchRecognizer, searchDate, searchPage;

NotebookSearchRequest requestFor([String type = PageType.notebook]) {
  final page = searchPage('book', type: type);
  final sheets = [
    for (var i = 0; i < 3; i++)
      NotebookPage.paper(
        id: 'sheet-$i',
        notebookId: page.id,
        pageNumber: i + 1,
        paperTemplate: PaperTemplate.squared,
        now: searchDate,
      ).copyWith(
        elements: NotebookPageSettings(
          outline: 'Outline-only words',
          trashed: i == 1,
        ).apply(
          i == 0
              ? const [
                TextElement(
                  id: 'text',
                  x: .1,
                  y: .15,
                  width: .8,
                  height: .3,
                  zIndex: 1,
                  text: 'Chapter 1: Network Diagram and Project Planning',
                  fontSize: 20,
                ),
              ]
              : [],
          'sheet-$i',
        ),
      ),
    NotebookPage.paper(
      id: 'unrelated',
      notebookId: 'different-document',
      pageNumber: 1,
      paperTemplate: PaperTemplate.blank,
      now: searchDate,
    ),
  ];
  return NotebookSearchRequest(
    page: page,
    notebook: Notebook.empty(page.id, searchDate),
    pages: sheets,
  );
}

class PageRecognizer implements SearchRecognizer {
  @override
  String get version => 'fake-v1';
  @override
  Future<RecognitionResult> recognize(SearchUnit unit) async =>
      RecognitionResult(
        unit.number == 2
            ? const [
              SearchText(
                'Chapter',
                kind: SearchTextKind.image,
                bounds: Rect.fromLTWH(.1, .15, .2, .08),
              ),
              SearchText(
                'Chapter 2 (Quality Management & Assurance)',
                kind: SearchTextKind.image,
                bounds: Rect.fromLTWH(.1, .15, .8, .1),
              ),
            ]
            : [],
      );
}

void main() {
  for (final type in [PageType.quicknote, PageType.notebook]) {
    test(
      '$type search scopes pages and reuses the library OCR cache',
      () async {
        final request = requestFor(type);
        final source = MemorySearchSource(
          build: () => throw StateError('Must not load the entire library'),
        );
        final recognizer = FakeSearchRecognizer();
        final controller = LibrarySearchController(
          request.page.userId,
          source,
          recognizer,
          loadLibrary: request.load,
        );
        addTearDown(controller.dispose);
        await controller.refresh();
        expect(controller.error, isNull);
        expect(controller.library.units.map((unit) => unit.id), [
          'sheet-0',
          'sheet-2',
        ]);
        expect(controller.library.units.map((unit) => unit.number), [1, 2]);
        expect(searchLibrary(controller.library, 'Outline-only').pageCount, 0);
        expect(searchLibrary(controller.library, 'Network').pageCount, 1);
        expect(searchLibrary(controller.library, 'Handwritten').pageCount, 2);
        expect(source.writes, ['owner/sheet-0', 'owner/sheet-2']);
        final global = await buildSearchLibrary(request.page.userId, {
          'pages': [request.page.toLocalMap()],
          'notebooks': [request.notebook.toLocalMap()],
          'notebook_pages':
              request.pages.map((page) => page.toLocalMap()).toList(),
        });
        for (final unit in global.units) {
          unit.fingerprint = '${recognizer.version}:${unit.fingerprint}';
        }
        expect(
          (await source.cachedForUnits('owner', global.units)).keys,
          unorderedEquals(global.units.map((unit) => unit.id)),
        );
        expect(
          await source.cachedForUnits('another-owner', global.units),
          isEmpty,
        );
        await controller.refresh();
        expect(recognizer.calls, 2, reason: 'Unchanged OCR should be reused');
        expect(searchLibrary(controller.library, 'Outline-only').pageCount, 0);
      },
    );
  }

  final boundaryKey = GlobalKey();
  late MemorySearchSource source;
  String? selected;

  Future<void> mount(
    WidgetTester tester, {
    bool dark = false,
    double scale = 1,
    double keyboard = 0,
    Size size = const Size(390, 844),
    SearchRecognizer? recognizer,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    selected = null;
    final request = requestFor();
    source = MemorySearchSource(
      build: () => throw StateError('Unexpected library scan'),
    );
    if (Platform.environment['NOTEBOOK_SEARCH_PREVIEW'] == '1') {
      await tester.runAsync(() async {
        for (final family in ['Inter', 'Arial', 'Roboto', 'NotebookModern']) {
          await (FontLoader(family)..addFont(
            rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
          )).load();
        }
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
        source.preview = await NotebookExportService().renderPage(
          request.notebook,
          request.pages.first,
          targetWidth: 300,
        );
      });
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchSourceProvider.overrideWithValue(source),
          searchRecognizerProvider.overrideWith(
            (ref) => recognizer ?? PageRecognizer(),
          ),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  viewInsets: EdgeInsets.only(bottom: keyboard),
                ),
                child: RepaintBoundary(key: boundaryKey, child: child!),
              ),
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    child: const Text('Open search'),
                    onPressed: () async {
                      selected = await showNotebookSheet<String>(
                        context,
                        NotebookSearchSheet(request: request),
                      );
                    },
                  ),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open search'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    if (source.preview != null) {
      await tester.runAsync(
        () => precacheImage(
          MemoryImage(source.preview!),
          tester.element(find.byType(NotebookSearchSheet)),
        ),
      );
      await tester.pump();
    }
  }

  Future<void> query(WidgetTester tester, String text) async {
    await tester.enterText(
      find.byKey(const ValueKey('notebook_page_search')),
      text,
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (Platform.environment['NOTEBOOK_SEARCH_PREVIEW'] != '1') return;
    await tester.runAsync(() async {
      final image = await (boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary)
          .toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('build/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
    'Notes search highlights context, clears, cancels and selects page',
    (tester) async {
      await mount(tester, dark: true);
      await tester.pumpAndSettle();
      expect(find.text('Notes'), findsOneWidget);
      expect(find.text('Outline'), findsNothing);
      expect(find.text('Favorites'), findsNothing);
      expect(find.text('Page number'), findsNothing);
      await query(tester, 'CHAPTER');
      await tester.pumpAndSettle();
      expect(find.text('2 matching pages'), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      final snippets = tester.widgetList<SearchHighlightedText>(
        find.byType(SearchHighlightedText),
      );
      expect(
        snippets.map((widget) => widget.text),
        contains('Chapter 2 (Quality Management & Assurance)'),
      );
      expect(find.byType(SearchMatchPreview), findsNWidgets(2));
      await capture(tester, 'notebook-search-dark');
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(find.text('Find a word or phrase'), findsOneWidget);
      await query(tester, 'quality');
      await tester.pumpAndSettle();
      expect(find.text('1 matching page'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('notebook_search_result_sheet-2')),
      );
      await tester.pumpAndSettle();
      expect(selected, 'sheet-2');
      expect(find.byType(NotebookSearchSheet), findsNothing);
      await tester.tap(find.text('Open search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(selected, isNull);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('small phone, large text and keyboard, dark=$dark', (
      tester,
    ) async {
      await mount(
        tester,
        dark: dark,
        scale: 2,
        keyboard: 290,
        size: const Size(320, 700),
      );
      await tester.pumpAndSettle();
      await query(tester, 'chapter');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2 matching pages'), findsOneWidget);
      await capture(tester, 'notebook-search-large-$dark');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('notebook_search_result_sheet-2')),
        180,
        scrollable:
            find
                .descendant(
                  of: find.byType(NotebookSearchSheet),
                  matching: find.byType(Scrollable),
                )
                .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('typed results remain usable during OCR and after a page issue', (
    tester,
  ) async {
    final pending = Completer<RecognitionResult>();
    await mount(
      tester,
      recognizer: FakeSearchRecognizer(pending: pending.future),
    );
    await query(tester, 'network');
    expect(find.text('1 matching page'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    pending.complete(
      const RecognitionResult([], issues: [SearchIssue.modelDownload]),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 matching page'), findsOneWidget);
    await tester.tap(find.text('2 pages need attention'));
    await tester.pumpAndSettle();
    expect(find.text(SearchIssue.modelDownload.message), findsNWidgets(2));
    expect(find.text('Retry indexing'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('retry clears page issues and closing ignores pending OCR', (
    tester,
  ) async {
    final recognizer = FakeSearchRecognizer(
      result: const RecognitionResult([], issues: [SearchIssue.modelDownload]),
    );
    await mount(tester, recognizer: recognizer);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 pages need attention'));
    await tester.pumpAndSettle();
    recognizer.result = const RecognitionResult([SearchText('Recovery word')]);
    await tester.ensureVisible(find.text('Retry indexing'));
    await tester.tap(find.text('Retry indexing'));
    await tester.pumpAndSettle();
    expect(find.text('2 pages need attention'), findsNothing);
    await query(tester, 'Recovery');
    expect(find.text('2 matching pages'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    final pending = Completer<RecognitionResult>();
    await mount(
      tester,
      recognizer: FakeSearchRecognizer(pending: pending.future),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    pending.complete(const RecognitionResult([SearchText('late result')]));
    await tester.pumpAndSettle();
    expect(source.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
