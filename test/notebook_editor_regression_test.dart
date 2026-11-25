import 'package:jm_notes/data/ai_notes.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:jm_notes/providers/ai_notes_provider.dart';
import 'package:jm_notes/widgets/pages/ai_notes_flow.dart';
import 'support/fake_ai_notes_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jm_notes/screens/pages/quicknote/quicknote_editor_screen.dart';
import 'package:image_picker/image_picker.dart';
import 'package:jm_notes/providers/ocr_provider.dart';
import 'package:jm_notes/widgets/pages/image_to_text_flow.dart';
import 'package:jm_notes/search/search_recognizer.dart';
import 'package:jm_notes/widgets/notebook/notebook_search_sheet.dart';
import 'package:jm_notes/widgets/notebook/notebook_tool_icon.dart';
import 'search_test.dart' show MemorySearchSource, FakeSearchRecognizer;
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_ink_style.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/data/notebook_page_settings.dart';
import 'package:jm_notes/services/notebook_export_service.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/repositories/notebook_repository.dart';
import 'package:jm_notes/screens/pages/notebooks/notebooks_editor_screen.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/search/search_controller.dart';
import 'package:jm_notes/widgets/search/search_match_widgets.dart';
import 'package:jm_notes/widgets/notebook/notebook_canvas.dart';
import 'package:jm_notes/widgets/notebook/notebook_continuous_pages.dart';

class _OcrFlow extends Fake implements ImageToTextFlow {
  _OcrFlow(this.result);
  final List<dynamic>? result;
  int calls = 0;
  bool? canvas;
  @override
  Future<List<dynamic>?> run(
    BuildContext context, {
    ImageSource? source,
    String? imagePath,
    bool canvasText = false,
  }) async {
    calls++;
    canvas = canvasText;
    return result;
  }
}

class MemoryNotebookRepository implements NotebookRepository {
  MemoryNotebookRepository(this.snapshot);
  NotebookSnapshot snapshot;
  final changes = StreamController<NotebookSnapshot>.broadcast();
  final writes = <String>[];
  final deletedPageIds = <String>[];
  final templatePageIds = <String>[];
  bool fail = false;

  Stream<NotebookSnapshot> get snapshots async* {
    yield snapshot;
    yield* changes.stream;
  }

  @override
  Future<List<NotebookPage>> appendAiPages({
    required NotePage page,
    required List<NotebookPage> generated,
    AiNotesResult? aiResult,
    String? targetPageId,
  }) async {
    if (targetPageId != null) {
      final target = snapshot.pages.firstWhere(
        (page) => page.id == targetPageId,
      );
      final updated = target.copyWith(
        elements: [...target.elements, ...generated.first.elements],
      );
      final overflow = [
        for (var i = 1; i < generated.length; i++)
          generated[i].copyWith(pageNumber: target.pageNumber + i),
      ];
      final saved = [
        updated,
        ...overflow,
        ...snapshot.pages
            .where((page) => page.pageNumber > target.pageNumber)
            .map(
              (page) =>
                  page.copyWith(pageNumber: page.pageNumber + overflow.length),
            ),
      ];
      snapshot = NotebookSnapshot(
        notebook: snapshot.notebook,
        pages: [
          ...snapshot.pages.where(
            (page) => page.pageNumber < target.pageNumber,
          ),
          ...saved,
        ],
      );
      changes.add(snapshot);
      return saved;
    }
    final existing =
        snapshot.pages
            .where((p) => generated.any((g) => p.id == g.id))
            .toList();
    if (existing.isNotEmpty) return existing;
    final saved = [
      for (var i = 0; i < generated.length; i++)
        generated[i].copyWith(pageNumber: snapshot.pages.length + i + 1),
    ];
    snapshot = NotebookSnapshot(
      notebook: snapshot.notebook,
      pages: [...snapshot.pages, ...saved],
    );
    changes.add(snapshot);
    return saved;
  }

  @override
  Future<void> updateElements({
    required NotePage page,
    required String notebookPageId,
    required List<NotebookElement> elements,
  }) async {
    if (fail) throw StateError('Disk unavailable');
    writes.add(notebookPageId);
    snapshot = NotebookSnapshot(
      notebook: snapshot.notebook,
      pages:
          snapshot.pages
              .map(
                (p) =>
                    p.id == notebookPageId
                        ? p.copyWith(
                          elements: elements,
                          revision: p.revision + 1,
                        )
                        : p,
              )
              .toList(),
    );
    changes.add(snapshot);
  }

  @override
  Future<void> deleteNotebookPage({
    required NotePage page,
    required NotebookPage notebookPage,
  }) async {
    deletedPageIds.add(notebookPage.id);
    snapshot = NotebookSnapshot(
      notebook: snapshot.notebook,
      pages: snapshot.pages.where((p) => p.id != notebookPage.id).toList(),
    );
    changes.add(snapshot);
  }

  @override
  Future<void> updatePageTemplate({
    required NotePage page,
    required NotebookPage notebookPage,
    required PaperTemplate paperTemplate,
  }) async {
    templatePageIds.add(notebookPage.id);
    snapshot = NotebookSnapshot(
      notebook: snapshot.notebook,
      pages:
          snapshot.pages
              .map(
                (p) =>
                    p.id == notebookPage.id
                        ? p.copyWith(
                          paperTemplate: paperTemplate,
                          revision: p.revision + 1,
                        )
                        : p,
              )
              .toList(),
    );
    changes.add(snapshot);
  }

