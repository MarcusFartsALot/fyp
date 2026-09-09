import 'dart:math' as math;
import 'dart:ui';

import '../data/notebook_element.dart';
import '../data/notebook_annotation_options.dart';

/// Cuts ink against a circular eraser swept from [from] to [to].
///
/// Intersections are calculated along line segments, so even a fast gesture
/// crossing a stroke with only two samples leaves an accurate gap. Surviving
/// fragments remain ordinary strokes and need no new persistence format.
/// Returns [elements] itself when nothing changed.
List<NotebookElement> eraseNotebookInk(
  List<NotebookElement> elements, {
  required Size canvasSize,
  required Offset from,
  required Offset to,
  required double radius,
  required double strokeScale,
  required String Function() createId,
  NotebookEraserMode mode = NotebookEraserMode.standard,
  Set<NotebookTool>? filters,
}) {
  if (canvasSize.isEmpty || radius <= 0 || !radius.isFinite) return elements;
  var changed = false;
  final result = <NotebookElement>[];
  for (final element in elements) {
    if (element is! StrokeElement ||
        element.points.isEmpty ||
        (filters != null && !filters.contains(element.tool))) {
      result.add(element);
      continue;
    }
    // Allow for the rounded stroke caps so the surviving ink does not extend
    // back into the erased area after the fragments are rendered.
    final cutRadius = radius + element.width * strokeScale / 2;
    final fragments = _cutStroke(
      element.points,
      canvasSize,
      from,
      to,
      cutRadius,
    );
    if (fragments == null) {
      result.add(element);
      continue;
    }
    changed = true;
    if (mode == NotebookEraserMode.stroke) continue;
    for (var index = 0; index < fragments.length; index++) {
      result.add(
        StrokeElement(
          id: index == 0 ? element.id : createId(),
          tool: element.tool,
          color: element.color,
          width: element.width,
          opacity: element.opacity,
          inkStyle: element.inkStyle,
          zIndex: element.zIndex,
          points: fragments[index],
        ),
      );
    }
  }
  return changed ? result : elements;
}

List<List<NotebookPoint>>? _cutStroke(
  List<NotebookPoint> points,
  Size size,
  Offset from,
  Offset to,
  double radius,
) {
  Offset position(NotebookPoint point) =>
      Offset(point.x * size.width, point.y * size.height);
  if (points.length == 1) {
    return _distanceToSegment(position(points.single), from, to) < radius
        ? []
        : null;
  }

  final pieces = <List<NotebookPoint>>[];
  var current = <NotebookPoint>[];
  var changed = false;
  void append(NotebookPoint point) {
    if (current.isEmpty ||
        (current.last.x - point.x).abs() > 1e-10 ||
        (current.last.y - point.y).abs() > 1e-10) {
      current.add(point);
    }
  }

  void finish() {
    if (current.isNotEmpty) pieces.add(current);
    current = [];
  }

  final eraserBounds = Rect.fromPoints(from, to).inflate(radius);
  for (var index = 1; index < points.length; index++) {
    final a = points[index - 1];
    final b = points[index];
    final start = position(a);
    final end = position(b);
    final interval =
        !eraserBounds.overlaps(Rect.fromPoints(start, end).inflate(1e-8))
            ? null
            : _insideCapsule(start, end, from, to, radius);
    if (interval == null) {
      append(a);
      append(b);
      continue;
    }
    changed = true;
    if (interval.$1 > 1e-10) {
      append(a);
      append(_interpolate(a, b, interval.$1));
    }
    finish();
    if (interval.$2 < 1 - 1e-10) {
      append(_interpolate(a, b, interval.$2));
      append(b);
    }
  }
  finish();
  return changed ? pieces : null;
}

/// A capsule is the union of two circles and the rectangle between them.
/// Its intersection with a straight segment is a single interval in [0, 1].
(double, double)? _insideCapsule(
  Offset start,
  Offset end,
  Offset from,
  Offset to,
  double radius,
) {
  final intervals = <(double, double)>[];
  final first = _insideCircle(start, end, from, radius);
  final last = _insideCircle(start, end, to, radius);
  if (first != null) intervals.add(first);
  if (last != null) intervals.add(last);
  final sweep = to - from;
  final length = sweep.distance;
  if (length > 1e-10) {
    final direction = sweep / length;
    final normal = Offset(-direction.dy, direction.dx);
    final relative = start - from;
    final delta = end - start;
    final along = _insideSlab(
      _dot(relative, direction),
      _dot(delta, direction),
      0,
      length,
    );
    final across = _insideSlab(
      _dot(relative, normal),
      _dot(delta, normal),
      -radius,
      radius,
    );
    if (along != null && across != null) {
      final low = math.max(along.$1, across.$1);
      final high = math.min(along.$2, across.$2);
      if (high - low > 1e-10) intervals.add((low, high));
    }
  }
  if (intervals.isEmpty) return null;
  return (
    intervals.map((value) => value.$1).reduce(math.min),
    intervals.map((value) => value.$2).reduce(math.max),
  );
}

(double, double)? _insideCircle(
  Offset start,
  Offset end,
  Offset center,
  double radius,
) {
  final delta = end - start;
  final relative = start - center;
  final a = delta.distanceSquared;
  if (a < 1e-16) return relative.distance < radius ? (0, 1) : null;
  final b = 2 * _dot(relative, delta);
  final c = relative.distanceSquared - radius * radius;
  final discriminant = b * b - 4 * a * c;
  if (discriminant <= 0) return null;
  final root = math.sqrt(discriminant);
  final low = math.max(0.0, (-b - root) / (2 * a));
  final high = math.min(1.0, (-b + root) / (2 * a));
  return high - low > 1e-10 ? (low, high) : null;
}

(double, double)? _insideSlab(
  double start,
  double delta,
  double min,
  double max,
) {
  if (delta.abs() < 1e-10) return start >= min && start <= max ? (0, 1) : null;
  final a = (min - start) / delta;
  final b = (max - start) / delta;
  final low = math.max(0.0, math.min(a, b));
  final high = math.min(1.0, math.max(a, b));
  return high - low > 1e-10 ? (low, high) : null;
}

NotebookPoint _interpolate(NotebookPoint a, NotebookPoint b, double t) =>
    NotebookPoint(
      x: a.x + (b.x - a.x) * t,
      y: a.y + (b.y - a.y) * t,
      pressure:
          a.pressure != null && b.pressure != null
              ? a.pressure! + (b.pressure! - a.pressure!) * t
              : a.pressure ?? b.pressure,
    );

double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

double _distanceToSegment(Offset point, Offset from, Offset to) {
  final delta = to - from;
  if (delta.distanceSquared < 1e-16) return (point - from).distance;
  final t = (_dot(point - from, delta) / delta.distanceSquared).clamp(0.0, 1.0);
  return (point - (from + delta * t)).distance;
}
