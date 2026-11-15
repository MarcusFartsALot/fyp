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
    'the whole scrolled stack shrinks together and returns to its reading position',
    (tester) async {
      final navigation = NotebookPageNavigationController();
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
                  pageBuilder:
                      (_, page, _) => ColoredBox(
                        color: Colors.white,
                        key: ValueKey('content-${page.id}'),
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
      final list = tester.state<ScrollableState>(find.byType(Scrollable));
      final originalOffset = list.position.pixels;
      navigation.beginPinch(const Offset(200, 300));
      expect(navigation.updatePinch(.4), isTrue);
      await tester.pump();
      final transform =
          tester
              .widget<Transform>(
                find.byKey(const ValueKey('notebook_stack_transform')),
              )
              .transform;
      expect(transform.getMaxScaleOnAxis(), .4);
      // All three pages are present at once, and share one document transform.
      for (var i = 0; i < 3; i++) {
        final box = tester.renderObject<RenderBox>(
          find.byKey(ValueKey('content-page-$i')),
        );
        expect(box.size.height, 800);
        expect(
          MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          ).height,
          closeTo(320, .01),
        );
      }
      final gap = find.byKey(const ValueKey('notebook_page_gap_1'));
      expect(
        find.descendant(of: gap, matching: find.byType(Divider)),
        findsNothing,
      );
      expect(tester.getSize(gap).height, 16);
      navigation.endPinch();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final midway =
          tester
              .widget<Transform>(
                find.byKey(const ValueKey('notebook_stack_transform')),
              )
              .transform
              .getMaxScaleOnAxis();
      expect(midway, greaterThan(.4));
      expect(midway, lessThan(1));
      // A new pinch can interrupt the return without jumping to 100%.
      final resumed = navigation.beginPinch(const Offset(200, 300));
      expect(resumed, closeTo(midway, .001));
      navigation.updatePinch(resumed! * .9);
      await tester.pump();
      navigation.endPinch();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Transform>(
              find.byKey(const ValueKey('notebook_stack_transform')),
            )
            .transform
            .getMaxScaleOnAxis(),
        1,
      );
      expect(list.position.pixels, closeTo(originalOffset, .01));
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
    'magnification and panning apply to every page and persist across page changes',
    (tester) async {
      final navigation = NotebookPageNavigationController();
      final pages = List.generate(
        3,
        (i) => NotebookPage.paper(
          id: 'zoom-$i',
          notebookId: 'book',
          pageNumber: i + 1,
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
                  activePageId: 'zoom-1',
                  navigationController: navigation,
                  pageAspectRatio: (_) => 1.6,
                  pageBuilder:
                      (_, page, _) => ColoredBox(
                        key: ValueKey('surface-${page.id}'),
                        color: Colors.white,
                      ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(navigation.beginPinch(const Offset(200, 300)), 1);
      expect(navigation.updatePinch(2, const Offset(220, 280)), isTrue);
      await tester.pumpAndSettle();
      final firstBox = tester.renderObject<RenderBox>(
        find.byKey(const ValueKey('surface-zoom-0')),
      );
      final secondBox = tester.renderObject<RenderBox>(
        find.byKey(const ValueKey('surface-zoom-1')),
      );
      expect(
        MatrixUtils.transformRect(
          firstBox.getTransformTo(null),
          Offset.zero & firstBox.size,
        ).width,
        800,
      );
      expect(
        MatrixUtils.transformRect(
          secondBox.getTransformTo(null),
          Offset.zero & secondBox.size,
        ).width,
        800,
      );
      // The same document point stays under the moving pinch midpoint.
      expect(
        (firstBox.localToGlobal(const Offset(200, 300)) -
                const Offset(220, 280))
            .distance,
        lessThan(.01),
      );
      final gapBox = tester.renderObject<RenderBox>(
        find.byKey(const ValueKey('notebook_page_gap_0')),
      );
      expect(
        MatrixUtils.transformRect(
          gapBox.getTransformTo(null),
          Offset.zero & gapBox.size,
        ).height,
        32,
      );
      navigation.endPinch();
      await tester.pumpAndSettle();
      expect(navigation.scale, 2);
      final beforePan = secondBox.localToGlobal(Offset.zero);
      navigation.dragBy(const Offset(-60, -80));
      navigation.endDrag(0);
      await tester.pumpAndSettle();
      expect(
        (secondBox.localToGlobal(Offset.zero) -
                beforePan -
                const Offset(-60, -80))
            .distance,
        lessThan(.01),
      );
      navigation.jumpToPage('zoom-2');
      await tester.pumpAndSettle();
      expect(navigation.scale, 2);
      final lastBox = tester.renderObject<RenderBox>(
        find.byKey(const ValueKey('surface-zoom-2')),
      );
      expect(lastBox.localToGlobal(Offset.zero).dy, closeTo(0, .01));
      expect(
        MatrixUtils.transformRect(
          lastBox.getTransformTo(null),
          Offset.zero & lastBox.size,
        ).width,
        800,
      );
      navigation.zoomTo(1);
      await tester.pumpAndSettle();
      expect(navigation.scale, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'QuickNote pinch shows neighboring pages and automatically rebounds on release',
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
        pages: [
          ...pages,
          for (var i = 1; i <= 2; i++)
            NotebookPage.paper(
              id: 'extra-$i',
              notebookId: page.id,
              pageNumber: i + 1,
              paperTemplate:
                  i == 1 ? PaperTemplate.squared : PaperTemplate.ruledNarrow,
              now: now,
            ),
        ],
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
      final canvas = find.byKey(const ValueKey('notebook_page_canvas_id-0'));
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
      final rendered = tester.widget<NotebookCanvas>(canvas);
      final scale =
          tester
              .widget<Transform>(
                find.byKey(const ValueKey('notebook_stack_transform')),
              )
              .transform
              .getMaxScaleOnAxis();
      expect(rendered.viewportScale, closeTo(scale, .001));
      expect(scale, closeTo(120 / 270, .001));
      final paper = tester.getRect(
        find.byKey(const ValueKey('notebook_continuous_page_id-0')),
      );
      final viewport = tester.getRect(
        find.byKey(const ValueKey('notebook_workspace_background')),
      );
      expect(paper.height, closeTo(before.height * scale, .1));
      expect(
        find.byKey(const ValueKey('notebook_page_canvas_extra-1')),
        findsOneWidget,
      );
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
      await b.up();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        tester
            .widget<Transform>(
              find.byKey(const ValueKey('notebook_stack_transform')),
            )
            .transform
            .getMaxScaleOnAxis(),
        closeTo(scale, .001),
      );
      await a.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester
            .widget<Transform>(
              find.byKey(const ValueKey('notebook_stack_transform')),
            )
            .transform
            .getMaxScaleOnAxis(),
        inExclusiveRange(scale, 1),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Transform>(
              find.byKey(const ValueKey('notebook_stack_transform')),
            )
            .transform
            .getMaxScaleOnAxis(),
        1,
      );
      expect(rendered.elements, pages.single.elements);
      if (preview) {
        final navigation =
            tester
                .widget<NotebookContinuousPages>(
                  find.byType(NotebookContinuousPages),
                )
                .navigationController!;
        navigation.zoomTo(1.6);
        await tester.pumpAndSettle();
        navigation.scrollBy(200);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final image = await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/notebook-document-zoom.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      expect(tester.takeException(), isNull);
    },
  );
}