  @override
  Future<NotebookPage> copyNotebookPage({
    required NotePage page,
    required NotebookPage source,
  }) async {
    final copy = NotebookPage(
      id: 'copied-page',
      notebookId: page.id,
      pageNumber: source.pageNumber + 1,
      backgroundType: source.backgroundType,
      paperTemplate: source.paperTemplate,
      canvasWidth: source.canvasWidth,
      canvasHeight: source.canvasHeight,
      pdfPageNumber: source.pdfPageNumber,
      elements:
          source.elements
              .map(
                (e) => NotebookElement.fromJson(
                  e.toJson()..['id'] = 'copy-${e.id}',
                ),
              )
              .toList(),
      createdAt: source.createdAt,
      updatedAt: source.updatedAt,
    );
    final pages = [...snapshot.pages];
    pages.insert(pages.indexWhere((p) => p.id == source.id) + 1, copy);
    snapshot = NotebookSnapshot(
      notebook: snapshot.notebook,
      pages: [
        for (var i = 0; i < pages.length; i++)
          pages[i].copyWith(pageNumber: i + 1),
      ],
    );
    changes.add(snapshot);
    return copy;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class RecordingNotebookExport extends NotebookExportService {
  final exported = <List<NotebookPage>>[];
  final actions = <String>[];
  bool failExport = false;
  bool cancelSave = false;
  Completer<Uint8List>? pendingBuild;
  Completer<void>? pendingShare;
  @override
  Future<Uint8List> buildPdf({
    required String title,
    required Notebook notebook,
    required List<NotebookPage> pages,
    ValueChanged<int>? onProgress,
    NotebookExportControl? control,
  }) async {
    if (failExport) throw StateError('Unavailable PDF');
    exported.add(pages);
    if (pendingBuild != null) {
      onProgress?.call(pages.length);
      return (control ?? NotebookExportControl()).wait(pendingBuild!.future);
    }
    return Uint8List.fromList([37, 80, 68, 70]);
  }

  @override
  Future<void> share(Uint8List bytes, String title, Rect origin) async {
    actions.add('share');
    if (pendingShare != null) await pendingShare!.future;
  }

  @override
  Future<String?> save(Uint8List bytes, String title) async {
    actions.add('save');
    return cancelSave ? null : 'export.pdf';
  }

  @override
  Future<bool> printPdf(Uint8List bytes, String title) async {
    actions.add('print');
    return true;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final now = DateTime.utc(2026, 9, 6);
  final page = NotePage(
    id: 'notebook',
    userId: 'user',
    pageType: PageType.notebook,
    pageTitle: 'Ideas & discoveries',
    createdAt: now,
    updatedAt: now,
  );
  late MemoryNotebookRepository repository;
  final previewKey = GlobalKey();
  final appPreviewKey = GlobalKey();

  Future<void> capturePreview(WidgetTester tester, String name) async {
    if (Platform.environment['NOTEBOOK_PREVIEW'] != '1') return;
    await tester.runAsync(() async {
      final boundary =
          appPreviewKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('build/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> pumpEditor(
    WidgetTester tester, {
    bool sample = false,
    bool quickNote = false,
    SearchRecognizer? searchRecognizer,
    NotebookExportService? exportService,
    List<NotebookElement>? initialElements,
    bool readOnly = false,
    bool dark = false,
    SearchDestination? searchDestination,
    Size size = const Size(400, 850),
    double textScale = 1,
    ImageToTextFlow? ocrFlow,
    AiNotesFlow? aiFlow,
  }) async {
    final editorPage =
        quickNote
            ? NotePage(
              id: page.id,
              userId: page.userId,
              pageType: PageType.quicknote,
              pageTitle: page.pageTitle,
              createdAt: now,
              updatedAt: now,
            )
            : page;
    if (Platform.environment['NOTEBOOK_PREVIEW'] == '1') {
      await tester.runAsync(() async {
        for (final family in ['Inter', 'Arial', 'Roboto']) {
          await (FontLoader(family)..addFont(
            rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
          )).load();
        }
        for (final font in [
          ('NotebookModern', 'Roboto-Regular.ttf'),
          ('NotebookClassic', 'NotoSerif.ttf'),
          ('NotebookTechnical', 'NotoSansMono.ttf'),
        ]) {
          await (FontLoader(font.$1)
            ..addFont(rootBundle.load('assets/fonts/${font.$2}'))).load();
        }
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    repository = MemoryNotebookRepository(
      NotebookSnapshot(
        notebook: Notebook.empty(
          page.id,
          now,
          defaultPaperTemplate: PaperTemplate.ruledWide,
        ),
        pages: List.generate(
          3,
          (index) => NotebookPage.paper(
            id: 'page-$index',
            notebookId: page.id,
            pageNumber: index + 1,
            paperTemplate: PaperTemplate.ruledWide,
            now: now,
          ).copyWith(
            elements:
                index == 0 && initialElements != null
                    ? initialElements
                    : sample && index == 0
                    ? const [
                      TextElement(
                        id: 'heading',
                        x: .08,
                        y: .06,
                        width: .85,
                        height: .1,
                        zIndex: 1,
                        text: 'Small ideas, big possibilities',
                        bold: true,
                        fontSize: 21,
                        color: '#1565C0',
                      ),
                      TextElement(
                        id: 'notes',
                        x: .08,
                        y: .22,
                        width: .84,
                        height: .35,
                        zIndex: 2,
                        text:
                            'Today’s focus\n\nCapture the idea while it is fresh.\nSketch a little. Ask better questions.\nLeave room for what comes next.',
                        fontSize: 17,
                      ),
                      StrokeElement(
                        id: 'underline',
                        tool: NotebookTool.highlighter,
                        color: '#FFEB3B',
                        width: 18,
                        opacity: .35,
                        zIndex: 3,
                        points: [
                          NotebookPoint(x: .09, y: .275),
                          NotebookPoint(x: .39, y: .275),
                        ],
                      ),
                    ]
                    : const [],
          ),
        ),
      ),
    );
    addTearDown(repository.changes.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiNotesFlowProvider.overrideWithValue(
            aiFlow ??
                AiNotesFlow(
                  session: () => AiNotesSession(page.userId, 'test-token'),
                ),
          ),
          if (aiFlow != null)
            currentUserProvider.overrideWithValue(
              User(
                id: page.userId,
                appMetadata: {},
                userMetadata: {},
                aud: 'authenticated',
                createdAt: now.toIso8601String(),
              ),
            ),
          if (ocrFlow != null)
            imageToTextFlowProvider.overrideWithValue(ocrFlow),
          if (searchDestination != null)
            searchDestinationProvider.overrideWith((ref) => searchDestination),
          notebookRepositoryProvider.overrideWithValue(repository),
          if (exportService != null)
            notebookExportServiceProvider.overrideWithValue(exportService),
          if (searchRecognizer != null) ...[
            searchSourceProvider.overrideWithValue(MemorySearchSource()),
            searchRecognizerProvider.overrideWith((_) => searchRecognizer),
          ],
          notebookProvider(
            editorPage,
          ).overrideWith((_) => repository.snapshots),
          notebookSyncErrorProvider.overrideWith((_) => const Stream.empty()),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: RepaintBoundary(key: appPreviewKey, child: child!),
              ),
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    child: const Text('Open notebook'),
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => RepaintBoundary(
                                  key: previewKey,
                                  child:
                                      quickNote
                                          ? QuickNoteEditorScreen(
                                            page: editorPage,
                                          )
                                          : NotebooksEditorScreen(
                                            page: editorPage,
                                          ),
                                ),
                          ),
                        ),
                  ),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open notebook'));
    await tester.pumpAndSettle();
    if (!readOnly) {
      await tester.tap(find.byKey(const ValueKey('notebook_read_only')));
      await tester.pumpAndSettle();
    }
  }

  Future<void> pickTool(WidgetTester tester, NotebookTool tool) async {
    if (tool == NotebookTool.select) {
      await tester.tap(find.byKey(const ValueKey('notebook_select_tool')));
      await tester.pumpAndSettle();
      return;
    }
    await tester.tap(find.byKey(const ValueKey('notebook_all_tools')));
    await tester.pumpAndSettle();
    final item = find.byKey(ValueKey('notebook_pick_${tool.name}'));
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  NotebookCanvas canvas(WidgetTester tester, [int index = 0]) =>
      tester.widget<NotebookCanvas>(
        find.byKey(ValueKey('notebook_page_canvas_page-$index')),
      );

  NotebookPageNavigationController documentView(WidgetTester tester) =>
      tester
          .widget<NotebookContinuousPages>(find.byType(NotebookContinuousPages))
          .navigationController!;

  Future<void> dot(WidgetTester tester, [int index = 0]) async {
    final origin = tester.getTopLeft(
      find.byKey(ValueKey('notebook_page_canvas_page-$index')),
    );
    await tester.tapAt(origin + const Offset(80, 100));
    await tester.pump();
  }

  Future<void> tapControl(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openViewControls(WidgetTester tester) async {
    await tapControl(tester, find.byKey(const ValueKey('editor_more')));
    await tapControl(tester, find.text('View controls'));
  }

  Future<void> closeSheet(WidgetTester tester) =>
      tapControl(tester, find.byKey(const ValueKey('notebook_sheet_close')));

  for (final quickNote in [false, true]) {
    testWidgets(
      'AI notes insert into the selected page in the same document: quick=$quickNote',
      (tester) async {
        final flow = FakeAiNotesFlow(repeatDelivery: true);
        await pumpEditor(
          tester,
          sample: true,
          quickNote: quickNote,
          aiFlow: flow,
        );
        final original =
            repository.snapshot.pages.first.elements.first.toJson();
        await tester.tap(find.byTooltip('Summarize Notes'));
        await tester.pumpAndSettle();
        expect(find.text('Choose a page'), findsOneWidget);
        final target = repository.snapshot.pages[1];
        await tester.tap(find.byKey(ValueKey('summary_target_${target.id}')));
        await tester.pumpAndSettle();
        expect(flow.documents, [page.id]);
        expect(repository.snapshot.pages, hasLength(3));
        expect(
          repository.snapshot.pages.first.elements.first.toJson(),
          original,
        );
        final generated = repository.snapshot.pages.firstWhere(
          (page) => page.id == target.id,
        );
        expect(generated.notebookId, page.id);
        expect(
          generated.elements.whereType<TextElement>().any(
            (e) => e.text == 'Workshop notes',
          ),
          isTrue,
        );
        expect(
          tester
              .widget<NotebookCanvas>(
                find.byKey(ValueKey('notebook_page_canvas_${generated.id}')),
              )
              .readOnly,
          isFalse,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final quickNote in [false, true]) {
    for (final accepted in [false, true]) {
      testWidgets(
        'Image to text inserts an undoable canvas box only after acceptance: quick=$quickNote accepted=$accepted',
        (tester) async {
          final flow = _OcrFlow(
            accepted
                ? [
                  {'insert': 'Recognized 中文 text\n'},
                ]
                : null,
          );
          await pumpEditor(tester, quickNote: quickNote, ocrFlow: flow);
          await tester.tap(find.byKey(const ValueKey('notebook_all_tools')));
          await tester.pumpAndSettle();
          final action = find.byKey(const ValueKey('notebook_image_to_text'));
          await tester.ensureVisible(action);
          expect(
            tester.getTopLeft(action).dy,
            greaterThan(tester.getTopLeft(find.text('Show Recordings')).dy),
          );
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(flow.calls, 1);
          expect(flow.canvas, isTrue);
          final boxes =
              canvas(tester).elements.whereType<TextElement>().toList();
          expect(boxes, hasLength(accepted ? 1 : 0));
          if (accepted) {
            expect(boxes.single.text, 'Recognized 中文 text');
            expect(canvas(tester).selectedElementId, boxes.single.id);
            expect(canvas(tester).tool, NotebookTool.select);
            await tester.pump(const Duration(milliseconds: 800));
            expect(
              repository.snapshot.pages.first.elements
                  .whereType<TextElement>()
                  .single
                  .text,
              'Recognized 中文 text',
            );
            final target = canvas(tester);
            target.onInteractionStart();
            target.onMoveElement(boxes.single.id, const Offset(.1, .1));
            target.onInteractionEnd();
            await tester.pumpAndSettle();
            expect(
              canvas(tester).elements.whereType<TextElement>().single.x,
              closeTo(boxes.single.x + .1, .001),
            );
            // Undo the move, then undo insertion as separate normal canvas edits.
            await tester.tap(find.byKey(const ValueKey('editor_undo')));
            await tester.pumpAndSettle();
            expect(
              canvas(tester).elements.whereType<TextElement>().single.x,
              boxes.single.x,
            );
            await tester.tap(find.byKey(const ValueKey('editor_undo')));
            await tester.pumpAndSettle();
            expect(canvas(tester).elements.whereType<TextElement>(), isEmpty);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('More search opens the matching page; Quick Note: $quickNote', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        quickNote: quickNote,
        sample: true,
        searchRecognizer: FakeSearchRecognizer(),
      );
      await tapControl(tester, find.byKey(const ValueKey('editor_more')));
      await tapControl(tester, find.text('Search'));
      expect(find.byType(NotebookSearchSheet), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('notebook_page_search')),
        'Handwritten',
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('3 matching pages'), findsOneWidget);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_search_result_page-1')),
      );
      expect(find.byType(NotebookSearchSheet), findsNothing);
      expect(
        tester
            .widget<NotebookContinuousPages>(
              find.byType(NotebookContinuousPages),
            )
            .activePageId,
        'page-1',
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('search saves and includes the latest editor content', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      sample: true,
      searchRecognizer: FakeSearchRecognizer(),
    );
    // Add ink without waiting for the save debounce, then immediately search.
    await dot(tester);
    await tapControl(tester, find.byKey(const ValueKey('editor_more')));
    await tapControl(tester, find.text('Search'));
    expect(repository.writes, contains('page-0'));
    final sheet = tester.widget<NotebookSearchSheet>(
      find.byType(NotebookSearchSheet),
    );
    expect(
      sheet.request.pages.first.elements.whereType<StrokeElement>().length,
      greaterThan(1),
    );
    await tester.enterText(
      find.byKey(const ValueKey('notebook_page_search')),
      'possibilities',
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('1 matching page'), findsOneWidget);
    await tapControl(tester, find.text('Cancel'));
    expect(
      tester
          .widget<NotebookContinuousPages>(find.byType(NotebookContinuousPages))
          .activePageId,
      'page-0',
    );
  });
  testWidgets('search destination waits for a newly opened notebook to load', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      readOnly: true,
      searchDestination: const SearchDestination(
        'notebook',
        'page-2',
        bounds: [Rect.fromLTWH(.1, .75, .35, .05)],
      ),
    );
    expect(
      tester
          .widget<NotebookContinuousPages>(find.byType(NotebookContinuousPages))
          .activePageId,
      'page-2',
    );
    final match = tester.widget<SearchRegionHighlight>(
      find.byType(SearchRegionHighlight),
    );
    expect(match.bounds.single.top, .75);
    expect(tester.takeException(), isNull);
  });

  testWidgets('notebook highlights live text and fades as the reader moves', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      sample: true,
      readOnly: true,
      searchDestination: const SearchDestination(
        'notebook',
        'page-0',
        query: 'possibilities',
        notebookTextId: 'heading',
        bounds: [Rect.fromLTWH(.2, .8, .1, .05)],
      ),
    );
    Finder highlighted(bool Function(double) alphaMatches) =>
        find.byWidgetPredicate((widget) {
          if (widget is! RichText) return false;
          var matched = false;
          widget.text.visitChildren((span) {
            final color = span.style?.backgroundColor;
            matched =
                span is TextSpan &&
                span.text == 'possibilities' &&
                color != null &&
                alphaMatches(color.a);
            return !matched;
          });
          return matched;
        });
    expect(highlighted((alpha) => alpha == 1), findsOneWidget);
    expect(find.byType(SearchRegionHighlight), findsNothing);
    await tester.drag(
      find.byKey(const ValueKey('notebook_page_canvas_page-0')),
      const Offset(0, -50),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(highlighted((alpha) => alpha > 0 && alpha < 1), findsOneWidget);
    await tester.pumpAndSettle();
    expect(highlighted((_) => true), findsNothing);
  });

  testWidgets('reading mode keeps scrolling after a flick is released', (
    tester,
  ) async {
    await pumpEditor(tester, sample: true, readOnly: true);
    final list = find.byKey(const ValueKey('notebook_continuous_page_list'));
    final scrollable =
        find.descendant(of: list, matching: find.byType(Scrollable)).first;
    final position = tester.state<ScrollableState>(scrollable).position;
    await tester.fling(
      find.byKey(const ValueKey('notebook_page_canvas_page-0')),
      const Offset(0, -100),
      900,
    );
    await tester.pump();
    final releasedAt = position.pixels;
    await tester.pump(const Duration(milliseconds: 120));
    expect(position.pixels, greaterThan(releasedAt));
    await tester.pumpAndSettle();
    expect(repository.snapshot.pages.first.elements, hasLength(3));
  });

  testWidgets(
    'search destination selects the matching sheet in an already open editor',
    (tester) async {
      await pumpEditor(tester, readOnly: true);
      final context = tester.element(find.byType(NotebooksEditorScreen));
      final container = ProviderScope.containerOf(context);
      container
          .read(searchDestinationProvider.notifier)
          .state = const SearchDestination('notebook', 'page-2');
      await tester.pumpAndSettle();
      expect(container.read(searchDestinationProvider), isNull);
      expect(
        tester
            .widget<NotebookContinuousPages>(
              find.byType(NotebookContinuousPages),
            )
            .activePageId,
        'page-2',
      );
      container
          .read(searchDestinationProvider.notifier)
          .state = const SearchDestination('other-notebook', 'page-0');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<NotebookContinuousPages>(
              find.byType(NotebookContinuousPages),
            )
            .activePageId,
        'page-2',
      );
      container
          .read(searchDestinationProvider.notifier)
          .state = const SearchDestination('notebook', 'page-0');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<NotebookContinuousPages>(
              find.byType(NotebookContinuousPages),
            )
            .activePageId,
        'page-0',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'document buttons stay at the end of the main navigation and open reference sheets',
    (tester) async {
      await pumpEditor(tester, sample: true, size: const Size(360, 800));
      final share = find.byKey(const ValueKey('notebook_share_export'));
      final more = find.byKey(const ValueKey('editor_more'));
      expect(tester.getCenter(share).dy, tester.getCenter(more).dy);
      expect(tester.getCenter(share).dx, lessThan(tester.getCenter(more).dx));
      expect(tester.getRect(more).right, lessThanOrEqualTo(360));
      await tapControl(tester, share);
      expect(find.text('Share and Export'), findsOneWidget);
      expect(find.text('Send an annotated PDF'), findsOneWidget);
      await capturePreview(tester, 'notebook-share-export-sheet');
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_sheet_close')),
      );
      await tapControl(tester, more);
      expect(find.text('More'), findsOneWidget);
      expect(find.text('Copy Page'), findsOneWidget);
      await capturePreview(tester, 'notebook-more-sheet');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'share, page export, notebook export and print include the current annotation snapshot',
    (tester) async {
      final export = RecordingNotebookExport();
      await pumpEditor(tester, exportService: export);
      await dot(tester);
      for (final label in [
        'Export This Page',
        'Export All',
        'Share…',
        'Print',
      ]) {
        await tapControl(
          tester,
          find.byKey(const ValueKey('notebook_share_export')),
        );
        await tapControl(tester, find.text(label));
      }
      expect(export.exported.map((pages) => pages.length), [1, 3, 3, 3]);
      expect(export.actions, ['save', 'save', 'share', 'print']);
      for (final pages in export.exported) {
        expect(pages.first.elements.whereType<StrokeElement>(), hasLength(1));
      }
      export.failExport = true;
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_share_export')),
      );
      await tapControl(tester, find.text('Export All'));
      expect(find.textContaining('Unavailable PDF'), findsOneWidget);
      export.failExport = false;
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_share_export')),
      );
      await tapControl(tester, find.text('Export All'));
      expect(export.actions.last, 'save');
    },
  );

  testWidgets(
    'PDF preparation can be cancelled without later sharing and can be retried',
    (tester) async {
      final export =
          RecordingNotebookExport()..pendingBuild = Completer<Uint8List>();
      await pumpEditor(tester, exportService: export);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_share_export')),
      );
      await tester.tap(find.text('Share…'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Finalizing PDF…'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(export.actions, isEmpty);
      export.pendingBuild!.complete(Uint8List.fromList([37, 80, 68, 70]));
      await tester.pumpAndSettle();
      expect(export.actions, isEmpty);
      export.pendingBuild = null;
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_share_export')),
      );
      await tapControl(tester, find.text('Share…'));
      expect(export.actions, ['share']);
      expect(tester.takeException(), isNull);
    },
  );

  for (final quickNote in [false, true]) {
    testWidgets(
      'PDF save confirms successful exports only, quickNote=$quickNote',
      (tester) async {
        final export = RecordingNotebookExport()..cancelSave = true;
        await pumpEditor(tester, quickNote: quickNote, exportService: export);
        await tapControl(
          tester,
          find.byKey(const ValueKey('notebook_share_export')),
        );
        await tapControl(tester, find.text('Export All'));
        expect(find.text('Annotated PDF exported'), findsNothing);
        export.cancelSave = false;
        await tapControl(
          tester,
          find.byKey(const ValueKey('notebook_share_export')),
        );
        await tapControl(tester, find.text('Export All'));
        expect(find.text('Annotated PDF exported'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'PDF preparation indicator ends before waiting for native sharing',
    (tester) async {
      final export =
          RecordingNotebookExport()..pendingShare = Completer<void>();
      await pumpEditor(tester, exportService: export);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_share_export')),
      );
      await tapControl(tester, find.text('Share…'));
      expect(export.actions, ['share']);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('Preparing PDF'), findsNothing);
      expect(find.textContaining('Finalizing PDF'), findsNothing);
      export.pendingShare!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'favorites and outline entries persist and can be found in page navigation',
    (tester) async {
      await pumpEditor(tester, sample: true);
      await tapControl(tester, find.byKey(const ValueKey('editor_more')));
      await tapControl(tester, find.text('Add to Favorites'));
      await tester.pump(const Duration(seconds: 1));
      expect(
        NotebookPageSettings.of(
          repository.snapshot.pages.first.elements,
        ).favorite,
        isTrue,
      );
      await tapControl(tester, find.byKey(const ValueKey('editor_more')));
      await tapControl(tester, find.text('Add Page to Outline'));
      await tester.enterText(find.byType(TextField), 'Ideas');
      await tapControl(tester, find.text('Save').last);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(seconds: 1));
      expect(
        NotebookPageSettings.of(
          repository.snapshot.pages.first.elements,
        ).outline,
        'Ideas',
      );
      await tapControl(tester, find.byKey(const ValueKey('editor_more')));
      await tapControl(tester, find.text('Go to Page'));
      await tapControl(tester, find.text('Outline'));
      expect(
        find.byKey(const ValueKey('notebook_search_result_page-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('notebook_search_result_page-1')),
        findsNothing,
      );
      await tester.enterText(
        find.byKey(const ValueKey('notebook_page_search')),
        'possibilities',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notebook_search_result_page-0')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'rotating a page rotates the canvas and keeps annotations undoable',
    (tester) async {
      await pumpEditor(tester, sample: true);
      final pageFinder = find.byKey(
        const ValueKey('notebook_page_canvas_page-0'),
      );
      final original = tester.getSize(pageFinder);
      await tapControl(tester, find.byKey(const ValueKey('editor_more')));
      await tapControl(tester, find.text('Rotate Page'));
      await tapControl(tester, find.text('90° clockwise'));
      await tester.pump(const Duration(seconds: 1));
      expect(
        NotebookPageSettings.of(
          repository.snapshot.pages.first.elements,
        ).quarterTurns,
        1,
      );
      expect(canvas(tester).elements.whereType<TextElement>(), hasLength(2));
      final rotated = tester.getSize(pageFinder);
      expect(
        rotated.width / rotated.height,
        closeTo(original.width / original.height, .001),
      );
      final box =
          find
              .ancestor(of: pageFinder, matching: find.byType(RotatedBox))
              .first;
      expect(tester.widget<RotatedBox>(box).quarterTurns, 1);
      await tapControl(tester, find.byKey(const ValueKey('editor_undo')));
      expect(NotebookPageSettings.of(canvas(tester).elements).quarterTurns, 0);
    },
  );

  testWidgets(
    'moving to Trash and restoring preserves the page and its annotations',
    (tester) async {
      await pumpEditor(tester, sample: true);
      await tapControl(tester, find.byKey(const ValueKey('editor_more')));
      await tapControl(tester, find.text('Move Page to Trash'));
      await tapControl(tester, find.text('Move to Trash'));
      await tester.pumpAndSettle();
      expect(
        NotebookPageSettings.of(
          repository.snapshot.pages.first.elements,
        ).trashed,
        isTrue,
      );
      expect(
        repository.snapshot.pages.first.elements.whereType<TextElement>(),
        hasLength(2),
      );
      expect(
        find.byKey(const ValueKey('notebook_page_canvas_page-0')),
        findsNothing,
      );
      await tapControl(tester, find.byKey(const ValueKey('editor_more')));
      await tapControl(tester, find.text('Page Trash'));
      await tapControl(tester, find.text('Restore'));
      await tester.pumpAndSettle();
      expect(
        NotebookPageSettings.of(
          repository.snapshot.pages.first.elements,
        ).trashed,
        isFalse,
      );
      expect(
        repository.snapshot.pages.first.elements.whereType<TextElement>(),
        hasLength(2),
      );
    },
  );

  testWidgets(
    'selective clearing preserves other items and page properties, and undo restores content',
    (tester) async {
      final items = const NotebookPageSettings(favorite: true).apply(const [
        TextElement(
          id: 'text',
          x: .1,
          y: .1,
          width: .5,
          height: .1,
          zIndex: 1,
          text: 'Keep ink',
        ),
        StrokeElement(
          id: 'ink',
          tool: NotebookTool.pen,
          zIndex: 2,
          color: '#000000',
          width: 3,
          opacity: 1,
          points: [NotebookPoint(x: .2, y: .3), NotebookPoint(x: .4, y: .3)],
        ),
      ], 'page-0');
      await pumpEditor(tester, initialElements: items);
      await tapControl(tester, find.byKey(const ValueKey('editor_more')));
      await tapControl(tester, find.text('Delete Specific Items'));
      await tapControl(tester, find.text('Text'));
      await tapControl(tester, find.text('Delete Selected Items'));
      expect(canvas(tester).elements.whereType<TextElement>(), isEmpty);
      expect(canvas(tester).elements.whereType<StrokeElement>(), hasLength(1));
      expect(NotebookPageSettings.of(canvas(tester).elements).favorite, isTrue);
      await tapControl(tester, find.byKey(const ValueKey('editor_undo')));
      expect(canvas(tester).elements.whereType<TextElement>(), hasLength(1));
    },
  );

  testWidgets(
    'copying a page retains its content and inserts a separate page',
    (tester) async {
      await pumpEditor(tester, sample: true);
      await tapControl(tester, find.byKey(const ValueKey('editor_more')));
      await tapControl(tester, find.text('Copy Page'));
      expect(repository.snapshot.pages, hasLength(4));
      expect(repository.snapshot.pages[1].id, 'copied-page');
      expect(
        repository.snapshot.pages[1].elements.whereType<TextElement>(),
        hasLength(2),
      );
      expect(repository.snapshot.pages[0].elements.first.id, 'heading');
      expect(repository.snapshot.pages[1].elements.first.id, 'copy-heading');
      expect(
        tester
            .widget<NotebookContinuousPages>(
              find.byType(NotebookContinuousPages),
            )
            .activePageId,
        'copied-page',
      );
    },
  );

  for (final item in <NotebookElement>[
    const TextElement(
      id: 'movable',
      x: .15,
      y: .15,
      width: .5,
      height: .2,
      zIndex: 1,
      text: 'Move this text',
    ),
    const ShapeElement(
      id: 'movable',
      x: .15,
      y: .15,
      width: .5,
      height: .2,
      zIndex: 1,
    ),
    const ImageElement(
      id: 'movable',
      assetId: 'fixture-image',
      x: .15,
      y: .15,
      width: .5,
      height: .2,
      zIndex: 1,
    ),
    const ShapeElement(
      id: 'movable',
      shape: 'star',
      isStamp: true,
      x: .15,
      y: .15,
      width: .5,
      height: .2,
      zIndex: 1,
    ),
    const StrokeElement(
      id: 'movable',
      tool: NotebookTool.pen,
      color: '#000000',
      width: 3,
      opacity: 1,
      zIndex: 1,
      points: [NotebookPoint(x: .2, y: .25), NotebookPoint(x: .6, y: .25)],
    ),
  ]) {
    final kind = item is ShapeElement && item.isStamp ? 'element' : item.type;
    testWidgets(
      'selection row stays hidden throughout a $kind drag and returns on release',
      (tester) async {
        await pumpEditor(tester, initialElements: [item]);
        await pickTool(tester, NotebookTool.select);
        final pageFinder = find.byKey(
          const ValueKey('notebook_page_canvas_page-0'),
        );
        final origin = tester.getTopLeft(pageFinder),
            size = tester.getSize(pageFinder);
        final position = origin + Offset(size.width * .4, size.height * .25);
        await tester.tapAt(position);
        await tester.pumpAndSettle();
        final bar = find.byKey(const ValueKey('notebook_floating_selection'));
        expect(bar, findsOneWidget);
        final initialRect = tester.getRect(bar);
        final gesture = await tester.startGesture(position);
        await gesture.moveBy(const Offset(25, 30));
        await tester.pump();
        expect(bar, findsNothing);
        if (kind == 'shape') {
          await capturePreview(tester, 'notebook-drag-hidden');
        }
        await tester.pump(const Duration(milliseconds: 400));
        expect(bar, findsNothing);
        await gesture.moveBy(const Offset(-10, 20));
        await tester.pump();
        expect(bar, findsNothing);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(bar, findsOneWidget);
        expect(tester.getRect(bar), isNot(initialRect));
        if (kind == 'shape') {
          await capturePreview(tester, 'notebook-drag-released');
        }
        expect(canvas(tester).selectedElementId, item.id);
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          repository.snapshot.pages.first.elements.single.toJson(),
          canvas(tester).elements.single.toJson(),
        );
        await tapControl(tester, find.byKey(const ValueKey('editor_undo')));
        expect(canvas(tester).elements.single.toJson(), item.toJson());
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'cancelled resize and pinch restore selection controls after the gesture ends',
    (tester) async {
      const item = ShapeElement(
        id: 'movable',
        x: .15,
        y: .15,
        width: .5,
        height: .2,
        zIndex: 1,
      );
      await pumpEditor(tester, initialElements: [item]);
      await pickTool(tester, NotebookTool.select);
      final pageFinder = find.byKey(
        const ValueKey('notebook_page_canvas_page-0'),
      );
      final origin = tester.getTopLeft(pageFinder),
          size = tester.getSize(pageFinder);
      await tester.tapAt(origin + Offset(size.width * .4, size.height * .25));
      await tester.pumpAndSettle();
      final bar = find.byKey(const ValueKey('notebook_floating_selection'));
      final corner = origin + Offset(size.width * .65, size.height * .35);
      var gesture = await tester.startGesture(corner);
      await gesture.moveBy(const Offset(25, 25));
      await tester.pump();
      expect(bar, findsNothing);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(bar, findsOneWidget);
      expect(canvas(tester).elements.single.toJson(), item.toJson());
      gesture = await tester.startGesture(corner, pointer: 2);
      await gesture.moveBy(const Offset(20, 20));
      await tester.pump();
      final second = await tester.startGesture(
        origin + const Offset(340, 400),
        pointer: 3,
      );
      await tester.pump();
      expect(bar, findsNothing);
      expect(canvas(tester).elements.single.toJson(), item.toJson());
      await second.up();
      await tester.pump();
      expect(bar, findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(bar, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'main laser chevron opens Dot and Line while the second bar has no laser settings',
    (tester) async {
      await pumpEditor(tester, size: const Size(360, 720));
      await pickTool(tester, NotebookTool.laser);
      final settings = find.byKey(const ValueKey('notebook_laser_settings'));
      final current = find.byKey(const ValueKey('notebook_current_tool'));
      final tools = find.byKey(const ValueKey('notebook_all_tools'));
      expect(find.descendant(of: current, matching: settings), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('notebook_annotation_toolbar')),
          matching: settings,
        ),
        findsNothing,
      );
      expect(
        tester.getCenter(settings).dx,
        lessThan(tester.getCenter(tools).dx),
      );
      await tester.tap(settings);
      await tester.pumpAndSettle();
      expect(find.text('Laser Pointer'), findsOneWidget);
      expect(find.text('Dot'), findsOneWidget);
      expect(find.text('Line'), findsOneWidget);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_laser_mode_line')),
      );
      await capturePreview(tester, 'notebook-main-laser-settings');
      await closeSheet(tester);
      await tapControl(tester, tools);
      expect(find.text('Writing Tools'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('notebook tools use white idle icons on dark surfaces', (
    tester,
  ) async {
    await pumpEditor(tester, dark: true);
    Finder iconIn(String key, IconData icon) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byIcon(icon),
    );
    Color? renderedColor(Finder finder) {
      final icon = tester.widget<Icon>(finder);
      return icon.color ?? IconTheme.of(tester.element(finder)).color;
    }

    expect(
      renderedColor(
        iconIn('notebook_exit_annotation', Icons.arrow_back_rounded),
      ),
      Colors.white,
    );
    expect(
      renderedColor(iconIn('editor_undo', Icons.undo_rounded)),
      isNot(Colors.white),
    );
    final selectedPen = find.descendant(
      of: find.byKey(const ValueKey('notebook_tool_pen')),
      matching: find.byType(NotebookToolIcon),
    );
    expect(
      tester.widget<NotebookToolIcon>(selectedPen).color,
      AppTheme.darkTheme.colorScheme.primary,
    );
    await tester.tap(find.byKey(const ValueKey('notebook_all_tools')));
    await tester.pumpAndSettle();
    expect(
      renderedColor(iconIn('notebook_pick_text', Icons.text_fields_rounded)),
      Colors.white,
    );
    expect(renderedColor(find.byIcon(Icons.mic_none_rounded)), Colors.white);
    final eraser = find.descendant(
      of: find.byKey(const ValueKey('notebook_pick_eraser')),
      matching: find.byType(NotebookToolIcon),
    );
    expect(IconTheme.of(tester.element(eraser)).color, Colors.white);
    expect(
      renderedColor(iconIn('notebook_sheet_close', Icons.close)),
      Colors.white,
    );
  });

  testWidgets(
    'floating shape controls move sides and stay at screen size while zooming',
    (tester) async {
      await pumpEditor(tester);
      await pickTool(tester, NotebookTool.shape);
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('notebook_page_canvas_page-0')),
      );
      await tester.dragFrom(
        origin + const Offset(60, 65),
        const Offset(160, 85),
      );
      await tester.pumpAndSettle();
      final bar = find.byKey(const ValueKey('notebook_floating_selection'));
      final first = tester.getRect(bar);
      expect(first.top, greaterThan(origin.dy + 188));
      expect(find.byTooltip('Zoom in'), findsNothing);
      expect(
        find.text('Drag to draw · Select to resize or rotate'),
        findsNothing,
      );
      final viewport = tester.getRect(
        find.byKey(const ValueKey('notebook_edge_to_edge_canvas')),
      );
      expect(viewport.bottom, 850);
      await capturePreview(tester, 'notebook-floating-upper');
      await tester.dragFrom(
        origin + const Offset(140, 105),
        const Offset(0, 295),
      );
      await tester.pumpAndSettle();
      var shape = canvas(tester).elements.single as ShapeElement;
      final pageSize = tester.getSize(
        find.byKey(const ValueKey('notebook_page_canvas_page-0')),
      );
      expect(
        tester.getRect(bar).bottom,
        lessThan(origin.dy + shape.y * pageSize.height),
      );
      await capturePreview(tester, 'notebook-floating-lower');
      documentView(tester).zoomTo(1.5);
      await tester.pumpAndSettle();
      expect(tester.getSize(bar), first.size);
      expect(tester.getRect(bar).left, greaterThanOrEqualTo(viewport.left));
      expect(tester.getRect(bar).right, lessThanOrEqualTo(viewport.right));
      await tapControl(tester, find.byTooltip('Delete selected'));
      expect(canvas(tester).elements, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'connector anchors save, undo, redo and reopen with the edited path',
    (tester) async {
      await pumpEditor(tester);
      await pickTool(tester, NotebookTool.shape);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_shape_curve')),
      );
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('notebook_page_canvas_page-0')),
      );
      final gesture = await tester.startGesture(origin + const Offset(80, 80));
      for (final point in [
        const Offset(160, 65),
        const Offset(245, 145),
        const Offset(140, 240),
        const Offset(230, 310),
      ]) {
        await gesture.moveTo(origin + point);
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      final before = (canvas(tester).elements.single as ShapeElement).toJson();
      final anchorDrag = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey('notebook_connector_anchor_1')),
        ),
      );
      await anchorDrag.moveBy(const Offset(35, 25));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('notebook_floating_selection')),
        findsNothing,
      );
      await anchorDrag.up();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notebook_floating_selection')),
        findsOneWidget,
      );
      final after = canvas(tester).elements.single.toJson();
      expect(after, isNot(equals(before)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(repository.snapshot.pages.first.elements.single.toJson(), after);
      await capturePreview(tester, 'notebook-editable-connector');
      await tapControl(tester, find.byKey(const ValueKey('editor_undo')));
      expect(canvas(tester).elements.single.toJson(), before);
      await tapControl(tester, find.byKey(const ValueKey('editor_redo')));
      expect(canvas(tester).elements.single.toJson(), after);
      await tapControl(tester, find.byKey(const ValueKey('editor_back')));
      await tapControl(tester, find.text('Open notebook'));
      expect(canvas(tester).elements.single.toJson(), after);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'text selections use the floating row and retain keyboard editing',
    (tester) async {
      await pumpEditor(tester, sample: true);
      await pickTool(tester, NotebookTool.select);
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('notebook_page_canvas_page-0')),
      );
      await tester.tapAt(origin + const Offset(150, 45));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notebook_floating_selection')),
        findsOneWidget,
      );
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_selection_edit')),
      );
      expect(
        find.byKey(const ValueKey('notebook_floating_selection')),
        findsNothing,
      );
      await tester.enterText(
        find.byType(TextField),
        'Edited from the floating row',
      );
      await tapControl(tester, find.text('Save'));
      expect(
        canvas(tester).elements.whereType<TextElement>().first.text,
        'Edited from the floating row',
      );
      expect(
        find.byKey(const ValueKey('notebook_floating_selection')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tool categories omit the active category and preserve writing selection',
    (tester) async {
      await pumpEditor(tester);
      await pickTool(tester, NotebookTool.select);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_all_tools')),
      );
      final labels =
          tester
              .widgetList<ListTile>(find.byType(ListTile))
              .map((w) => w.title)
              .whereType<Text>()
              .map((w) => w.data)
              .toList();
      expect(labels.take(7), [
        'Writing Tools',
        'Eraser',
        'Text',
        'Elements',
        'Images',
        'Shapes',
        'Laser Pointer',
      ]);
      await capturePreview(tester, 'notebook-categories');
      await tapControl(tester, find.byKey(const ValueKey('notebook_pick_pen')));
      await tapControl(tester, find.byTooltip('Standard Pencil'));
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_all_tools')),
      );
      expect(find.text('Writing Tools'), findsNothing);
      expect(find.text('Standard Pencil'), findsNothing);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_pick_eraser')),
      );
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_all_tools')),
      );
      expect(find.byKey(const ValueKey('notebook_pick_eraser')), findsNothing);
      await tapControl(tester, find.byKey(const ValueKey('notebook_pick_pen')));
      expect(canvas(tester).tool, NotebookTool.pencil);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'eraser filters, stroke mode, auto-deselect and clear page preserve undo',
    (tester) async {
      await pumpEditor(tester);
      await dot(tester);
      await pickTool(tester, NotebookTool.eraser);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_action_eraser_advanced')),
      );
      await tapControl(tester, find.widgetWithText(SwitchListTile, 'Pen'));
      await closeSheet(tester);
      await dot(tester);
      expect(canvas(tester).elements, hasLength(1));
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_eraser_type')),
      );
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_eraser_mode_stroke')),
      );
      await capturePreview(tester, 'notebook-eraser');
      await closeSheet(tester);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_action_eraser_advanced')),
      );
      await tapControl(tester, find.widgetWithText(SwitchListTile, 'Pen'));
      await tapControl(
        tester,
        find.widgetWithText(SwitchListTile, 'Auto-Deselect'),
      );
      await closeSheet(tester);
      await dot(tester);
      await tester.pumpAndSettle();
      expect(canvas(tester).elements, isEmpty);
      expect(canvas(tester).tool, NotebookTool.pen);
      await tapControl(tester, find.byKey(const ValueKey('editor_undo')));
      expect(canvas(tester).elements, hasLength(1));
      await pickTool(tester, NotebookTool.eraser);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_action_eraser_advanced')),
      );
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_clear_page')),
      );
      await tapControl(tester, find.text('Cancel'));
      expect(canvas(tester).elements, hasLength(1));
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_action_eraser_advanced')),
      );
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_clear_page')),
      );
      await tapControl(tester, find.text('Clear'));
      expect(canvas(tester).elements, isEmpty);
      await tapControl(tester, find.byKey(const ValueKey('editor_undo')));
      expect(canvas(tester).elements, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'inline text formatting, fonts and box style persist as one undoable edit',
    (tester) async {
      await pumpEditor(tester);
      await pickTool(tester, NotebookTool.text);
      await dot(tester);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('notebook_inline_text')),
        'A bright idea\nTry something new',
      );
      await tapControl(tester, find.byTooltip('Bold'));
      await tapControl(tester, find.byTooltip('Bulleted list'));
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_action_text_font')),
      );
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_font_Classic')),
      );
      await closeSheet(tester);
      final oldSize = (canvas(tester).elements.single as TextElement).fontSize;
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_text_size')),
      );
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_font_larger')),
      );
      await closeSheet(tester);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_action_text_box')),
      );
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_text_box_#FFDDD2')),
      );
      await capturePreview(tester, 'notebook-text-box-style');
      await closeSheet(tester);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_text_color')),
      );
      await tapControl(tester, find.text('Custom'));
      await tester.enterText(
        find.byKey(const ValueKey('notebook_custom_color')),
        '345CAE',
      );
      await closeSheet(tester);
      await tapControl(tester, find.text('Save'));
      await capturePreview(tester, 'notebook-styled-text');
      var text = canvas(tester).elements.single as TextElement;
      expect(text.fontFamily, 'serif');
      expect(text.fontSize, oldSize + 1);
      expect(text.bold, isTrue);
      expect(text.listStyle, 'bulleted');
      expect(text.color, '#345CAE');
      expect(text.boxStyle.background, '#FFDDD2');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(
        repository.snapshot.pages.first.elements.single.toJson(),
        text.toJson(),
      );
      await tapControl(tester, find.byKey(const ValueKey('editor_undo')));
      expect(canvas(tester).elements, isEmpty);
      await tapControl(tester, find.byKey(const ValueKey('editor_redo')));
      expect((canvas(tester).elements.single as TextElement).bold, isTrue);
      await dot(tester);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('notebook_inline_text')),
        'Discard this replacement',
      );
      await tapControl(tester, find.text('Cancel'));
      expect(
        (canvas(tester).elements.single as TextElement).text,
        'A bright idea\nTry something new',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'drawn shapes support stroke, fill, resize, rotation, duplicate and undo',
    (tester) async {
      await pumpEditor(tester);
      await pickTool(tester, NotebookTool.shape);
      final finder = find.byKey(const ValueKey('notebook_page_canvas_page-0'));
      var origin = tester.getTopLeft(finder);
      await tester.dragFrom(
        origin + const Offset(80, 100),
        const Offset(170, 100),
      );
      await tester.pumpAndSettle();
      var shape = canvas(tester).elements.single as ShapeElement;
      expect(shape.width, closeTo(170 / 400, .01));
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_action_shape_stroke')),
      );
      await tapControl(tester, find.text('dashed'));
      await tapControl(tester, find.widgetWithText(SwitchListTile, 'Rounded'));
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_arrow_end_open')),
      );
      await capturePreview(tester, 'notebook-shape-stroke');
      await closeSheet(tester);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_action_shape_color')),
      );
      await tapControl(
        tester,
        find.widgetWithText(SwitchListTile, 'Fill Color'),
      );
      await capturePreview(tester, 'notebook-shape-color');
      await closeSheet(tester);
      shape = canvas(tester).elements.single as ShapeElement;
      expect(shape.shapeStyle.pattern, 'dashed');
      expect(shape.shapeStyle.rounded, isTrue);
      expect(shape.shapeStyle.endArrow, 'open');
      expect(shape.fillColor, isNotNull);
      origin = tester.getTopLeft(finder);
      final size = tester.getSize(finder);
      await tester.dragFrom(
        origin +
            Offset(
              (shape.x + shape.width) * size.width,
              (shape.y + shape.height) * size.height,
            ),
        const Offset(35, 25),
      );
      await tester.pumpAndSettle();
      expect(
        (canvas(tester).elements.single as ShapeElement).width,
        greaterThan(shape.width),
      );
      await tapControl(tester, find.byTooltip('Rotate 15°'));
      shape = canvas(tester).elements.single as ShapeElement;
      expect(shape.rotation, closeTo(.261799, 1e-5));
      await capturePreview(tester, 'notebook-shape-selection');
      await tapControl(tester, find.byTooltip('Duplicate'));
      expect(canvas(tester).elements, hasLength(2));
      expect(canvas(tester).elements.map((e) => e.id).toSet(), hasLength(2));
      await tapControl(tester, find.byTooltip('Delete selected'));
      expect(canvas(tester).elements, hasLength(1));
      await tapControl(tester, find.byKey(const ValueKey('editor_undo')));
      expect(canvas(tester).elements, hasLength(2));
      expect(
        repository.snapshot.pages.first.elements.last.toJson(),
        canvas(tester).elements.last.toJson(),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ruler remains available across tool changes and elements and laser work',
    (tester) async {
      await pumpEditor(tester);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_all_tools')),
      );
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_ruler_accessory')),
      );
      expect(find.byKey(const ValueKey('notebook_ruler_move')), findsOneWidget);
      await pickTool(tester, NotebookTool.shape);
      await pickTool(tester, NotebookTool.pen);
      expect(find.byKey(const ValueKey('notebook_ruler_move')), findsOneWidget);
      final before = canvas(tester).ruler!.value.center;
      await tester.drag(
        find.byKey(const ValueKey('notebook_ruler_move')),
        const Offset(0, 55),
      );
      await tester.pumpAndSettle();
      expect(canvas(tester).ruler!.value.center.dy, greaterThan(before.dy));
      await capturePreview(tester, 'notebook-ruler');
      await pickTool(tester, NotebookTool.element);
      await tapControl(
        tester,
        find.byKey(const ValueKey('notebook_element_star')),
      );
      expect((canvas(tester).elements.single as ShapeElement).isStamp, isTrue);
      await pickTool(tester, NotebookTool.laser);
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('notebook_page_canvas_page-0')),
      );
      await tester.dragFrom(
        origin + const Offset(60, 80),
        const Offset(150, 35),
      );
      await tester.pump();
      expect(canvas(tester).elements, hasLength(1));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(canvas(tester).elements, hasLength(1));
      await tapControl(tester, find.byKey(const ValueKey('editor_undo')));
      expect(
        canvas(tester).elements,
        isEmpty,
        reason: 'Laser and ruler do not create undo entries',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('inline typing remains usable above a keyboard on a small phone', (
    tester,
  ) async {
    await pumpEditor(tester, size: const Size(320, 568), textScale: 1.3);
    await pickTool(tester, NotebookTool.text);
    await dot(tester);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('notebook_inline_text')),
      'Write with room to think',
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Save')).bottom, lessThanOrEqualTo(328));
    expect(tester.takeException(), isNull);
    final editable =
        tester
            .state<EditableTextState>(find.byType(EditableText))
            .renderEditable;
    expect(
      editable.offset.pixels,
      lessThanOrEqualTo(1),
      reason:
          'A short text box must fit all lines without scrolling inside the field.',
    );
    await capturePreview(tester, 'notebook-text-keyboard');
    await tapControl(tester, find.text('Save'));
    expect(
      (canvas(tester).elements.single as TextElement).text,
      'Write with room to think',
    );
  });

  testWidgets('editor remains usable on a narrow screen with larger text', (
    tester,
  ) async {
    await pumpEditor(tester, size: const Size(320, 568), textScale: 1.4);
    expect(tester.takeException(), isNull);
    await openViewControls(tester);
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    expect(documentView(tester).scale, 1.25);
    await tester.tap(find.byTooltip('Reset zoom'));
    await tester.pumpAndSettle();
    await closeSheet(tester);
    await tester.tap(find.byKey(const ValueKey('notebook_all_tools')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('notebook_pick_shape')),
    );
    await tester.tap(find.byKey(const ValueKey('notebook_pick_shape')));
    await tester.pumpAndSettle();
    expect(canvas(tester).tool, NotebookTool.shape);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'notebooks open read-only and navigation opens Pages, AI and annotation tools',
    (tester) async {
      await pumpEditor(tester, sample: true, readOnly: true);
      expect(canvas(tester).readOnly, isTrue);
      expect(
        find.byKey(const ValueKey('notebook_annotation_toolbar')),
        findsNothing,
      );
      await dot(tester);
      expect(canvas(tester).elements, hasLength(3));
      await capturePreview(tester, 'notebook-read-only');
      await tester.tap(find.byTooltip('Summarize Notes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Generate Study Notes'), findsOneWidget);
      Navigator.of(tester.element(find.text('Generate Study Notes'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notebook_read_only')));
      await tester.pumpAndSettle();
      expect(canvas(tester).readOnly, isFalse);
      expect(
        find.byKey(const ValueKey('notebook_annotation_toolbar')),
        findsOneWidget,
      );
      await capturePreview(tester, 'notebook-annotation');
      await tester.tap(find.byKey(const ValueKey('notebook_all_tools')));
      await tester.pumpAndSettle();
      expect(find.text('Text'), findsOneWidget);
      expect(find.text('Images'), findsOneWidget);
      await capturePreview(tester, 'notebook-tools');
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back to Read Only'));
      await tester.pumpAndSettle();
      expect(canvas(tester).readOnly, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pen settings, width, patterns and colors reach saved ink and survive switching tools',
    (tester) async {
      await pumpEditor(tester, sample: true);
      await tester.tap(
        find.byKey(const ValueKey('notebook_tool_settings_pen')),
      );
      await tester.pumpAndSettle();
      await capturePreview(tester, 'notebook-fountain-settings');
      for (final pen in NotebookPenStyle.values) {
        await tester.tap(find.byKey(ValueKey('notebook_pen_${pen.name}')));
        await tester.pumpAndSettle();
        expect(canvas(tester).inkStyle.pen, pen);
      }
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('notebook_stroke_settings')),
      );
      await tester.tap(find.byKey(const ValueKey('notebook_stroke_settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notebook_width_preset_2')));
      await tester.tap(find.text('Dashed'));
      await tester.pumpAndSettle();
      await capturePreview(tester, 'notebook-stroke-settings');
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('notebook_color_button')),
      );
      await tester.tap(find.byKey(const ValueKey('notebook_color_button')));
      await tester.pumpAndSettle();
      await capturePreview(tester, 'notebook-color-settings');
      await tester.tap(find.byKey(const ValueKey('notebook_color_F44336')));
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('notebook_custom_color')),
        '1256AB',
      );
      tester.testTextInput.hide();
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
      await tester.pumpAndSettle();
      await dot(tester);
      await tester.pumpAndSettle();
      final stroke = canvas(tester).elements.last as StrokeElement;
      expect(stroke.inkStyle.pen, NotebookPenStyle.brush);
      expect(stroke.inkStyle.pattern, NotebookStrokePattern.dashed);
      expect(stroke.width, 6);
      expect(stroke.color, '#1256AB');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(
        (repository.snapshot.pages.first.elements.last as StrokeElement)
            .inkStyle
            .pen,
        NotebookPenStyle.brush,
      );
      await tester.tap(find.byKey(const ValueKey('notebook_tool_pencil')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notebook_tool_pen')));
      await tester.pumpAndSettle();
      expect(canvas(tester).strokeWidth, 6);
      expect(canvas(tester).color.toARGB32(), 0xFF1256AB);
      await tester.tap(find.byKey(const ValueKey('notebook_color_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notebook_color_1256AB')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('notebook_color_F44336')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pencil and highlighter sheets control their own drawing aids', (
    tester,
  ) async {
    await pumpEditor(tester, sample: true);
    await tester.tap(
      find.byKey(const ValueKey('notebook_tool_settings_pencil')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Draw and Hold'));
    await tester.pumpAndSettle();
    expect(canvas(tester).drawAndHold, isTrue);
    await capturePreview(tester, 'notebook-pencil-settings');
    await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('notebook_tool_settings_highlighter')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Draw in Straight Line'));
    await tester.tap(find.text('Reduce Latency'));
    await tester.pumpAndSettle();
    expect(canvas(tester).straightHighlighter, isTrue);
    expect(canvas(tester).reduceLatency, isFalse);
    expect(canvas(tester).drawAndHold, isFalse);
    await capturePreview(tester, 'notebook-highlighter-settings');
    await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
    await tester.pumpAndSettle();
    final origin = tester.getTopLeft(
      find.byKey(const ValueKey('notebook_page_canvas_page-0')),
    );
    final gesture = await tester.startGesture(origin + const Offset(30, 150));
    await gesture.moveBy(const Offset(30, 20));
    await gesture.moveBy(const Offset(50, -10));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      (canvas(tester).elements.last as StrokeElement).points,
      hasLength(2),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('page history and zoom survive navigating away and back', (
    tester,
  ) async {
    await pumpEditor(tester);
    await dot(tester);
    documentView(tester).zoomTo(2);
    await tester.pumpAndSettle();
    await openViewControls(tester);
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 3'), findsOneWidget);
    expect(documentView(tester).scale, 2);
    expect(canvas(tester, 1).viewportScale, 2);
    await closeSheet(tester);
    final contact = tester.getCenter(
      find.byKey(const ValueKey('notebook_edge_to_edge_canvas')),
    );
    final pageBox = tester.renderObject<RenderBox>(
      find.byKey(const ValueKey('notebook_page_canvas_page-1')),
    );
    final pagePoint = pageBox.globalToLocal(contact);
    await tester.tapAt(contact);
    await tester.pump();
    final mark = canvas(tester, 1).elements.single as StrokeElement;
    expect(
      mark.points.single.x,
      closeTo(pagePoint.dx / pageBox.size.width, .001),
    );
    expect(
      mark.points.single.y,
      closeTo(pagePoint.dy / pageBox.size.height, .001),
    );
    await openViewControls(tester);
    await tester.tap(find.byTooltip('Previous page'));
    await tester.pumpAndSettle();
    await closeSheet(tester);
    expect(canvas(tester).elements, hasLength(1));
    expect(documentView(tester).scale, 2);
    await tester.tap(find.byKey(const ValueKey('editor_undo')));
    await tester.pumpAndSettle();
    expect(canvas(tester).elements, isEmpty);
    expect(repository.snapshot.pages[1].elements, hasLength(1));
  });

  testWidgets('a pinch across neighboring pages leaves neither page marked', (
    tester,
  ) async {
    await pumpEditor(tester);
    await pickTool(tester, NotebookTool.select);
    await tester.pumpAndSettle();
    final firstTop = tester.getTopLeft(
      find.byKey(const ValueKey('notebook_page_canvas_page-0')),
    );
    await tester.dragFrom(
      firstTop + const Offset(200, 300),
      const Offset(0, -180),
    );
    await tester.pumpAndSettle();
    await pickTool(tester, NotebookTool.pen);
    final secondTop = tester.getTopLeft(
      find.byKey(const ValueKey('notebook_page_canvas_page-1')),
    );
    final first = await tester.startGesture(
      Offset(120, secondTop.dy - 100),
      pointer: 1,
    );
    final second = await tester.startGesture(
      Offset(280, secondTop.dy + 5),
      pointer: 2,
    );
    await first.moveBy(const Offset(-50, -30));
    await second.moveBy(const Offset(40, 0));
    await second.up();
    await first.up();
    await tester.pumpAndSettle();
    expect(canvas(tester).elements, isEmpty);
    expect(canvas(tester, 1).elements, isEmpty);
    expect(documentView(tester).scale, greaterThan(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('one undo restores an entire eraser sweep', (tester) async {
    await pumpEditor(tester);
    final origin = tester.getTopLeft(
      find.byKey(const ValueKey('notebook_page_canvas_page-0')),
    );
    await tester.tapAt(origin + const Offset(80, 100));
    await tester.pump();
    await tester.tapAt(origin + const Offset(160, 100));
    await tester.pump();
    await pickTool(tester, NotebookTool.eraser);
    await tester.pumpAndSettle();
    await tester.dragFrom(origin + const Offset(60, 100), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(canvas(tester).elements, isEmpty);
    await tester.tap(find.byKey(const ValueKey('editor_undo')));
    await tester.pumpAndSettle();
    expect(canvas(tester).elements, hasLength(2));
  });

  testWidgets(
    'partial erasing previews a gap, saves fragments, and supports undo and redo',
    (tester) async {
      await pumpEditor(tester);
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('notebook_page_canvas_page-0')),
      );
      await tester.dragFrom(
        origin + const Offset(40, 100),
        const Offset(280, 0),
      );
      await tester.pumpAndSettle();
      expect(canvas(tester).elements, hasLength(1));
      await pickTool(tester, NotebookTool.eraser);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        origin + const Offset(180, 100),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('notebook_eraser_cursor')),
        findsOneWidget,
      );
      await capturePreview(tester, 'notebook-partial-eraser');
      expect(
        canvas(tester).elements,
        hasLength(1),
        reason: 'Persist only when the gesture finishes',
      );
      await gesture.up();
      await tester.pumpAndSettle();
      final pieces = canvas(tester).elements.cast<StrokeElement>();
      expect(pieces, hasLength(2));
      expect(pieces.first.points.last.x, lessThan(.45));
      expect(pieces.last.points.first.x, greaterThan(.45));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(repository.snapshot.pages.first.elements, hasLength(2));
      await tester.tap(find.byKey(const ValueKey('editor_undo')));
      await tester.pumpAndSettle();
      expect(canvas(tester).elements, hasLength(1));
      await tester.tap(find.byKey(const ValueKey('editor_redo')));
      await tester.pumpAndSettle();
      expect(canvas(tester).elements, hasLength(2));
    },
  );

  testWidgets('page actions edit and delete the held page with confirmation', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.tap(find.byTooltip('Pages'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey('notebook_page_page-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete page'));
    await tester.pumpAndSettle();
    expect(find.text('Delete page 2?'), findsOneWidget);
    expect(repository.deletedPageIds, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.deletedPageIds, isEmpty);
    await tester.tap(find.byTooltip('Pages'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey('notebook_page_page-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit page'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<NotebookContinuousPages>(find.byType(NotebookContinuousPages))
          .activePageId,
      'page-1',
    );
    await tester.tap(find.byTooltip('Pages'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey('notebook_page_page-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete page'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(repository.deletedPageIds, ['page-0']);
    expect(repository.snapshot.pages.map((p) => p.id), ['page-1', 'page-2']);
  });

  testWidgets(
    'changing the held page template preserves another page and its ink',
    (tester) async {
      await pumpEditor(tester);
      await dot(tester);
      await tester.tap(find.byTooltip('Pages'));
      await tester.pumpAndSettle();
      await tester.longPress(
        find.byKey(const ValueKey('notebook_page_page-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change paper template'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dotted'));
      await tester.pumpAndSettle();
      expect(repository.templatePageIds, ['page-1']);
      expect(repository.snapshot.pages.first.elements, hasLength(1));
      expect(
        repository.snapshot.pages.first.paperTemplate,
        PaperTemplate.ruledWide,
      );
      expect(repository.snapshot.pages[1].paperTemplate, PaperTemplate.dotted);
    },
  );

  testWidgets('cancelling a new text box leaves no ghost element', (
    tester,
  ) async {
    await pumpEditor(tester);
    await pickTool(tester, NotebookTool.text);
    await tester.pumpAndSettle();
    await dot(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'An unfinished thought');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(canvas(tester).elements, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'eraser size is adjustable and canceling a partial cut preserves the line',
    (tester) async {
      await pumpEditor(tester);
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('notebook_page_canvas_page-0')),
      );
      await tester.dragFrom(
        origin + const Offset(40, 100),
        const Offset(280, 0),
      );
      await tester.pumpAndSettle();
      await pickTool(tester, NotebookTool.eraser);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notebook_eraser_size_2')));
      await tester.pumpAndSettle();
      expect(canvas(tester).eraserSize, 40);
      final first = await tester.startGesture(
        origin + const Offset(180, 100),
        pointer: 1,
      );
      await tester.pump();
      final second = await tester.startGesture(
        origin + const Offset(280, 130),
        pointer: 2,
      );
      await tester.pump();
      await second.up();
      await first.up();
      await tester.pumpAndSettle();
      expect(canvas(tester).elements, hasLength(1));
      await tester.tap(find.byKey(const ValueKey('editor_undo')));
      await tester.pumpAndSettle();
      expect(
        canvas(tester).elements,
        isEmpty,
        reason: 'Pinch cancellation creates no eraser history entry',
      );
    },
  );

  testWidgets('saving a new text box closes cleanly and supports undo', (
    tester,
  ) async {
    await pumpEditor(tester);
    await pickTool(tester, NotebookTool.text);
    await tester.pumpAndSettle();
    await dot(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Keep this thought');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      (canvas(tester).elements.single as TextElement).text,
      'Keep this thought',
    );
    await tester.tap(find.byKey(const ValueKey('editor_undo')));
    await tester.pumpAndSettle();
    expect(canvas(tester).elements, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'failed save keeps edits and blocks leaving until retry succeeds',
    (tester) async {
      await pumpEditor(tester);
      repository.fail = true;
      await dot(tester);
      await tester.tap(find.byKey(const ValueKey('editor_back')));
      await tester.pumpAndSettle();
      expect(find.text('Retry save'), findsOneWidget);
      expect(canvas(tester).elements, hasLength(1));
      repository.fail = false;
      await tester.tap(find.text('Retry save'));
      await tester.pumpAndSettle();
      expect(find.text('Retry save'), findsNothing);
      expect(find.text('Saved on device'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('editor_back')));
      await tester.pumpAndSettle();
      expect(find.text('Open notebook'), findsOneWidget);
      expect(repository.snapshot.pages.first.elements, hasLength(1));
    },
  );

  testWidgets('reading mode preserves paper proportions and prevents edits', (
    tester,
  ) async {
    await pumpEditor(tester, sample: true);
    final before = tester.getSize(
      find.byKey(const ValueKey('notebook_page_canvas_page-0')),
    );
    await tester.tap(find.byTooltip('Reading mode'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('notebook_page_canvas_page-0'))),
      before,
    );
    await dot(tester);
    expect(canvas(tester).elements, hasLength(3));
    await tester.tap(find.byTooltip('Resume writing'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    if (Platform.environment['NOTEBOOK_PREVIEW'] == '1') {
      await tester.runAsync(() async {
        final image = await (previewKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          'build/notebook-preview.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await tester.tap(find.byTooltip('Pages'));
      await tester.pumpAndSettle();
      await capturePreview(tester, 'notebook-pages-preview');
      await tester.longPress(
        find.byKey(const ValueKey('notebook_page_page-0')),
      );
      await tester.pumpAndSettle();
      await capturePreview(tester, 'notebook-page-actions-preview');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });
}
