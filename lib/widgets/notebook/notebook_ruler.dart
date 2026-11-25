import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import 'package:flutter/gestures.dart';

class NotebookRuler {
  const NotebookRuler({this.center = const Offset(.5, .4), this.angle = 0});
  final Offset center;
  final double angle;
  NotebookRuler copyWith({Offset? center, double? angle}) =>
      NotebookRuler(center: center ?? this.center, angle: angle ?? this.angle);
  Offset get direction => Offset(math.cos(angle), math.sin(angle));
  Offset get normal => Offset(-math.sin(angle), math.cos(angle));
  Offset centerIn(Size size) =>
      Offset(center.dx * size.width, center.dy * size.height);
  double halfThickness(Size size) => size.width / 400 * 25;
  double halfLength(Size size) => size.width * .48;

  /// Only strokes that begin near a long edge attach to that edge.
  NotebookRulerGuide? guideFor(Offset point, Size size, {double inkWidth = 0}) {
    final delta = point - centerIn(size);
    final across = delta.dx * normal.dx + delta.dy * normal.dy;
    final along = delta.dx * direction.dx + delta.dy * direction.dy;
    final edge = across < 0 ? -1.0 : 1.0;
    if ((across.abs() - halfThickness(size)).abs() > 18 * size.width / 400 ||
        along.abs() > halfLength(size) + 12) {
      return null;
    }
    return NotebookRulerGuide(
      center:
          centerIn(size) + normal * (halfThickness(size) + inkWidth / 2) * edge,
      direction: direction,
      halfLength: halfLength(size),
    );
  }
}

class NotebookRulerGuide {
  const NotebookRulerGuide({
    required this.center,
    required this.direction,
    required this.halfLength,
  });
  final Offset center, direction;
  final double halfLength;
  Offset project(Offset point) {
    final delta = point - center;
    final distance = (delta.dx * direction.dx + delta.dy * direction.dy).clamp(
      -halfLength,
      halfLength,
    );
    return center + direction * distance;
  }
}

class NotebookRulerOverlay extends StatefulWidget {
  const NotebookRulerOverlay({
    super.key,
    required this.controller,
    required this.onClose,
  });
  final ValueNotifier<NotebookRuler> controller;
  final VoidCallback onClose;
  @override
  State<NotebookRulerOverlay> createState() => _NotebookRulerOverlayState();
}

