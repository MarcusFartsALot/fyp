import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/repositories/notebook_repository.dart';
import 'package:jm_notes/screens/pages/quicknote/quicknote_editor_screen.dart';
import 'package:jm_notes/services/quicknote_canvas.dart';
import 'package:jm_notes/widgets/notebook/notebook_canvas.dart';
import 'package:jm_notes/widgets/notebook/notebook_continuous_pages.dart';
import 'package:jm_notes/widgets/notebook/notebook_view_transform.dart';

void main() {
  test('zoom out centers the complete paper and respects limits', () {
    final view = TransformationController();
    addTearDown(view.dispose);
    const size = Size(400, 560);
    transformNotebookView(
      view,
      size,
      scale: .5,
      sceneAnchor: const Offset(150, 200),
      focalPoint: const Offset(70, 90),
    );
    expect(view.value.getMaxScaleOnAxis(), .5);
    expect(view.value.getTranslation().x, 100);
    expect(view.value.getTranslation().y, 140);
    transformNotebookView(
      view,
      size,
      scale: .01,
      compactPage: true,
      sceneAnchor: Offset.zero,
      focalPoint: Offset.zero,
    );
    expect(view.value.getMaxScaleOnAxis(), .25);
    expect(view.value.getTranslation().y, 0);
    transformNotebookView(
      view,
      size,
      scale: 9,
      sceneAnchor: Offset.zero,
      focalPoint: Offset.zero,
    );
    expect(view.value.getMaxScaleOnAxis(), 5);
  });

  testWidgets(
    'overview gestures leave no ink in the gutter and drawing uses paper coordinates',
    (tester) async {
      final view = TransformationController();
      addTearDown(view.dispose);
      final strokes = <StrokeElement>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 560,
                child: NotebookCanvas(
                  elements: const [],
                  tool: NotebookTool.pen,
                  color: Colors.black,
                  selectedElementId: null,
                  transformationController: view,
                  onStrokeCompleted: strokes.add,
                  onInkErased: (_) {},
                  onCanvasTap: (_) {},
                  onSelectElement: (_) {},
                  onEditText: (_) {},
                  onInteractionStart: () {},
                  onMoveElement: (_, _) {},
                  onResizeElement: (_, _) {},
                  onInteractionEnd: () {},
                ),
              ),
            ),
          ),
        ),
      );
      final a = await tester.startGesture(const Offset(80, 240), pointer: 1);
      final b = await tester.startGesture(const Offset(320, 240), pointer: 2);
      await a.moveTo(const Offset(140, 240));
      await b.moveTo(const Offset(260, 240));
      await b.up();
      await a.up();
      await tester.pumpAndSettle();
      expect(view.value.getMaxScaleOnAxis(), closeTo(.5, .001));
      expect(strokes, isEmpty);
      await tester.tapAt(const Offset(20, 280));
      final gutterDrag = await tester.startGesture(const Offset(20, 280));
      await gutterDrag.moveTo(const Offset(200, 280));
      await gutterDrag.up();
      await tester.pump();
      expect(strokes, isEmpty);
      await tester.tapAt(const Offset(200, 280));
      await tester.pump();
      expect(strokes, hasLength(1));
      expect(strokes.single.points.single.x, closeTo(.5, .001));
      expect(strokes.single.points.single.y, closeTo(.5, .001));
      // The canvas still receives pinch contacts starting in either side gutter.
      final c = await tester.startGesture(const Offset(50, 280), pointer: 3);
      final d = await tester.startGesture(const Offset(350, 280), pointer: 4);
      await c.moveTo(const Offset(10, 280));
      await d.moveTo(const Offset(390, 280));
      await d.up();
      await c.up();
      await tester.pump();
      expect(view.value.getMaxScaleOnAxis(), greaterThan(.5));
      expect(strokes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'zooming out a scrolled page reveals its edges and preserves page navigation',
    (tester) async {
      final navigation = NotebookPageNavigationController();
      final views = List.generate(3, (_) => TransformationController());
      for (final view in views) {
        addTearDown(view.dispose);
      }
      final pages = List.generate(
        3,
        (index) => NotebookPage.paper(
          id: 'page-$index',
          notebookId: 'book',
          pageNumber: index + 1,
          paperTemplate: PaperTemplate.ruledNarrow,
          now: DateTime.utc(2026),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 600,
                child: NotebookContinuousPages(
                  pages: pages,
                  activePageId: 'page-1',
                  navigationController: navigation,
                  pageAspectRatio: (_) => .5,
                  transformationForPage:
                      (id) => views[pages.indexWhere((p) => p.id == id)],
                  pageBuilder:
                      (_, page, _) => ColoredBox(
                        key: ValueKey('content-${page.id}'),
                        color: Colors.white,
                      ),
                ),
              ),
            ),
          ),
        ),
      );
      navigation.jumpToPage('page-1');
      await tester.pumpAndSettle();
      navigation.scrollBy(180);
      await tester.pumpAndSettle();
      final pageFinder = find.byKey(
        const ValueKey('notebook_continuous_page_page-1'),
      );
      expect(tester.getTopLeft(pageFinder).dy, -180);
      transformNotebookView(
        views[1],
        const Size(400, 800),
        scale: .5,
        sceneAnchor: const Offset(200, 400),
        focalPoint: const Offset(200, 200),
        compactPage: true,
      );
      await tester.pumpAndSettle();
      final paper = tester.getRect(pageFinder);
      expect(paper.top, 16);
      expect(paper.height, 400);
      expect(paper.bottom, lessThan(600));
      // The content retains its original coordinate system after compacting layout.
      expect(
        tester.getSize(find.byKey(const ValueKey('content-page-1'))).height,
        800,
      );
      expect(views[0].value.getMaxScaleOnAxis(), 1);
      expect(views[2].value.getMaxScaleOnAxis(), 1);
      navigation.jumpToPage('page-2');
      await tester.pumpAndSettle();

      expect(
        tester
            .getTopLeft(
              find.byKey(const ValueKey('notebook_continuous_page_page-2')),
            )
            .dy,
        closeTo(0, .01),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'QuickNote pinch reveals full paper and surrounding workspace without changing content',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final preview = Platform.environment['PINCH_PREVIEW'] == '1';
      if (preview) {
        await (FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
        await (FontLoader('Arial')
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      }
      final now = DateTime.utc(2026);
      final page = NotePage(
        id: 'quick',
        userId: 'user',
        pageType: PageType.quicknote,
        pageTitle: 'A little space to think',
        createdAt: now,
        updatedAt: now,
      );
      var id = 0;
      final pages = initialQuickNotePages(
        pageId: page.id,
        text: 'A little space to think\n\nPinch to see the whole page.',
        now: now,
        newId: () => 'id-${id++}',
      );
      final snapshot = NotebookSnapshot(
        notebook: Notebook.empty(
          page.id,
          now,
          defaultPaperTemplate: PaperTemplate.ruledNarrow,
        ),
        pages: pages,
      );
      final boundary = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notebookProvider(page).overrideWith((_) => Stream.value(snapshot)),
            notebookSyncErrorProvider.overrideWith((_) => const Stream.empty()),
          ],
          child: RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: QuickNoteEditorScreen(page: page),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final canvas = find.byType(NotebookCanvas);
      final origin = tester.getTopLeft(canvas);
      final before = tester.getSize(
        find.byKey(const ValueKey('notebook_continuous_page_id-0')),
      );
      final a = await tester.startGesture(
        origin + const Offset(60, 220),
        pointer: 1,
      );
      final b = await tester.startGesture(
        origin + const Offset(330, 220),
        pointer: 2,
      );
      for (var step = 1; step <= 5; step++) {
        await a.moveTo(origin + Offset(60 + 15.0 * step, 220));
        await tester.pump(const Duration(milliseconds: 16));
        await b.moveTo(origin + Offset(330 - 15.0 * step, 220));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await b.up();
      await a.up();
      await tester.pumpAndSettle();
      final rendered = tester.widget<NotebookCanvas>(canvas);
      final scale =
          rendered.transformationController!.value.getMaxScaleOnAxis();
      expect(scale, closeTo(120 / 270, .001));
      final paper = tester.getRect(
        find.byKey(const ValueKey('notebook_continuous_page_id-0')),
      );
      final viewport = tester.getRect(
        find.byKey(const ValueKey('notebook_workspace_background')),
      );
      expect(paper.height, closeTo(before.height * scale, .1));
      expect(paper.top, greaterThan(viewport.top));
      expect(paper.bottom, lessThan(viewport.bottom));
      expect(rendered.elements, pages.single.elements);
      if (preview) {
        await tester.runAsync(() async {
          final image = await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/notebook-pinch-out.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      expect(tester.takeException(), isNull);
    },
  );
}
