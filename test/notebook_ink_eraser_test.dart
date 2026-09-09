import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_ink_style.dart';
import 'package:jm_notes/services/notebook_ink_eraser.dart';

void main() {
  var sequence = 0;
  StrokeElement line({
    List<NotebookPoint>? points,
    NotebookTool tool = NotebookTool.pen,
  }) => StrokeElement(
    id: 'ink',
    tool: tool,
    color: '#1565C0',
    width: 4,
    opacity: .7,
    zIndex: 8,
    inkStyle: const NotebookInkStyle(
      pen: NotebookPenStyle.brush,
      pressureSensitivity: .8,
      pattern: NotebookStrokePattern.dashed,
    ),
    points:
        points ??
        const [
          NotebookPoint(x: .1, y: .5, pressure: .2),
          NotebookPoint(x: .9, y: .5, pressure: 1),
        ],
  );
  List<NotebookElement> erase(
    List<NotebookElement> elements, {
    Offset from = const Offset(200, 300),
    Offset? to,
    double radius = 10,
    Size size = const Size(400, 600),
    double strokeScale = 1,
  }) => eraseNotebookInk(
    elements,
    canvasSize: size,
    from: from,
    to: to ?? from,
    radius: radius,
    strokeScale: strokeScale,
    createId: () => 'fragment-${sequence++}',
  );

  test('a center cut preserves two straight pieces and their style', () {
    final original = line();
    final pieces = erase([original]).cast<StrokeElement>();
    expect(pieces, hasLength(2));
    expect(pieces.first.points.first, same(original.points.first));
    expect(pieces.first.points.last.x, closeTo(.47, 1e-9));
    expect(pieces.last.points.first.x, closeTo(.53, 1e-9));
    expect(pieces.last.points.last, same(original.points.last));
    expect(pieces.first.id, original.id);
    expect(pieces.last.id, isNot(original.id));
    for (final piece in pieces) {
      expect(piece.color, original.color);
      expect(piece.width, original.width);
      expect(piece.opacity, original.opacity);
      expect(piece.zIndex, original.zIndex);
      expect(piece.inkStyle.toJson(), original.inkStyle.toJson());
      expect(
        (NotebookElement.fromJson(piece.toJson()) as StrokeElement).inkStyle
            .toJson(),
        original.inkStyle.toJson(),
      );
      expect(piece.points.first.pressure, isNotNull);
    }
  });

  test(
    'one fast eraser move crossing a sparse line still cuts the intersection',
    () {
      final pieces = erase(
        [line()],
        from: const Offset(200, 100),
        to: const Offset(200, 500),
      );
      expect(pieces, hasLength(2));
      expect((pieces.first as StrokeElement).points.last.x, closeTo(.47, 1e-9));
    },
  );

  test('a sweep along the middle erases its entire length with no islands', () {
    final pieces =
        erase(
          [line()],
          from: const Offset(140, 300),
          to: const Offset(260, 300),
        ).cast<StrokeElement>();
    expect(pieces, hasLength(2));
    expect(pieces.first.points.last.x, closeTo(.32, 1e-9));
    expect(pieces.last.points.first.x, closeTo(.68, 1e-9));
  });

  test('missing the ink is an identity-preserving no-op', () {
    final elements = <NotebookElement>[line()];
    expect(erase(elements, from: const Offset(200, 200)), same(elements));
  });

  test('a cut near one endpoint shortens the line instead of deleting it', () {
    final pieces =
        erase([line()], from: const Offset(40, 300)).cast<StrokeElement>();
    expect(pieces, hasLength(1));
    expect(pieces.single.points.first.x, closeTo(.13, 1e-9));
    expect(pieces.single.points.last.x, .9);
  });

  test(
    'curved handwriting is split at every crossing without connecting the gaps',
    () {
      final original = line(
        points: const [
          NotebookPoint(x: .1, y: .3),
          NotebookPoint(x: .9, y: .3),
          NotebookPoint(x: .9, y: .7),
          NotebookPoint(x: .1, y: .7),
        ],
      );
      final pieces = erase(
        [original],
        from: const Offset(200, 100),
        to: const Offset(200, 500),
      );
      expect(pieces, hasLength(3));
      for (final piece in pieces.cast<StrokeElement>()) {
        for (final point in piece.points) {
          expect((point.x - .5).abs(), greaterThanOrEqualTo(.03 - 1e-9));
        }
      }
    },
  );

  test('all overlapping ink is cut while text and shapes are untouched', () {
    const text = TextElement(
      id: 'text',
      x: .2,
      y: .2,
      width: .4,
      height: .2,
      zIndex: 1,
      text: 'Keep',
    );
    const shape = ShapeElement(
      id: 'shape',
      x: .2,
      y: .2,
      width: .4,
      height: .2,
      zIndex: 2,
    );
    final result = erase([
      text,
      line(),
      shape,
      line(tool: NotebookTool.highlighter),
    ]);
    expect(result, hasLength(6));
    expect(result.first, same(text));
    expect(result[3], same(shape));
    expect(
      result.whereType<StrokeElement>().where(
        (s) => s.tool == NotebookTool.highlighter,
      ),
      hasLength(2),
    );
  });

  test('dots and repeated samples can be erased completely', () {
    const point = NotebookPoint(x: .5, y: .5);
    expect(
      erase([
        line(points: [point]),
      ]),
      isEmpty,
    );
    expect(
      erase([
        line(points: [point, point, point]),
      ]),
      isEmpty,
    );
  });

  test(
    'repeated cuts create independent fragments that survive JSON persistence',
    () {
      var pieces = erase([line()], from: const Offset(140, 300));
      pieces = erase(pieces, from: const Offset(260, 300));
      expect(pieces, hasLength(3));
      expect(pieces.map((p) => p.id).toSet(), hasLength(3));
      final restored =
          pieces
              .map((p) => NotebookElement.fromJson(p.toJson()))
              .cast<StrokeElement>()
              .toList();
      expect(restored.map((p) => p.points.length), [2, 2, 2]);
      expect(restored.first.points.first.x, .1);
      expect(restored.last.points.last.x, .9);
    },
  );

  test('paper scaling preserves the same normalized cut', () {
    final small = erase([line()]).cast<StrokeElement>();
    final large =
        erase(
          [line()],
          size: const Size(800, 1200),
          from: const Offset(400, 600),
          radius: 20,
          strokeScale: 2,
        ).cast<StrokeElement>();
    expect(large.first.points.last.x, closeTo(small.first.points.last.x, 1e-9));
  });
}
