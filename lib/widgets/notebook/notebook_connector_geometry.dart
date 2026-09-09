import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../data/notebook_element.dart';

bool isNotebookConnector(String kind) =>
    const ['line', 'elbow', 'curve'].contains(kind);

List<Offset> connectorAnchors(ShapeElement shape) {
  if (shape.connectorPoints.length >= 2) {
    return shape.connectorPoints.map((p) => Offset(p.x, p.y)).toList();
  }
  if (shape.shape == 'elbow') {
    return const [Offset.zero, Offset(.5, 0), Offset(.5, 1), Offset(1, 1)];
  }
  if (shape.shape == 'curve') {
    // Sample the original cubic so opening an older notebook preserves its path.
    return List.generate(9, (i) {
      final t = i / 8, u = 1 - t;
      return Offset(3 * u * u * t + t * t * t, 3 * u * t * t + t * t * t);
    });
  }
  return const [Offset.zero, Offset(1, 1)];
}

Offset _curvePoint(List<Offset> points, int i, double t) {
  final a = points[math.max(0, i - 1)], b = points[i];
  final c = points[i + 1], d = points[math.min(points.length - 1, i + 2)];
  final c1 = b + (c - a) / 6, c2 = c - (d - b) / 6;
  final u = 1 - t;
  return b * (u * u * u) +
      c1 * (3 * u * u * t) +
      c2 * (3 * u * t * t) +
      c * (t * t * t);
}

List<Offset> connectorMidpoints(ShapeElement shape) {
  final points = connectorAnchors(shape);
  return List.generate(
    points.length - 1,
    (i) =>
        shape.shape == 'curve'
            ? _curvePoint(points, i, .5)
            : (points[i] + points[i + 1]) / 2,
  );
}

Path connectorPath(ShapeElement shape, Rect rect) {
  Offset at(Offset p) =>
      Offset(rect.left + p.dx * rect.width, rect.top + p.dy * rect.height);
  if (shape.shape == 'curve' && shape.connectorPoints.isEmpty) {
    return Path()
      ..moveTo(rect.left, rect.top)
      ..cubicTo(
        rect.right,
        rect.top,
        rect.left,
        rect.bottom,
        rect.right,
        rect.bottom,
      );
  }
  final points = connectorAnchors(shape).map(at).toList();
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (var i = 0; i < points.length - 1; i++) {
    final current = points[i], next = points[i + 1];
    if (shape.shape == 'curve') {
      final previous = points[math.max(0, i - 1)];
      final following = points[math.min(points.length - 1, i + 2)];
      final c1 = current + (next - previous) / 6;
      final c2 = next - (following - current) / 6;
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, next.dx, next.dy);
    } else if (shape.shape == 'elbow' &&
        shape.shapeStyle.rounded &&
        i + 2 < points.length) {
      final after = points[i + 2];
      final beforeBend = Offset.lerp(next, current, .12)!;
      final afterBend = Offset.lerp(next, after, .12)!;
      path.lineTo(beforeBend.dx, beforeBend.dy);
      path.quadraticBezierTo(next.dx, next.dy, afterBend.dx, afterBend.dy);
    } else {
      path.lineTo(next.dx, next.dy);
    }
  }
  return path;
}

Offset _rotate(Offset p, double angle) => Offset(
  p.dx * math.cos(angle) - p.dy * math.sin(angle),
  p.dx * math.sin(angle) + p.dy * math.cos(angle),
);

Offset connectorToScene(ShapeElement shape, Offset local, Size size) {
  final rect = Rect.fromLTWH(
    shape.x * size.width,
    shape.y * size.height,
    shape.width * size.width,
    shape.height * size.height,
  );
  final point = Offset(
    rect.left + (shape.flipX ? 1 - local.dx : local.dx) * rect.width,
    rect.top + (shape.flipY ? 1 - local.dy : local.dy) * rect.height,
  );
  return rect.center + _rotate(point - rect.center, shape.rotation);
}

List<Offset> connectorScenePoints(ShapeElement shape, Size size) =>
    connectorAnchors(
      shape,
    ).map((p) => connectorToScene(shape, p, size)).toList();

ShapeElement connectorFromScenePoints(
  ShapeElement shape,
  List<Offset> points,
  Size size,
) {
  if (points.length < 2 || size.isEmpty) return shape;
  final safe =
      points
          .map(
            (p) =>
                Offset(p.dx.clamp(0, size.width), p.dy.clamp(0, size.height)),
          )
          .toList();
  final left = safe.map((p) => p.dx).reduce(math.min),
      top = safe.map((p) => p.dy).reduce(math.min);
  final width = math.max(.001, safe.map((p) => p.dx).reduce(math.max) - left);
  final height = math.max(.001, safe.map((p) => p.dy).reduce(math.max) - top);
  return shape.copyWith(
    x: left / size.width,
    y: top / size.height,
    width: width / size.width,
    height: height / size.height,
    rotation: 0,
    flipX: false,
    flipY: false,
    connectorPoints:
        safe
            .map(
              (p) => NotebookPoint(
                x: (p.dx - left) / width,
                y: (p.dy - top) / height,
              ),
            )
            .toList(),
  );
}

/// Keeps an elbow's neighboring segments perpendicular while moving a corner.
List<Offset> moveConnectorAnchor(
  ShapeElement shape,
  List<Offset> points,
  int index,
  Offset target,
) {
  final result = List<Offset>.from(points);
  if (shape.shape == 'elbow') {
    final old = points[index];
    final delta = target - old;
    for (final neighbor in [index - 1, index + 1]) {
      if (neighbor < 0 || neighbor >= points.length) continue;
      final direction = points[neighbor] - old;
      if (direction.distance < .001) continue;
      final normal = Offset(-direction.dy, direction.dx) / direction.distance;
      result[neighbor] +=
          normal * (delta.dx * normal.dx + delta.dy * normal.dy);
    }
  }
  result[index] = target;
  return result;
}

/// Removes redundant input samples while retaining the bends the user drew.
List<Offset> simplifyConnectorPoints(List<Offset> points, double tolerance) {
  if (points.length < 3) return List.of(points);
  final start = points.first, end = points.last, line = end - start;
  var farthest = 0.0, index = 0;
  for (var i = 1; i < points.length - 1; i++) {
    final t =
        line.distanceSquared == 0
            ? 0.0
            : (((points[i] - start).dx * line.dx +
                        (points[i] - start).dy * line.dy) /
                    line.distanceSquared)
                .clamp(0.0, 1.0);
    final distance = (points[i] - (start + line * t)).distance;
    if (distance > farthest) {
      farthest = distance;
      index = i;
    }
  }
  if (farthest <= tolerance) return [start, end];
  final first = simplifyConnectorPoints(
    points.sublist(0, index + 1),
    tolerance,
  );
  return [
    ...first.take(first.length - 1),
    ...simplifyConnectorPoints(points.sublist(index), tolerance),
  ];
}
