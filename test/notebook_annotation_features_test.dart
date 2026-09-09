import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_annotation_options.dart';
import 'package:jm_notes/services/notebook_ink_eraser.dart';
import 'package:jm_notes/widgets/notebook/notebook_canvas.dart';
import 'package:jm_notes/widgets/notebook/notebook_ruler.dart';
import 'package:jm_notes/widgets/notebook/notebook_text_editor.dart';

void main() {
  const shape = ShapeElement(
    id: 'shape',
    shape: 'curve',
    x: .1,
    y: .1,
    width: .5,
    height: .3,
    zIndex: 1,
    rotation: .3,
    strokeColor: '#234567',
    fillColor: '#ABCDEF',
    flipX: true,
    shapeStyle: NotebookShapeStyle(
      pattern: 'dashed',
      rounded: true,
      startArrow: 'open',
      endArrow: 'filled',
      fillOpacity: .6,
    ),
  );
  test('text and shape formatting round-trip through saved document JSON', () {
    const text = TextElement(
      id: 'text',
      x: .1,
      y: .2,
      width: .4,
      height: .2,
      zIndex: 2,
      text: 'First\nSecond',
      fontFamily: 'monospace',
      fontSize: 23,
      bold: true,
      italic: true,
      underline: true,
      strikethrough: true,
      alignment: 'right',
      listStyle: 'numbered',
      locked: true,
      rotation: .5,
      boxStyle: NotebookTextBoxStyle(
        background: '#FFDDD2',
        borderColor: '#123456',
        borderWidth: 2,
        cornerRadius: 8,
        padding: 10,
        opacity: .8,
      ),
    );
    for (final item in <NotebookElement>[text, shape]) {
      expect(NotebookElement.fromJson(item.toJson()).toJson(), item.toJson());
    }
    final restored = NotebookElement.fromJson(text.toJson()) as TextElement;
    expect(notebookDisplayText(restored), '1. First\n2. Second');
    expect(restored.copyWith(fontFamily: 'serif').fontFamily, 'serif');
  });
  test(
    'legacy annotations keep solid opaque fill and simple text defaults',
    () {
      final json =
          shape.toJson()
            ..remove('shapeStyle')
            ..remove('flipX');
      final restored = NotebookElement.fromJson(json) as ShapeElement;
      expect(restored.shapeStyle.fillOpacity, 1);
      expect(restored.shapeStyle.pattern, 'solid');
      expect(restored.flipX, isFalse);
      final text =
          NotebookElement.fromJson({
                'id': 'old',
                'type': 'text',
                'text': 'Original',
              })
              as TextElement;
      expect(text.boxStyle.background, isNull);
      expect(text.listStyle, 'none');
      expect(text.locked, isFalse);
    },
  );
  test(
    'eraser filters protect excluded ink and stroke mode removes only hit strokes',
    () {
      StrokeElement stroke(NotebookTool tool) => StrokeElement(
        id: tool.name,
        tool: tool,
        color: '#000000',
        width: 2,
        opacity: 1,
        zIndex: 0,
        points: const [
          NotebookPoint(x: .1, y: .5),
          NotebookPoint(x: .9, y: .5),
        ],
      );
      final elements = [
        stroke(NotebookTool.pen),
        stroke(NotebookTool.pencil),
        stroke(NotebookTool.highlighter),
      ];
      var serial = 0;
      List<NotebookElement> erase(NotebookEraserMode mode) => eraseNotebookInk(
        elements,
        canvasSize: const Size(400, 500),
        from: const Offset(200, 200),
        to: const Offset(200, 300),
        radius: 12,
        strokeScale: 1,
        createId: () => 'part-${serial++}',
        mode: mode,
        filters: {NotebookTool.pen},
      );
      final partial = erase(NotebookEraserMode.standard);
      expect(
        partial.whereType<StrokeElement>().where(
          (e) => e.tool == NotebookTool.pen,
        ),
        hasLength(2),
      );
      expect(partial.contains(elements[1]), isTrue);
      expect(partial.contains(elements[2]), isTrue);
      final whole = erase(NotebookEraserMode.stroke);
      expect(whole, [elements[1], elements[2]]);
    },
  );
  test(
    'rotated ruler projects to either edge and leaves distant writing free',
    () {
      const size = Size(400, 500), ruler = NotebookRuler(angle: math.pi / 4);
      final center = ruler.centerIn(size);
      for (final side in [-1.0, 1.0]) {
        final guide =
            ruler.guideFor(
              center + ruler.normal * 32 * side,
              size,
              inkWidth: 4,
            )!;
        final projected = guide.project(center + const Offset(120, 67));
        final distance =
            (projected - center).dx * ruler.normal.dx +
            (projected - center).dy * ruler.normal.dy;
        expect(distance, closeTo(27 * side, 1e-8));
      }
      expect(ruler.guideFor(const Offset(10, 10), size), isNull);
    },
  );

  Future<void> pumpCanvas(
    WidgetTester tester, {
    NotebookTool tool = NotebookTool.pen,
    ValueNotifier<NotebookRuler>? ruler,
    List<StrokeElement>? strokes,
    List<ShapeElement>? shapes,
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
                elements: const [],
                tool: tool,
                color: Colors.black,
                strokeWidth: 5,
                selectedElementId: null,
                ruler: ruler,
                shapeTemplate: shape,
                onStrokeCompleted: (s) => strokes?.add(s),
                onShapeCompleted: (s) => shapes?.add(s),
                onInkErased: (_) {},
                onCanvasTap: (_) {},
                onSelectElement: (_) {},
                onEditText: (_) {},
                onInteractionStart: () {},
                onInteractionEnd: () {},
                onMoveElement: (_, __) {},
                onResizeElement: (_, __) {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('ruler straightens a wobbly stroke while remaining temporary', (
    tester,
  ) async {
    final ruler = ValueNotifier(const NotebookRuler());
    addTearDown(ruler.dispose);
    final strokes = <StrokeElement>[];
    await pumpCanvas(tester, ruler: ruler, strokes: strokes);
    final gesture = await tester.startGesture(const Offset(40, 165));
    for (final point in [
      const Offset(100, 180),
      const Offset(180, 160),
      const Offset(280, 210),
      const Offset(330, 180),
    ]) {
      await gesture.moveTo(point);
      await tester.pump();
    }
    await gesture.up();
    expect(strokes, hasLength(1));
    expect(strokes.single.points.length, greaterThan(2));
    for (final point in strokes.single.points) {
      expect(point.y, closeTo(172.5 / 500, 1e-8));
    }
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'reverse drag preserves connector direction and pinch cancels a shape draft',
    (tester) async {
      final shapes = <ShapeElement>[];
      await pumpCanvas(tester, tool: NotebookTool.shape, shapes: shapes);
      await tester.dragFrom(const Offset(320, 250), const Offset(-240, -160));
      expect(shapes, hasLength(1));
      expect(shapes.single.connectorPoints.first.x, 1);
      expect(shapes.single.connectorPoints.first.y, 1);
      expect(shapes.single.connectorPoints.last.x, 0);
      expect(shapes.single.connectorPoints.last.y, 0);
      expect(shapes.single.shapeStyle.endArrow, 'filled');
      expect(shapes.single.width, closeTo(.6, 1e-6));
      final a = await tester.startGesture(const Offset(50, 50), pointer: 2);
      await a.moveTo(const Offset(120, 100));
      final b = await tester.startGesture(const Offset(220, 160), pointer: 3);
      await a.moveBy(const Offset(-10, 0));
      await b.moveBy(const Offset(20, 0));
      await b.up();
      await a.up();
      await tester.pumpAndSettle();
      expect(shapes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'list markers update live without entering saved text or losing the caret',
    (tester) async {
      const initial = TextElement(
        id: 'text',
        x: 0,
        y: 0,
        width: 1,
        height: 1,
        zIndex: 1,
      );
      final text = ValueNotifier(initial);
      addTearDown(text.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<TextElement>(
              valueListenable: text,
              builder:
                  (_, value, __) => NotebookInlineTextEditor(
                    element: value,
                    scale: 1,
                    onChanged:
                        (raw) => text.value = text.value.copyWith(text: raw),
                  ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'First\nSecond');
      text.value = text.value.copyWith(listStyle: 'numbered');
      await tester.pump();
      var controller =
          tester.widget<TextField>(find.byType(TextField)).controller!;
      expect(controller.text, '1. First\n2. Second');
      expect(controller.selection.extentOffset, controller.text.length);
      await tester.enterText(find.byType(TextField), '1. First\n2. Second\n');
      await tester.pump();
      expect(controller.text, '1. First\n2. Second\n3. ');
      expect(text.value.text, 'First\nSecond\n');
      text.value = text.value.copyWith(listStyle: 'bulleted');
      await tester.pump();
      expect(controller.text, '• First\n• Second\n• ');
      text.value = text.value.copyWith(listStyle: 'none');
      await tester.pump();
      expect(controller.text, 'First\nSecond\n');
      expect(controller.selection.extentOffset, controller.text.length);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'laser is visible during pointing then fades without saving ink',
    (tester) async {
      final strokes = <StrokeElement>[];
      await pumpCanvas(tester, tool: NotebookTool.laser, strokes: strokes);
      await tester.dragFrom(const Offset(50, 80), const Offset(200, 50));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('notebook_laser_trail')),
        findsOneWidget,
      );
      expect(strokes, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byKey(const ValueKey('notebook_laser_trail')), findsNothing);
      expect(strokes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