class _NotebookRulerOverlayState extends State<NotebookRulerOverlay> {
  Offset? _last;
  double _startAngle = 0;
  Offset _scene(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global);
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      return ValueListenableBuilder<NotebookRuler>(
        valueListenable: widget.controller,
        builder: (context, ruler, child) {
          final center = ruler.centerIn(size),
              length = ruler.halfLength(size) * 2,
              height = ruler.halfThickness(size) * 2;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: center.dx - length / 2,
                top: center.dy - height / 2,
                width: length,
                height: height,
                child: Transform.rotate(
                  angle: ruler.angle,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(painter: _RulerPainter()),
                        ),
                      ),
                      Align(
                        alignment: Alignment.center,
                        child: _RulerTouchSurface(
                          key: const ValueKey('notebook_ruler_move'),
                          behavior: HitTestBehavior.opaque,
                          onScaleStart: (d) {
                            _last = _scene(d.focalPoint);
                            _startAngle = widget.controller.value.angle;
                          },
                          onScaleUpdate: (d) {
                            final point = _scene(d.focalPoint),
                                delta = point - _last!;
                            final old = widget.controller.value;
                            widget.controller.value = old.copyWith(
                              center: Offset(
                                (old.center.dx + delta.dx / size.width).clamp(
                                  .05,
                                  .95,
                                ),
                                (old.center.dy + delta.dy / size.height).clamp(
                                  .05,
                                  .95,
                                ),
                              ),
                              angle: (_startAngle + d.rotation) % (math.pi * 2),
                            );
                            _last = point;
                          },
                          child: Container(
                            width: 88,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .75),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Text(
                              '${(ruler.angle * 180 / math.pi).round()}°  ·  Drag',
                              style: const TextStyle(
                                color: Color(0xFF29445C),
                                fontSize: 11,
                              ),
                              textScaler: TextScaler.noScaling,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 4,
                        top: height / 2 - 13,
                        child: _RulerTouchSurface(
                          key: const ValueKey('notebook_ruler_rotate'),
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (d) {
                            final delta =
                                _scene(d.globalPosition) -
                                widget.controller.value.centerIn(size);
                            widget.controller.value = widget.controller.value
                                .copyWith(
                                  angle: math.atan2(delta.dy, delta.dx),
                                );
                          },
                          child: const Tooltip(
                            message: 'Rotate ruler',
                            child: SizedBox.square(
                              dimension: 26,
                              child: Icon(
                                Icons.rotate_right,
                                size: 19,
                                color: Color(0xFF29445C),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 4,
                        top: height / 2 - 13,
                        child: _RulerTouchSurface(
                          key: const ValueKey('notebook_ruler_close'),
                          onTap: widget.onClose,
                          child: const Tooltip(
                            message: 'Hide ruler',
                            child: SizedBox.square(
                              dimension: 26,
                              child: Icon(
                                Icons.close,
                                size: 18,
                                color: Color(0xFF29445C),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

/// Captures only a ruler handle. A page's vertical scroll recognizer must not
/// win the gesture before a one-finger ruler drag becomes a scale gesture.
class _RulerTouchSurface extends StatefulWidget {
  const _RulerTouchSurface({
    super.key,
    required this.child,
    this.behavior = HitTestBehavior.opaque,
    this.onScaleStart,
    this.onScaleUpdate,
    this.onPanUpdate,
    this.onTap,
  });
  final Widget child;
  final HitTestBehavior behavior;
  final GestureScaleStartCallback? onScaleStart;
  final GestureScaleUpdateCallback? onScaleUpdate;
  final GestureDragUpdateCallback? onPanUpdate;
  final VoidCallback? onTap;
  @override
  State<_RulerTouchSurface> createState() => _RulerTouchSurfaceState();
}

class _RulerTouchSurfaceState extends State<_RulerTouchSurface> {
  final _contacts = <int, Offset>{};
  Offset? _down;
  double _angle = 0;
  Offset get _focal =>
      _contacts.values.reduce((a, b) => a + b) / _contacts.length.toDouble();
  double get _spanAngle {
    if (_contacts.length < 2) return 0;
    final p = _contacts.values.take(2).toList(), delta = p[1] - p[0];
    return math.atan2(delta.dy, delta.dx);
  }

  void _restart() {
    if (_contacts.isEmpty) return;
    _angle = _spanAngle;
    widget.onScaleStart?.call(
      ScaleStartDetails(focalPoint: _focal, pointerCount: _contacts.length),
    );
  }

  void _up(PointerEvent event, {bool cancelled = false}) {
    if (!_contacts.containsKey(event.pointer)) return;
    if (!cancelled &&
        _contacts.length == 1 &&
        _down != null &&
        (event.position - _down!).distance < 6) {
      widget.onTap?.call();
    }
    _contacts.remove(event.pointer);
    _restart();
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: widget.behavior,
    gestures: {
      EagerGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
            EagerGestureRecognizer.new,
            (_) {},
          ),
    },
    child: Listener(
      behavior: widget.behavior,
      onPointerDown: (e) {
        if (e.buttons != kPrimaryButton) return;
        _contacts[e.pointer] = e.position;
        _down = e.position;
        _restart();
      },
      onPointerMove: (e) {
        if (!_contacts.containsKey(e.pointer)) return;
        _contacts[e.pointer] = e.position;
        widget.onScaleUpdate?.call(
          ScaleUpdateDetails(
            focalPoint: _focal,
            rotation: _spanAngle - _angle,
            pointerCount: _contacts.length,
          ),
        );
        widget.onPanUpdate?.call(
          DragUpdateDetails(globalPosition: e.position, delta: e.delta),
        );
      },
      onPointerUp: _up,
      onPointerCancel: (e) => _up(e, cancelled: true),
      child: widget.child,
    ),
  );
}

class _RulerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(3)),
      Paint()..color = const Color(0xBBD9EBEF),
    );
    final paint =
        Paint()
          ..color = const Color(0xB329445C)
          ..strokeWidth = .7;
    canvas.drawRect(rect, paint..style = PaintingStyle.stroke);
    const step = 8.0;
    for (var i = 0; i * step < size.width / 2; i++) {
      for (final sign in [-1, 1]) {
        if (i == 0 && sign == -1) continue;
        final x = size.width / 2 + i * step * sign;
        final length = i % 5 == 0 ? 11.0 : 6.0;
        canvas.drawLine(Offset(x, 0), Offset(x, length), paint);
        canvas.drawLine(
          Offset(x, size.height),
          Offset(x, size.height - length),
          paint,
        );
        if (i % 5 == 0 && i != 0) {
          final label = TextPainter(
            text: TextSpan(
              text: '${i ~/ 5}',
              style: const TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 9,
                color: Color(0xFF29445C),
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          label.paint(canvas, Offset(x - label.width / 2, 12));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RulerPainter oldDelegate) => false;
}
