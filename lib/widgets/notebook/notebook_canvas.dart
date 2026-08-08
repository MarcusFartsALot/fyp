import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../data/notebook_element.dart';

class NotebookCanvas extends StatefulWidget {
  const NotebookCanvas({
    super.key,
    required this.elements,
    required this.tool,
    required this.color,
    required this.selectedElementId,
    required this.onStrokeCompleted,
    required this.onEraseElement,
    required this.onCanvasTap,
    required this.onSelectElement,
    required this.onEditText,
    required this.onInteractionStart,
    required this.onMoveElement,
    required this.onResizeElement,
    required this.onInteractionEnd,
  });

  final List<NotebookElement> elements;
  final NotebookTool tool;
  final Color color;
  final String? selectedElementId;
  final ValueChanged<StrokeElement> onStrokeCompleted;
  final ValueChanged<String> onEraseElement;
  final ValueChanged<Offset> onCanvasTap;
  final ValueChanged<String?> onSelectElement;
  final ValueChanged<String> onEditText;
  final VoidCallback onInteractionStart;
  final void Function(String id, Offset normalizedDelta) onMoveElement;
  final void Function(String id, Offset normalizedDelta) onResizeElement;
  final VoidCallback onInteractionEnd;

  @override
  State<NotebookCanvas> createState() => _NotebookCanvasState();
}

class _NotebookCanvasState extends State<NotebookCanvas> {
  final List<NotebookPoint> _activePoints = [];

  bool get _isStrokeTool => switch (widget.tool) {
        NotebookTool.pen ||
        NotebookTool.pencil ||
        NotebookTool.highlighter =>
          true,
        _ => false,
      };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final sorted = List<NotebookElement>.from(widget.elements)
            ..sort((a, b) => a.zIndex.compareTo(b.zIndex));
          final selected = widget.selectedElementId == null
              ? null
              : widget.elements
                  .where((element) => element.id == widget.selectedElementId)
                  .firstOrNull;
          final selectedRect =
              selected == null ? null : _elementRect(selected, size);

          return ClipRect(
            child: Stack(
              children: [
                Positioned.fill(child: _gestureLayer(size)),
                for (final element in sorted) _buildElement(element, size),
                if (_activePoints.isNotEmpty)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _SingleElementPainter(
                          StrokeElement(
                            id: 'active',
                            tool: widget.tool,
                            color: _colorToHex(widget.color),
                            width: _strokeWidth(widget.tool),
                            opacity: _strokeOpacity(widget.tool),
                            zIndex: 0,
                            points: List<NotebookPoint>.from(_activePoints),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (selectedRect != null)
                  _selectionOverlay(selected!, selectedRect, size),
              ],
            ),
          );
        },
      );

