import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_annotation_options.dart';
import 'package:jm_notes/widgets/notebook/notebook_canvas.dart';
import 'package:jm_notes/widgets/notebook/notebook_connector_geometry.dart';
import 'package:jm_notes/widgets/notebook/notebook_laser_sheet.dart';
import 'package:jm_notes/widgets/notebook/notebook_mode_toolbar.dart';
import 'package:jm_notes/widgets/notebook/notebook_selection_toolbar.dart';

void main() {
  const size = Size(400, 500);
  const curve = ShapeElement(
    id: 'curve',
    shape: 'curve',
    x: .15,
    y: .2,
    width: .6,
    height: .5,
    zIndex: 1,
  );
  test(
    'legacy curves keep the original cubic and edited points survive JSON',
    () {
      final original =
          Path()
            ..moveTo(0, 0)
            ..cubicTo(240, 0, 0, 250, 240, 250);
      final oldMetric = original.computeMetrics().single;
      final metric =
          connectorPath(
            curve,
            const Rect.fromLTWH(0, 0, 240, 250),
          ).computeMetrics().single;
      expect(metric.length, oldMetric.length);
      for (var i = 0; i <= 10; i++) {
        expect(
          metric.getTangentForOffset(metric.length * i / 10)!.position,
          oldMetric.getTangentForOffset(oldMetric.length * i / 10)!.position,
        );
      }
      final points = [
        const Offset(30, 60),
        const Offset(150, 240),
        const Offset(320, 80),
      ];
      final edited = connectorFromScenePoints(curve, points, size);
      final reopened = ShapeElement.fromJson(edited.toJson());
      expect(reopened.connectorPoints, hasLength(3));
      final actual = connectorScenePoints(reopened, size);
      for (var i = 0; i < points.length; i++) {
        expect((actual[i] - points[i]).distance, lessThan(.001));
      }
    },
  );

  test('elbow corner moves retain perpendicular neighboring segments', () {
    final elbow = curve.copyWith(shape: 'elbow');
    final points = connectorScenePoints(elbow, size);
    final edited = moveConnectorAnchor(
      elbow,
      points,
      1,
      points[1] + const Offset(30, 35),
    );
    expect(edited[0].dy, edited[1].dy);
    expect(edited[1].dx, edited[2].dx);
    expect(edited[3], points[3]);
  });

  test(
    'floating controls choose the free side and stay inside the viewport',
    () {
      const viewport = Size(320, 500);
      final upper = notebookSelectionToolbarRect(
        const Rect.fromLTWH(20, 25, 100, 70),
        viewport,
      );
      final lower = notebookSelectionToolbarRect(
        const Rect.fromLTWH(180, 360, 120, 100),
        viewport,
      );
      expect(upper.top, greaterThan(95));
      expect(lower.bottom, lessThan(360));
      for (final rect in [
        upper,
        lower,
        notebookSelectionToolbarRect(
          const Rect.fromLTWH(-30, -200, 600, 900),
          viewport,
          bottomInset: 24,
        ),
      ]) {
        expect(rect.left, greaterThanOrEqualTo(8));
        expect(rect.right, lessThanOrEqualTo(312));
        expect(rect.top, greaterThanOrEqualTo(8));
        expect(rect.bottom, lessThanOrEqualTo(492));
        expect(rect.height, 48);
      }
    },
  );

  Future<void> pumpCanvas(
    WidgetTester tester, {
    required ValueNotifier<List<NotebookElement>> elements,
    ValueNotifier<NotebookLaserMode>? laser,
    NotebookTool tool = NotebookTool.select,
    String? selectedId = 'curve',
    ValueChanged<String?>? select,
    ValueChanged<ShapeElement>? complete,
  }) async {
    List<NotebookElement>? before;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: ValueListenableBuilder<List<NotebookElement>>(
                valueListenable: elements,
                builder: (context, value, _) {
                  Widget build(NotebookLaserMode mode) => NotebookCanvas(
                    elements: value,
                    tool: tool,
                    color: Colors.green,
                    selectedElementId: selectedId,
                    shapeTemplate: curve,
                    laserMode: mode,
                    onStrokeCompleted:
                        (_) => fail('This tool must not save ink'),
                    onShapeCompleted: complete,
                    onConnectorChanged: (shape) => elements.value = [shape],
                    onInkErased: (_) {},
                    onCanvasTap: (_) {},
                    onSelectElement: select ?? (_) {},
                    onEditText: (_) {},
                    onInteractionStart: () => before = List.of(elements.value),
                    onInteractionEnd: () => before = null,
                    onInteractionCancel: () {
                      if (before != null) elements.value = before!;
                      before = null;
                    },
                    onMoveElement: (_, __) {},
                    onResizeElement: (_, __) {},
                  );
                  return laser == null
                      ? build(NotebookLaserMode.dot)
                      : ValueListenableBuilder<NotebookLaserMode>(
                        valueListenable: laser,
                        builder: (_, mode, __) => build(mode),
                      );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'anchor and midpoint drags reshape a connector; pinch rolls back edits',
    (tester) async {
      final elements = ValueNotifier<List<NotebookElement>>([curve]);
      addTearDown(elements.dispose);
      await pumpCanvas(tester, elements: elements);
      final anchor = find.byKey(const ValueKey('notebook_connector_anchor_4'));
      final destination = tester.getCenter(anchor) + const Offset(-60, 35);
      final gesture = await tester.startGesture(tester.getCenter(anchor));
      await gesture.moveTo(destination);
      await tester.pump();
      await gesture.up();
      await tester.pump();
      var updated = elements.value.single as ShapeElement;
      expect(
        (connectorScenePoints(updated, size)[4] - destination).distance,
        lessThan(.01),
      );
      final count = updated.connectorPoints.length;
      final mid = find.byKey(const ValueKey('notebook_connector_mid_1'));
      await tester.dragFrom(tester.getCenter(mid), const Offset(20, -30));
      await tester.pump();
      updated = elements.value.single as ShapeElement;
      expect(updated.connectorPoints.length, count + 1);
      final saved = updated.toJson();
      final first = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey('notebook_connector_anchor_0')),
        ),
        pointer: 2,
      );
      await first.moveBy(const Offset(10, 20));
      await tester.pump();
      final second = await tester.startGesture(
        const Offset(340, 400),
        pointer: 3,
      );
      await tester.pump();
      await second.moveBy(const Offset(20, 20));
      await second.up();
      await first.up();
      await tester.pumpAndSettle();
      expect(elements.value.single.toJson(), saved);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'curved connectors follow the drawn bends and keep their direction',
    (tester) async {
      final elements = ValueNotifier<List<NotebookElement>>([]);
      addTearDown(elements.dispose);
      ShapeElement? result;
      await pumpCanvas(
        tester,
        elements: elements,
        tool: NotebookTool.shape,
        selectedId: null,
        complete: (shape) => result = shape,
      );
      const samples = [
        Offset(320, 80),
        Offset(180, 50),
        Offset(60, 160),
        Offset(190, 240),
        Offset(330, 300),
        Offset(210, 400),
        Offset(80, 350),
      ];
      final gesture = await tester.startGesture(samples.first);
      for (final point in samples.skip(1)) {
        await gesture.moveTo(point);
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
      expect(result, isNotNull);
      expect(result!.connectorPoints.length, greaterThan(4));
      final points = connectorScenePoints(result!, size);
      expect((points.first - samples.first).distance, lessThan(.01));
      expect((points.last - samples.last).distance, lessThan(.01));
      for (final sample in samples) {
        expect(points.any((point) => (point - sample).distance < 4), isTrue);
      }
    },
  );

  testWidgets(
    'connector selection hits the path instead of empty bounding-box space',
    (tester) async {
      final line = curve.copyWith(shape: 'line');
      final elements = ValueNotifier<List<NotebookElement>>([line]);
      addTearDown(elements.dispose);
      String? selected;
      await pumpCanvas(
        tester,
        elements: elements,
        selectedId: null,
        select: (id) => selected = id,
      );
      await tester.tapAt(const Offset(290, 105));
      expect(selected, isNull);
      await tester.tapAt(const Offset(180, 225));
      expect(selected, 'curve');
    },
  );

  testWidgets(
    'laser dot has no trail; line is red and fades without changing the page',
    (tester) async {
      final elements = ValueNotifier<List<NotebookElement>>([]);
      final mode = ValueNotifier(NotebookLaserMode.dot);
      addTearDown(elements.dispose);
      addTearDown(mode.dispose);
      await pumpCanvas(
        tester,
        elements: elements,
        tool: NotebookTool.laser,
        laser: mode,
        selectedId: null,
      );
      var gesture = await tester.startGesture(const Offset(30, 60));
      await gesture.moveTo(const Offset(160, 180));
      await tester.pump();
      dynamic painter =
          tester
              .widget<CustomPaint>(
                find.byKey(const ValueKey('notebook_laser_trail')),
              )
              .painter;
      expect(painter.points, hasLength(1));
      expect(painter.color, notebookLaserRed);
      await gesture.up();
      mode.value = NotebookLaserMode.line;
      await tester.pump();
      gesture = await tester.startGesture(const Offset(40, 70));
      await gesture.moveTo(const Offset(180, 230));
      await tester.pump();
      painter =
          tester
              .widget<CustomPaint>(
                find.byKey(const ValueKey('notebook_laser_trail')),
              )
              .painter;
      expect(painter.points.length, greaterThan(1));
      expect(painter.color, notebookLaserRed);
      await gesture.up();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('notebook_laser_trail')), findsNothing);
      expect(elements.value, isEmpty);
    },
  );

  testWidgets('laser sheet offers only Dot and Line and selects either mode', (
    tester,
  ) async {
    NotebookLaserMode? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotebookLaserSheet(
            mode: NotebookLaserMode.dot,
            onChanged: (value) => choice = value,
          ),
        ),
      ),
    );
    expect(find.text('Dot'), findsOneWidget);
    expect(find.text('Line'), findsOneWidget);
    expect(find.textContaining('Color'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('notebook_laser_mode_line')));
    expect(choice, NotebookLaserMode.line);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'three shapes scroll independently of fixed connectors and style controls',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotebookModeToolbar(
              tool: NotebookTool.shape,
              text: const TextElement(
                id: 'text',
                x: 0,
                y: 0,
                width: .2,
                height: .2,
                zIndex: 0,
              ),
              shape: curve,
              eraser: const NotebookEraserOptions(),
              onReadOnly: () {},
              onAction: (_) {},
              onEraserSize: (_) {},
              onShapeKind: (_) {},
            ),
          ),
        ),
      );
      final group = find.byKey(const ValueKey('notebook_scrollable_shapes'));
      final rect = tester.getRect(group);
      final tile = tester.getSize(
        find.byKey(const ValueKey('notebook_shape_rectangle')),
      );
      expect(rect.width, closeTo(tile.width * 3, .01));
      final fixed = tester.getTopLeft(
        find.byKey(const ValueKey('notebook_shape_curve')),
      );
      final style = tester.getTopLeft(
        find.byKey(const ValueKey('notebook_action_shape_stroke')),
      );
      expect(
        find.byKey(const ValueKey('notebook_shape_diamond')).hitTestable(),
        findsNothing,
      );
      await tester.drag(group, const Offset(-120, 0));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notebook_shape_diamond')).hitTestable(),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('notebook_shape_curve'))),
        fixed,
      );
      expect(
        tester.getTopLeft(
          find.byKey(const ValueKey('notebook_action_shape_stroke')),
        ),
        style,
      );
      expect(
        find.byKey(const ValueKey('notebook_shapes_divider')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
