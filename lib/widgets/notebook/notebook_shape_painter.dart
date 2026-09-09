import 'dart:math' as math;
import 'dart:ui' show Tangent;
import 'package:flutter/material.dart';
import '../../data/notebook_element.dart';
import 'notebook_connector_geometry.dart';
export 'notebook_connector_geometry.dart' show isNotebookConnector;

const notebookShapeKinds = [
  'line',
  'elbow',
  'curve',
  'rectangle',
  'ellipse',
  'triangle',
  'diamond',
];
String notebookShapeLabel(String value) => switch (value) {
  'line' => 'Line / Arrow',
  'elbow' => 'Elbow connector',
  'curve' => 'Curved connector',
  'ellipse' => 'Ellipse',
  'triangle' => 'Triangle',
  'diamond' => 'Diamond',
  'star' => 'Star',
  'heart' => 'Heart',
  'check' => 'Check mark',
  _ => 'Rectangle',
};
Color notebookColor(String value) {
  final hex = value.replaceFirst('#', '');
  return Color(
    int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16) ?? 0xFF000000,
  );
}

String notebookColorHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

class NotebookShapePainter extends CustomPainter {
  const NotebookShapePainter(this.shape, {this.paperScale = 1});
  final ShapeElement shape;
  final double paperScale;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.translate(
      shape.flipX ? size.width : 0,
      shape.flipY ? size.height : 0,
    );
    canvas.scale(shape.flipX ? -1 : 1, shape.flipY ? -1 : 1);
    final width = shape.strokeWidth * paperScale;
    final rect = (Offset.zero & size).deflate(
      math.min(width / 2, size.shortestSide / 3),
    );
    final path =
        isNotebookConnector(shape.shape)
            ? connectorPath(shape, Offset.zero & size)
            : notebookShapePath(
              shape.shape,
              rect,
              rounded: shape.shapeStyle.rounded,
            );
    if (shape.fillColor != null && !isNotebookConnector(shape.shape)) {
      canvas.drawPath(
        path,
        Paint()
          ..color = notebookColor(
            shape.fillColor!,
          ).withValues(alpha: shape.shapeStyle.fillOpacity),
      );
    }
    final paint =
        Paint()
          ..color = notebookColor(shape.strokeColor)
          ..strokeWidth = width
          ..style = PaintingStyle.stroke
          ..strokeJoin =
              shape.shapeStyle.rounded ? StrokeJoin.round : StrokeJoin.miter
          ..strokeCap =
              shape.shapeStyle.rounded || shape.shapeStyle.pattern == 'dotted'
                  ? StrokeCap.round
                  : StrokeCap.butt;
    if (width > 0) {
      if (shape.shapeStyle.pattern == 'solid') {
        canvas.drawPath(path, paint);
      } else {
        final dash =
            shape.shapeStyle.pattern == 'dotted'
                ? .1
                : math.max(3.0, width * 3);
        final gap = math.max(3.0, width * 2);
        for (final metric in path.computeMetrics()) {
          for (var offset = 0.0; offset < metric.length; offset += dash + gap) {
            canvas.drawPath(
              metric.extractPath(
                offset,
                math.min(metric.length, offset + dash),
              ),
              paint,
            );
          }
        }
      }
      if (isNotebookConnector(shape.shape)) {
        final metric = path.computeMetrics().firstOrNull;
        if (metric != null && metric.length > .01) {
          _arrow(
            canvas,
            metric.getTangentForOffset(0),
            shape.shapeStyle.startArrow,
            true,
            paint,
          );
          _arrow(
            canvas,
            metric.getTangentForOffset(metric.length),
            shape.shapeStyle.endArrow,
            false,
            paint,
          );
        }
      }
    }
    canvas.restore();
  }

  void _arrow(
    Canvas canvas,
    Tangent? tangent,
    String kind,
    bool start,
    Paint paint,
  ) {
    if (tangent == null || kind == 'none') return;
    final tip = tangent.position;
    final direction = tangent.vector * (start ? -1.0 : 1.0);
    final normal = Offset(-direction.dy, direction.dx);
    final length = math.max(9.0 * paperScale, paint.strokeWidth * 4);
    final base = tip - direction * length;
    final path =
        Path()
          ..moveTo(
            (base + normal * length * .45).dx,
            (base + normal * length * .45).dy,
          )
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(
            (base - normal * length * .45).dx,
            (base - normal * length * .45).dy,
          );
    if (kind == 'filled') path.close();
    canvas.drawPath(
      path,
      Paint()
        ..color = paint.color
        ..strokeWidth = paint.strokeWidth
        ..strokeJoin = StrokeJoin.round
        ..style = kind == 'filled' ? PaintingStyle.fill : PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant NotebookShapePainter oldDelegate) =>
      oldDelegate.shape != shape || oldDelegate.paperScale != paperScale;
}