  Widget _gestureLayer(Size size) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final normalized = _normalizedOffset(details.localPosition, size);
          if (widget.tool == NotebookTool.select) {
            widget.onSelectElement(_hitTest(details.localPosition, size));
          } else if (widget.tool == NotebookTool.text ||
              widget.tool == NotebookTool.shape) {
            widget.onCanvasTap(normalized);
          } else if (widget.tool == NotebookTool.eraser) {
            final hit =
                _hitTest(details.localPosition, size, strokesOnly: true);
            if (hit != null) widget.onEraseElement(hit);
          }
        },
        onPanStart: _isStrokeTool
            ? (details) {
                _activePoints
                  ..clear()
                  ..add(_point(details.localPosition, size));
                setState(() {});
              }
            : widget.tool == NotebookTool.eraser
                ? (details) => _eraseAt(details.localPosition, size)
                : null,
        onPanUpdate: _isStrokeTool
            ? (details) {
                _activePoints.add(_point(details.localPosition, size));
                setState(() {});
              }
            : widget.tool == NotebookTool.eraser
                ? (details) => _eraseAt(details.localPosition, size)
                : null,
        onPanEnd: _isStrokeTool
            ? (_) {
                if (_activePoints.length > 1) {
                  widget.onStrokeCompleted(StrokeElement(
                    id: const Uuid().v4(),
                    tool: widget.tool,
                    color: _colorToHex(widget.color),
                    width: _strokeWidth(widget.tool),
                    opacity: _strokeOpacity(widget.tool),
                    zIndex: _nextZIndex,
                    points: List<NotebookPoint>.from(_activePoints),
                  ));
                }
                _activePoints.clear();
                setState(() {});
              }
            : null,
      );

  Widget _buildElement(NotebookElement element, Size size) {
    if (element is StrokeElement) {
      return Positioned.fill(
        child: IgnorePointer(
          child: CustomPaint(painter: _SingleElementPainter(element)),
        ),
      );
    }

    final rect = _elementRect(element, size);
    if (rect == null || element is UnknownNotebookElement) {
      return const SizedBox.shrink();
    }
    final ignore = widget.tool != NotebookTool.select;
    return Positioned.fromRect(
      rect: rect,
      child: IgnorePointer(
        ignoring: ignore,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSelectElement(element.id),
          onDoubleTap: element is TextElement
              ? () => widget.onEditText(element.id)
              : null,
          onPanStart: (_) {
            widget.onSelectElement(element.id);
            widget.onInteractionStart();
          },
          onPanUpdate: (details) => widget.onMoveElement(
            element.id,
            Offset(
                details.delta.dx / size.width, details.delta.dy / size.height),
          ),
          onPanEnd: (_) => widget.onInteractionEnd(),
          child: _elementVisual(element),
        ),
      ),
    );
  }

  Widget _elementVisual(NotebookElement element) => switch (element) {
        TextElement text => Container(
            padding: const EdgeInsets.all(4),
            alignment: _alignment(text.alignment),
            child: Text(
              text.text.isEmpty ? 'Double-tap to edit' : text.text,
              style: TextStyle(
                color: _colorFromHex(text.color),
                fontFamily: text.fontFamily,
                fontSize: text.fontSize,
                fontWeight: text.bold ? FontWeight.bold : FontWeight.normal,
                fontStyle: text.italic ? FontStyle.italic : FontStyle.normal,
                decoration: text.underline
                    ? TextDecoration.underline
                    : TextDecoration.none,
              ),
            ),
          ),
        ImageElement image => image.localPath == null
            ? const ColoredBox(
                color: Color(0xFFE9EDF3),
                child: Center(child: Icon(Icons.image_not_supported_outlined)),
              )
            : Image.file(
                File(image.localPath!),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const ColoredBox(
                  color: Color(0xFFE9EDF3),
                  child: Center(child: Icon(Icons.broken_image_outlined)),
                ),
              ),
        ShapeElement shape => CustomPaint(
            painter: _ShapePainter(shape),
            child: const SizedBox.expand(),
          ),
        _ => const SizedBox.shrink(),
      };

  Widget _selectionOverlay(
    NotebookElement element,
    Rect rect,
    Size canvasSize,
  ) =>
      Positioned.fromRect(
        rect: rect,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            if (element is TextElement ||
                element is ImageElement ||
                element is ShapeElement)
              Positioned(
                right: -8,
                bottom: -8,
                child: GestureDetector(
                  onPanStart: (_) => widget.onInteractionStart(),
                  onPanUpdate: (details) => widget.onResizeElement(
                    element.id,
                    Offset(
                      details.delta.dx / canvasSize.width,
                      details.delta.dy / canvasSize.height,
                    ),
                  ),
                  onPanEnd: (_) => widget.onInteractionEnd(),
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

  void _eraseAt(Offset position, Size size) {
    final hit = _hitTest(position, size, strokesOnly: true);
    if (hit != null) widget.onEraseElement(hit);
  }

  String? _hitTest(Offset position, Size size, {bool strokesOnly = false}) {
    final sorted = List<NotebookElement>.from(widget.elements)
      ..sort((a, b) => b.zIndex.compareTo(a.zIndex));
    for (final element in sorted) {
      if (element is StrokeElement) {
        final tolerance = math.max(10, element.width + 5);
        if (element.points.any((point) {
          final actual = Offset(point.x * size.width, point.y * size.height);
          return (actual - position).distance <= tolerance;
        })) {
          return element.id;
        }
      } else if (!strokesOnly &&
          (_elementRect(element, size)?.inflate(6).contains(position) ??
              false)) {
        return element.id;
      }
    }
    return null;
  }

  Rect? _elementRect(NotebookElement element, Size size) => switch (element) {
        TextElement value => Rect.fromLTWH(
            value.x * size.width,
            value.y * size.height,
            value.width * size.width,
            value.height * size.height,
          ),
        ImageElement value => Rect.fromLTWH(
            value.x * size.width,
            value.y * size.height,
            value.width * size.width,
            value.height * size.height,
          ),
        ShapeElement value => Rect.fromLTWH(
            value.x * size.width,
            value.y * size.height,
            value.width * size.width,
            value.height * size.height,
          ),
        StrokeElement value when value.points.isNotEmpty =>
          _strokeBounds(value, size),
        _ => null,
      };

  Rect _strokeBounds(StrokeElement stroke, Size size) {
    var left = 1.0;
    var top = 1.0;
    var right = 0.0;
    var bottom = 0.0;
    for (final point in stroke.points) {
      left = math.min(left, point.x);
      top = math.min(top, point.y);
      right = math.max(right, point.x);
      bottom = math.max(bottom, point.y);
    }
    return Rect.fromLTRB(
      left * size.width,
      top * size.height,
      right * size.width,
      bottom * size.height,
    ).inflate(stroke.width + 3);
  }

  NotebookPoint _point(Offset position, Size size) => NotebookPoint(
        x: (position.dx / size.width).clamp(0, 1),
        y: (position.dy / size.height).clamp(0, 1),
      );

  Offset _normalizedOffset(Offset position, Size size) => Offset(
        (position.dx / size.width).clamp(0, 1),
        (position.dy / size.height).clamp(0, 1),
      );

  int get _nextZIndex =>
      widget.elements.fold<int>(
        0,
        (highest, element) => math.max(highest, element.zIndex),
      ) +
      1;
}

class _SingleElementPainter extends CustomPainter {
  const _SingleElementPainter(this.element);

  final StrokeElement element;

  @override
  void paint(Canvas canvas, Size size) {
    if (element.points.length < 2) return;
    final paint = Paint()
      ..color = _colorFromHex(element.color).withValues(alpha: element.opacity)
      ..strokeWidth = element.width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..moveTo(
        element.points.first.x * size.width,
        element.points.first.y * size.height,
      );
    for (final point in element.points.skip(1)) {
      path.lineTo(point.x * size.width, point.y * size.height);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SingleElementPainter oldDelegate) =>
      oldDelegate.element != element;
}

class _ShapePainter extends CustomPainter {
  const _ShapePainter(this.shape);

  final ShapeElement shape;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (shape.fillColor != null) {
      canvas.drawRect(
        rect,
        Paint()
          ..color = _colorFromHex(shape.fillColor!)
          ..style = PaintingStyle.fill,
      );
    }
    canvas.drawRect(
      rect.deflate(shape.strokeWidth / 2),
      Paint()
        ..color = _colorFromHex(shape.strokeColor)
        ..strokeWidth = shape.strokeWidth
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _ShapePainter oldDelegate) =>
      oldDelegate.shape != shape;
}

Color _colorFromHex(String value) {
  final hex = value.replaceFirst('#', '');
  final normalized = hex.length == 6 ? 'FF$hex' : hex;
  return Color(int.tryParse(normalized, radix: 16) ?? 0xFF000000);
}

String _colorToHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

double _strokeWidth(NotebookTool tool) => switch (tool) {
      NotebookTool.pencil => 2,
      NotebookTool.highlighter => 18,
      _ => 3,
    };

double _strokeOpacity(NotebookTool tool) => switch (tool) {
      NotebookTool.pencil => .72,
      NotebookTool.highlighter => .35,
      _ => 1,
    };

Alignment _alignment(String value) => switch (value) {
      'center' => Alignment.center,
      'right' => Alignment.centerRight,
      _ => Alignment.centerLeft,
    };
