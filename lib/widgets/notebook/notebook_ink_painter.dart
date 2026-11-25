import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/notebook_element.dart';
import '../../data/notebook_ink_style.dart';
import 'notebook_view_transform.dart';

/// A bounded, disposable raster of a saved ink layer. Live ink, editing, and
/// higher zoom levels continue to use the vector painter.
class NotebookSavedInk extends StatefulWidget {
  const NotebookSavedInk({
    super.key,
    required this.strokes,
    required this.size,
    required this.useRaster,
  });

  final List<StrokeElement> strokes;
  final Size size;
  final bool useRaster;

  @override
  State<NotebookSavedInk> createState() => _NotebookSavedInkState();
}

class _NotebookSavedInkState extends State<NotebookSavedInk> {
  ui.Image? _image;
  double _pixelRatio = 0;
  bool _visible = false;
  int _revision = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final visible = TickerMode.of(context);
    if (_pixelRatio != ratio || _visible != visible) {
      _pixelRatio = ratio;
      _visible = visible;
      _prepare();
    }
  }

  @override
  void didUpdateWidget(covariant NotebookSavedInk oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.size != widget.size ||
        !listEquals(oldWidget.strokes, widget.strokes)) {
      _prepare();
    }
  }

  void _prepare() {
    final revision = ++_revision;
    _image?.dispose();
    _image = null;
    if (!_visible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          revision == _revision &&
          widget.size.isFinite &&
          !widget.size.isEmpty) {
        unawaited(_rasterize(revision));
      }
    });
  }

  Future<void> _rasterize(int revision) async {
    final size = widget.size;
    // Limit one mounted page's image to roughly 6.4 MB, including large paper.
    final scale = math.min(
      _pixelRatio,
      math.min(
        2048 / size.longestSide,
        math.sqrt(1600000 / (size.width * size.height)),
      ),
    );
    final width = math.max(1, (size.width * scale).floor());
    final height = math.max(1, (size.height * scale).floor());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(width / size.width, height / size.height);
    NotebookInkPainter.strokes(widget.strokes).paint(canvas, size);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      if (!mounted || revision != _revision) {
        image.dispose();
        return;
      }
      setState(() => _image = image);
    } catch (_) {
      // Keep displaying the vector version if the image could not be created.
    } finally {
      picture.dispose();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image != null && widget.useRaster) {
      return RawImage(image: image, fit: BoxFit.fill);
    }
    return CustomPaint(
      painter: NotebookInkPainter.strokes(widget.strokes),
      isComplex: true,
    );
  }
}

/// Shared by the paper, page thumbnails and the live tool preview.
class NotebookInkPainter extends CustomPainter {
  const NotebookInkPainter(StrokeElement stroke)
    : _stroke = stroke,
      _strokes = const [];
  const NotebookInkPainter.strokes(List<StrokeElement> strokes)
    : _stroke = null,
      _strokes = strokes;

