import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_ink_style.dart';
import 'package:jm_notes/widgets/notebook/notebook_canvas.dart';
import 'package:jm_notes/widgets/notebook/notebook_ink_painter.dart';

void main() {
  late TransformationController view;
  late List<StrokeElement> strokes;
  late List<List<NotebookElement>> erased;
  late List<double> scrolls;

  setUp(() {
    view = TransformationController();
    strokes = [];
    erased = [];
    scrolls = [];
  });
  tearDown(() => view.dispose());

  Future<void> pumpCanvas(
    WidgetTester tester, {
    NotebookTool tool = NotebookTool.pen,
    List<NotebookElement> elements = const [],
    bool readOnly = false,
    NotebookInkStyle inkStyle = const NotebookInkStyle(),
    bool drawAndHold = false,
    bool straightHighlighter = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 500,
              child: NotebookCanvas(
                elements: elements,
                tool: tool,
                color: Colors.black,
                strokeWidth: 5,
                selectedElementId: null,
                transformationController: view,
                readOnly: readOnly,
                inkStyle: inkStyle,
                drawAndHold: drawAndHold,
                straightHighlighter: straightHighlighter,
                onStrokeCompleted: strokes.add,
                onInkErased: erased.add,
                onCanvasTap: (_) {},
                onSelectElement: (_) {},
                onEditText: (_) {},
                onInteractionStart: () {},
                onMoveElement: (_, __) {},
                onResizeElement: (_, __) {},
                onInteractionEnd: () {},
                onScroll: scrolls.add,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> pinch(WidgetTester tester) async {
    final first = await tester.startGesture(const Offset(100, 200), pointer: 1);
    await first.moveTo(const Offset(110, 210));
    final second = await tester.startGesture(
      const Offset(300, 200),
      pointer: 2,
    );
    await first.moveTo(const Offset(50, 200));
    await second.moveTo(const Offset(350, 200));
    await tester.pump();
    await second.up();
    await first.moveTo(const Offset(80, 220));
    await first.up();
    await tester.pump();
  }

  testWidgets('saved ink switches to a raster with a vector zoom fallback', (
    tester,
  ) async {
    const strokes = [
      StrokeElement(
        id: 'ink',
        tool: NotebookTool.pencil,
        color: '#000000',
        width: 4,
        opacity: .8,
        zIndex: 0,
        points: [NotebookPoint(x: .1, y: .1), NotebookPoint(x: .8, y: .8)],
      ),
    ];
    Future<void> showInk({required bool useRaster, bool active = true}) =>
        tester.pumpWidget(
          MaterialApp(
            home: TickerMode(
              enabled: active,
              child: Center(
                child: SizedBox(
                  width: 200,
                  height: 300,
                  child: NotebookSavedInk(
                    strokes: strokes,
                    size: const Size(200, 300),
                    useRaster: useRaster,
                  ),
                ),
              ),
            ),
          ),
        );
    await tester.runAsync(() async {
      await showInk(useRaster: true);
      for (
        var attempt = 0;
        attempt < 40 && find.byType(RawImage).evaluate().isEmpty;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pump();
    expect(find.byType(RawImage), findsOneWidget);
    final bitmap = tester.widget<RawImage>(find.byType(RawImage)).image;
    await showInk(useRaster: false);
    expect(find.byType(RawImage), findsNothing);
    await showInk(useRaster: true);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, same(bitmap));
    await showInk(useRaster: true, active: false);
    expect(find.byType(RawImage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'saved strokes share a painter until another annotation intervenes',
    (tester) async {
      StrokeElement stroke(int zIndex) => StrokeElement(
        id: 'stroke-$zIndex',
        tool: NotebookTool.pen,
        color: '#000000',
        width: 3,
        opacity: 1,
        zIndex: zIndex,
        points: const [
          NotebookPoint(x: .1, y: .1),
          NotebookPoint(x: .8, y: .8),
        ],
      );
      await pumpCanvas(
        tester,
        readOnly: true,
        elements: [
          for (var i = 0; i < 80; i++) stroke(i),
          const TextElement(
            id: 'label',
            x: .1,
            y: .1,
            width: .4,
            height: .2,
            zIndex: 80,
            text: 'Between ink layers',
          ),
          stroke(81),
        ],
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint && widget.painter is NotebookInkPainter,
        ),
        findsNWidgets(2),
      );
      expect(find.text('Between ink layers'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a tap leaves a dot using the selected width', (tester) async {
    await pumpCanvas(tester);
    await tester.tapAt(const Offset(100, 200));
    await tester.pump();
    expect(strokes, hasLength(1));
    expect(strokes.single.points, hasLength(1));
    expect(strokes.single.width, 5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stylus pressure is normalized and saved with the selected pen', (
    tester,
  ) async {
    await pumpCanvas(
      tester,
      inkStyle: const NotebookInkStyle(pen: NotebookPenStyle.brush),
    );
    await tester.sendEventToBinding(
      const PointerDownEvent(
        pointer: 7,
        position: Offset(80, 100),
        kind: PointerDeviceKind.stylus,
        buttons: kPrimaryButton,
        pressure: 3,
        pressureMin: 1,
        pressureMax: 5,
      ),
    );
    await tester.sendEventToBinding(
      const PointerMoveEvent(
        pointer: 7,
        position: Offset(180, 140),
        kind: PointerDeviceKind.stylus,
        buttons: kPrimaryButton,
        pressure: 5,
        pressureMin: 1,
        pressureMax: 5,
      ),
    );
    await tester.sendEventToBinding(
      const PointerUpEvent(
        pointer: 7,
        position: Offset(180, 140),
        kind: PointerDeviceKind.stylus,
      ),
    );
    await tester.pump();
    expect(strokes.single.points.first.pressure, .5);
    expect(strokes.single.points.last.pressure, 1);
    expect(strokes.single.inkStyle.pen, NotebookPenStyle.brush);
  });

  testWidgets(
    'pencil hold straightens a stroke and a pinch cancels the held draft',
    (tester) async {
      await pumpCanvas(tester, tool: NotebookTool.pencil, drawAndHold: true);
      final pen = await tester.startGesture(const Offset(80, 100));
      await pen.moveTo(const Offset(150, 160));
      await pen.moveTo(const Offset(230, 110));
      await tester.pump(const Duration(milliseconds: 500));
      await pen.up();
      await tester.pump();
      expect(strokes.single.points, hasLength(2));
      expect(strokes.single.points.first.x, .2);
      expect(strokes.single.points.last.x, .575);
      await pinch(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(strokes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  for (final tool in [
    NotebookTool.pen,
    NotebookTool.pencil,
    NotebookTool.highlighter,
    NotebookTool.select,
    NotebookTool.eraser,
  ]) {
    testWidgets('pinch starts at 100% with ${tool.name} and leaves no ink', (
      tester,
    ) async {
      await pumpCanvas(tester, tool: tool);
      await pinch(tester);
      expect(view.value.getMaxScaleOnAxis(), greaterThan(1.4));
      expect(strokes, isEmpty);
      expect(erased, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ink after zoom uses the paper coordinates', (tester) async {
    await pumpCanvas(tester);
    view.value =
        Matrix4.identity()
          ..setEntry(0, 0, 2)
          ..setEntry(1, 1, 2)
          ..setEntry(0, 3, -100)
          ..setEntry(1, 3, -100);
    await tester.pump();
    await tester.tapAt(const Offset(100, 200));
    expect(strokes.single.points.single.x, closeTo(.25, .001));
    expect(strokes.single.points.single.y, closeTo(.30, .001));
  });

  testWidgets('cancelled ink is discarded and the next stroke starts clean', (
    tester,
  ) async {
    await pumpCanvas(tester);
    final gesture = await tester.startGesture(const Offset(100, 100));
    await gesture.moveBy(const Offset(40, 40));
    await gesture.cancel();
    await tester.tapAt(const Offset(200, 200));
    expect(strokes, hasLength(1));
    expect(strokes.single.points, hasLength(1));
  });

  testWidgets(
    'eraser hits between sparse stroke points and commits on release',
    (tester) async {
      await pumpCanvas(
        tester,
        tool: NotebookTool.eraser,
        elements: const [
          StrokeElement(
            id: 'line',
            tool: NotebookTool.pen,
            color: '#000000',
            width: 3,
            opacity: 1,
            zIndex: 1,
            points: [NotebookPoint(x: .1, y: .4), NotebookPoint(x: .9, y: .4)],
          ),
        ],
      );
      final gesture = await tester.startGesture(const Offset(200, 200));
      expect(erased, isEmpty);
      await gesture.up();
      expect(erased, hasLength(1));
      final pieces = erased.single.cast<StrokeElement>();
      expect(pieces, hasLength(2));
      expect(pieces.first.points.first.x, .1);
      expect(pieces.first.points.last.x, lessThan(.5));
      expect(pieces.last.points.first.x, greaterThan(.5));
      expect(pieces.last.points.last.x, .9);
    },
  );

  testWidgets('pinching with the eraser does not erase the first contact', (
    tester,
  ) async {
    await pumpCanvas(
      tester,
      tool: NotebookTool.eraser,
      elements: const [
        StrokeElement(
          id: 'line',
          tool: NotebookTool.pen,
          color: '#000000',
          width: 3,
          opacity: 1,
          zIndex: 1,
          points: [NotebookPoint(x: .25, y: .4)],
        ),
      ],
    );
    await pinch(tester);
    expect(erased, isEmpty);
  });

  testWidgets('reading mode scrolls without changing ink', (tester) async {
    await pumpCanvas(tester, readOnly: true);
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -100));
    expect(strokes, isEmpty);
    expect(scrolls.fold<double>(0, (a, b) => a + b), greaterThan(50));
  });

  testWidgets('touch during stylus writing does not interrupt the pen', (
    tester,
  ) async {
    await pumpCanvas(tester);
    final pen = await tester.startGesture(
      const Offset(100, 100),
      kind: PointerDeviceKind.stylus,
      pointer: 1,
    );
    final palm = await tester.startGesture(const Offset(200, 200), pointer: 2);
    await pen.moveBy(const Offset(40, 30));
    await palm.up();
    await pen.up();
    expect(strokes, hasLength(1));
    expect(view.value.getMaxScaleOnAxis(), 1);
  });
}
