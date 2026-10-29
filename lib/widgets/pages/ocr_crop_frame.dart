import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Normalized coordinates keep framing independent of phone and image size.
class OcrCropFrame extends StatefulWidget {
  const OcrCropFrame({
    super.key,
    required this.image,
    required this.region,
    required this.onChanged,
  });
  final ui.Image image;
  final Rect region;
  final ValueChanged<Rect> onChanged;
  @override
  State<OcrCropFrame> createState() => _OcrCropFrameState();
}

class _OcrCropFrameState extends State<OcrCropFrame> {
  bool dragging = false;
  Offset? start;
  Rect? original;
  bool moving = false;
  Offset? cornerPointer;
  Rect? cornerRegion;
  int? cornerPointerId;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      Offset normalized(Offset value) => Offset(
        (value.dx / size.width).clamp(0, 1),
        (value.dy / size.height).clamp(0, 1),
      );
      void finish() {
        start = null;
        original = null;
        cornerPointer = null;
        cornerRegion = null;
        cornerPointerId = null;
        setState(() => dragging = false);
      }

      void resize(int corner, Offset pointer) {
        if (cornerPointer == null || cornerRegion == null) return;
        final delta = pointer - cornerPointer!;
        final region = cornerRegion!;
        final minWidth = math.min(48 / size.width, region.width);
        final minHeight = math.min(48 / size.height, region.height);
        var left = region.left,
            right = region.right,
            top = region.top,
            bottom = region.bottom;
        if (corner == 0 || corner == 3) {
          left = (left + delta.dx / size.width).clamp(0, right - minWidth);
        } else {
          right = (right + delta.dx / size.width).clamp(left + minWidth, 1);
        }
        if (corner < 2) {
          top = (top + delta.dy / size.height).clamp(0, bottom - minHeight);
        } else {
          bottom = (bottom + delta.dy / size.height).clamp(top + minHeight, 1);
        }
        widget.onChanged(Rect.fromLTRB(left, top, right, bottom));
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (details) {
          if (cornerPointerId != null) return;
          start = normalized(details.localPosition);
          original = widget.region;
          moving = widget.region.contains(start!);
          setState(() => dragging = true);
        },
        onPanUpdate: (details) {
          if (cornerPointerId != null) return;
          if (start == null || original == null) return;
          final end = normalized(details.localPosition);
          if (moving) {
            final delta = end - start!;
            widget.onChanged(
              original!.shift(
                Offset(
                  delta.dx.clamp(-original!.left, 1 - original!.right),
                  delta.dy.clamp(-original!.top, 1 - original!.bottom),
                ),
              ),
            );
          } else {
            final next = Rect.fromPoints(start!, end);
            if (next.width * size.width >= 48 &&
                next.height * size.height >= 48) {
              widget.onChanged(next);
            }
          }
        },
        onPanEnd: (_) {
          if (cornerPointerId == null) finish();
        },
        onPanCancel: () {
          if (cornerPointerId == null) finish();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: RawImage(image: widget.image, fit: BoxFit.fill),
              ),
            ),
            IgnorePointer(
              child: CustomPaint(
                painter: _CropPainter(
                  widget.region,
                  Theme.of(context).colorScheme.primary,
                  dragging,
                ),
              ),
            ),
            for (var corner = 0; corner < 4; corner++)
              Positioned(
                left: ((corner == 0 || corner == 3
                                ? widget.region.left
                                : widget.region.right) *
                            size.width -
                        22)
                    .clamp(0, math.max(0, size.width - 44)),
                top: ((corner < 2 ? widget.region.top : widget.region.bottom) *
                            size.height -
                        22)
                    .clamp(0, math.max(0, size.height - 44)),
                child: Semantics(
                  label:
                      [
                        'Top left corner',
                        'Top right corner',
                        'Bottom right corner',
                        'Bottom left corner',
                      ][corner],
                  hint: 'Drag to resize the text area',
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (event) {
                      if (cornerPointerId != null) return;
                      cornerPointerId = event.pointer;
                      cornerPointer = event.position;
                      cornerRegion = widget.region;
                      setState(() => dragging = true);
                    },
                    onPointerMove: (event) {
                      if (event.pointer == cornerPointerId) {
                        resize(corner, event.position);
                      }
                    },
                    onPointerUp: (event) {
                      if (event.pointer == cornerPointerId) finish();
                    },
                    onPointerCancel: (event) {
                      if (event.pointer == cornerPointerId) finish();
                    },
                    child: GestureDetector(
                      key: ValueKey('ocr_corner_$corner'),
                      dragStartBehavior: DragStartBehavior.down,
                      behavior: HitTestBehavior.opaque,
                      // Claim the drag arena so dragging a handle cannot also
                      // move the whole frame. Raw global pointer events above
                      // retain sub-slop motion and do not depend on this moving
                      // handle's coordinate system.
                      onPanUpdate: (_) {},
                      child: const SizedBox.square(dimension: 44),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.region, this.color, this.dragging);
  final Rect region;
  final Color color;
  final bool dragging;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(
      region.left * size.width,
      region.top * size.height,
      region.right * size.width,
      region.bottom * size.height,
    ).deflate(1);
    final shape = RRect.fromRectAndRadius(rect, const Radius.circular(8));
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)),
    );
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(shape),
      Paint()..color = Colors.black.withValues(alpha: .5),
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..color = Colors.white.withValues(alpha: .85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    if (dragging) {
      final grid =
          Paint()
            ..color = Colors.white.withValues(alpha: .25)
            ..strokeWidth = .7;
      for (var i = 1; i < 3; i++) {
        canvas.drawLine(
          Offset(rect.left + rect.width * i / 3, rect.top),
          Offset(rect.left + rect.width * i / 3, rect.bottom),
          grid,
        );
        canvas.drawLine(
          Offset(rect.left, rect.top + rect.height * i / 3),
          Offset(rect.right, rect.top + rect.height * i / 3),
          grid,
        );
      }
    }
    final cornerPaint =
        Paint()
          ..color = color
          ..strokeWidth = dragging ? 4.5 : 3.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    final length = math.min(22.0, math.min(rect.width, rect.height) / 3);
    for (var i = 0; i < 4; i++) {
      final x = i == 0 || i == 3 ? rect.left + 1 : rect.right - 1;
      final y = i < 2 ? rect.top + 1 : rect.bottom - 1;
      final dx = i == 0 || i == 3 ? 1 : -1, dy = i < 2 ? 1 : -1;
      canvas.drawPath(
        Path()
          ..moveTo(x, y + dy * length)
          ..lineTo(x, y + dy * 6)
          ..quadraticBezierTo(x, y, x + dx * 6, y)
          ..lineTo(x + dx * length, y),
        cornerPaint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.region != region || old.color != color || old.dragging != dragging;
}