  final StrokeElement? _stroke;
  final List<StrokeElement> _strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = _stroke;
    if (stroke != null) {
      _paintStroke(canvas, size, stroke);
      return;
    }
    for (final stroke in _strokes) {
      _paintStroke(canvas, size, stroke);
    }
  }

  void _paintStroke(Canvas canvas, Size size, StrokeElement stroke) {
    if (stroke.points.isEmpty || size.isEmpty) return;
    final hex = stroke.color.replaceFirst('#', '');
    final color = Color(
      int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16) ?? 0xFF000000,
    );
    final width = stroke.width * size.width / notebookReferenceWidth;
    if (width <= 0 || !width.isFinite) return;
    final paint =
        Paint()
          ..color = color
          ..strokeCap = StrokeCap.round;
    Offset position(NotebookPoint point) =>
        Offset(point.x * size.width, point.y * size.height);
    final opacity = stroke.opacity.clamp(0.0, 1.0);
    final pattern =
        stroke.tool == NotebookTool.highlighter
            ? NotebookStrokePattern.solid
            : stroke.inkStyle.pattern;
    final solid = pattern == NotebookStrokePattern.solid;
    if (stroke.points.length > 1 &&
        solid &&
        (stroke.tool == NotebookTool.highlighter ||
            (stroke.tool == NotebookTool.pen &&
                stroke.inkStyle.pen == NotebookPenStyle.ball))) {
      final first = position(stroke.points.first);
      final path = Path()..moveTo(first.dx, first.dy);
      for (final point in stroke.points.skip(1)) {
        final next = position(point);
        path.lineTo(next.dx, next.dy);
      }
      canvas.drawPath(
        path,
        paint
          ..color = color.withValues(alpha: opacity)
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
      return;
    }
    // Opaque ink needs no offscreen layer. Translucent ink is composited once
    // within its bounds so intersections don't create dark dots at every sample.
    if (opacity >= 1) {
      canvas.save();
    } else {
      var bounds = Rect.fromCircle(
        center: position(stroke.points.first),
        radius: width,
      );
      for (final point in stroke.points.skip(1)) {
        bounds = bounds.expandToInclude(
          Rect.fromCircle(center: position(point), radius: width),
        );
      }
      canvas.saveLayer(
        bounds,
        Paint()..color = Colors.white.withValues(alpha: opacity),
      );
    }
    if (stroke.points.length == 1) {
      canvas.drawCircle(position(stroke.points.first), width / 2, paint);
    } else {
      final dash = pattern == NotebookStrokePattern.dotted ? .01 : width * 3;
      final cycle = dash + width * 2;
      final step = math.max(width / 2, 1.0);
      var travelled = 0.0;
      for (var i = 1; i < stroke.points.length; i++) {
        final a = stroke.points[i - 1];
        final b = stroke.points[i];
        final start = position(a);
        final end = position(b);
        final delta = end - start;
        final distance = delta.distance;
        if (distance < .0001) continue;
        final direction = delta / distance;
        var offset = 0.0;
        while (offset < distance) {
          final phase = solid ? 0.0 : (travelled + offset) % cycle;
          final visible = solid || phase < dash;
          final length =
              solid
                  ? math.min(distance - offset, step)
                  : math.min(
                    distance - offset,
                    math.max(.001, (visible ? dash : cycle) - phase),
                  );
          if (visible) {
            final t = (offset + length / 2) / distance;
            final pressure =
                a.pressure == null && b.pressure == null
                    ? null
                    : (a.pressure ?? b.pressure!) * (1 - t) +
                        (b.pressure ?? a.pressure!) * t;
            final factor = notebookInkWidthFactor(
              stroke.tool,
              stroke.inkStyle,
              direction,
              pressure,
            );
            final from = start + direction * offset;
            final to = start + direction * (offset + length);
            paint.strokeWidth = width * factor;
            if (stroke.tool == NotebookTool.pencil) {
              // Three fine graphite tracks give pencil its softer, grainy edge.
              final normal = Offset(-direction.dy, direction.dx);
              for (var track = -1; track <= 1; track++) {
                final shift = normal * (width * track * .28);
                canvas.drawLine(
                  from + shift,
                  to + shift,
                  paint
                    ..strokeWidth = width * factor * (track == 0 ? .32 : .18),
                );
              }
            } else {
              canvas.drawLine(from, to, paint);
            }
          }
          offset += length;
        }
        travelled += distance;
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant NotebookInkPainter oldDelegate) =>
      oldDelegate._stroke != _stroke ||
      !listEquals(oldDelegate._strokes, _strokes);
}

/// Width never exceeds the selected tip size, which also bounds eraser cuts.
double notebookInkWidthFactor(
  NotebookTool tool,
  NotebookInkStyle style,
  Offset direction,
  double? pressure,
) {
  if (tool == NotebookTool.highlighter ||
      (tool == NotebookTool.pen && style.pen == NotebookPenStyle.ball)) {
    return 1;
  }
  final force = pressure?.clamp(0.0, 1.0) ?? 1.0;
  final pressureFactor = 1 - style.pressureSensitivity * (1 - force) * .85;
  if (tool == NotebookTool.pencil) return pressureFactor;
  if (style.pen == NotebookPenStyle.brush) {
    return pressureFactor * (.25 + .75 * force);
  }
  final angle = math.atan2(direction.dy, direction.dx);
  final nib = math.sin(angle - math.pi / 4).abs();
  final minimum = .75 - style.tipSharpness * .5;
  return pressureFactor *
      (minimum + (1 - minimum) * nib) *
      (1 - style.tipFlatness * .2 * (1 - nib));
}