Path notebookShapePath(String shape, Rect r, {bool rounded = false}) {
  final p = Path();
  switch (shape) {
    case 'line':
      p.moveTo(r.left, r.top);
      p.lineTo(r.right, r.bottom);
    case 'elbow':
      p.moveTo(r.left, r.top);
      if (rounded) {
        final bend = math.min(r.width, r.height) * .2;
        p.lineTo(r.center.dx - bend, r.top);
        p.quadraticBezierTo(r.center.dx, r.top, r.center.dx, r.top + bend);
        p.lineTo(r.center.dx, r.bottom - bend);
        p.quadraticBezierTo(
          r.center.dx,
          r.bottom,
          r.center.dx + bend,
          r.bottom,
        );
      } else {
        p.lineTo(r.center.dx, r.top);
        p.lineTo(r.center.dx, r.bottom);
      }
      p.lineTo(r.right, r.bottom);
    case 'curve':
      p.moveTo(r.left, r.top);
      p.cubicTo(r.right, r.top, r.left, r.bottom, r.right, r.bottom);
    case 'ellipse':
      p.addOval(r);
    case 'triangle':
      return _polygon([
        Offset(r.center.dx, r.top),
        r.bottomRight,
        r.bottomLeft,
      ], rounded);
    case 'diamond':
      return _polygon([
        Offset(r.center.dx, r.top),
        Offset(r.right, r.center.dy),
        Offset(r.center.dx, r.bottom),
        Offset(r.left, r.center.dy),
      ], rounded);
    case 'star':
      return _polygon(
        List.generate(10, (i) {
          final angle = -math.pi / 2 + i * math.pi / 5;
          final radius = i.isEven ? 1.0 : .43;
          return Offset(
            r.center.dx + math.cos(angle) * r.width / 2 * radius,
            r.center.dy + math.sin(angle) * r.height / 2 * radius,
          );
        }),
        rounded,
      );
    case 'heart':
      p.moveTo(r.center.dx, r.bottom);
      p.cubicTo(
        r.left - r.width * .25,
        r.center.dy,
        r.left,
        r.top - r.height * .3,
        r.center.dx,
        r.top + r.height * .2,
      );
      p.cubicTo(
        r.right,
        r.top - r.height * .3,
        r.right + r.width * .25,
        r.center.dy,
        r.center.dx,
        r.bottom,
      );
      p.close();
    case 'check':
      p.moveTo(r.left, r.center.dy);
      p.lineTo(r.left + r.width * .35, r.bottom);
      p.lineTo(r.right, r.top);
    default:
      if (rounded) {
        p.addRRect(
          RRect.fromRectAndRadius(r, Radius.circular(r.shortestSide * .2)),
        );
      } else {
        p.addRect(r);
      }
  }
  return p;
}

Path _polygon(List<Offset> points, bool rounded) {
  final path = Path();
  if (!rounded) {
    path.addPolygon(points, true);
    return path;
  }
  for (var i = 0; i < points.length; i++) {
    final previous = points[(i + points.length - 1) % points.length],
        current = points[i],
        next = points[(i + 1) % points.length];
    final before = Offset.lerp(current, previous, .13)!,
        after = Offset.lerp(current, next, .13)!;
    if (i == 0) {
      path.moveTo(before.dx, before.dy);
    } else {
      path.lineTo(before.dx, before.dy);
    }
    path.quadraticBezierTo(current.dx, current.dy, after.dx, after.dy);
  }
  path.close();
  return path;
}
