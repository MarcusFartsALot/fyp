import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

enum GlassesAnimationPhase { connecting, capturing, transferring, preparing }

/// Floating glasses for connection, standalone artwork after the shutter.
class GlassesCaptureIllustration extends StatefulWidget {
  const GlassesCaptureIllustration({
    super.key,
    this.animate = false,
    this.width = 220,
    this.phase = GlassesAnimationPhase.connecting,
  });
  final bool animate;
  final double width;
  final GlassesAnimationPhase phase;
  @override
  State<GlassesCaptureIllustration> createState() =>
      _GlassesCaptureIllustrationState();
}

class _GlassesCaptureIllustrationState extends State<GlassesCaptureIllustration>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: _duration(widget.phase),
  );

  Duration _duration(GlassesAnimationPhase phase) => Duration(
    milliseconds: switch (phase) {
      GlassesAnimationPhase.capturing => 2000,
      GlassesAnimationPhase.transferring => 2400,
      GlassesAnimationPhase.preparing => 2200,
      GlassesAnimationPhase.connecting => 2600,
    },
  );

  void _updateMotion() {
    final enabled =
        widget.animate &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.of(context);
    if (enabled && !_motion.isAnimating) {
      _motion.repeat();
    } else if (!enabled) {
      _motion.stop();
      _motion.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(covariant GlassesCaptureIllustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      _motion.duration = _duration(widget.phase);
      _motion.value = 0;
    }
    _updateMotion();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox(
        width: widget.width,
        height: widget.width * .78,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (widget.phase != GlassesAnimationPhase.connecting)
              Positioned.fill(
                child: CustomPaint(
                  key: const ValueKey('glasses_process_art'),
                  painter: _GlassesProcessPainter(
                    phase: widget.phase,
                    motion: _motion,
                    accent: Theme.of(context).colorScheme.primary,
                    ink: Theme.of(context).colorScheme.onSurface,
                    surface: Theme.of(context).colorScheme.surfaceContainerHigh,
                  ),
                ),
              ),
            if (widget.phase == GlassesAnimationPhase.connecting)
              Align(
                alignment: Alignment.topCenter,
                child: AnimatedBuilder(
                  animation: _motion,
                  child: Image.asset(
                    'assets/glasses_capture.webp',
                    width: widget.width,
                    height: widget.width * .56,
                    fit: BoxFit.contain,
                    cacheWidth: 480,
                    errorBuilder:
                        (_, __, ___) => SizedBox(
                          width: widget.width,
                          height: widget.width * .56,
                          child: Center(
                            child: FaIcon(
                              FontAwesomeIcons.glasses,
                              size: 56,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                  ),
                  builder:
                      (_, child) => Transform.translate(
                        offset: Offset(
                          0,
                          7 + math.sin(_motion.value * math.pi * 2) * 4,
                        ),
                        child: child,
                      ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Decorative loops never advance capture state or its real byte progress.
/// All geometry repaints from the illustration's single ticker.
class _GlassesProcessPainter extends CustomPainter {
  _GlassesProcessPainter({
    required this.phase,
    required this.motion,
    required this.accent,
    required this.ink,
    required this.surface,
  }) : super(repaint: motion);
  final GlassesAnimationPhase phase;
  final Animation<double> motion;
  final Color accent;
  final Color ink;
  final Color surface;

  double _fade(double t) => math.sin(t * math.pi).clamp(0.0, 1.0);

  void _paper(
    Canvas canvas,
    Offset center,
    double width, {
    double opacity = 1,
    double scan = -1,
  }) {
    final rect = Rect.fromCenter(
      center: center,
      width: width,
      height: width * 1.25,
    );
    final rounded = RRect.fromRectAndRadius(rect, Radius.circular(width * .14));
    canvas.drawRRect(
      rounded.shift(Offset(0, width * .06)),
      Paint()..color = Colors.black.withValues(alpha: .10 * opacity),
    );
    canvas.drawRRect(
      rounded,
      Paint()
        ..color = Color.lerp(
          Colors.white,
          accent,
          .10,
        )!.withValues(alpha: opacity),
    );
    for (var line = 0; line < 3; line++) {
      final y = rect.top + rect.height * (.3 + line * .2);
      canvas.drawLine(
        Offset(rect.left + width * .2, y),
        Offset(rect.right - width * .2, y),
        Paint()
          ..color = accent.withValues(alpha: .5 * opacity)
          ..strokeWidth = width * .06
          ..strokeCap = StrokeCap.round,
      );
    }
    if (scan >= 0) {
      final y = rect.top + rect.height * (.15 + scan * .7);
      canvas.drawLine(
        Offset(rect.left - width * .08, y),
        Offset(rect.right + width * .08, y),
        Paint()
          ..color = accent.withValues(alpha: .8 * opacity)
          ..strokeWidth = width * .045
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final t = motion.value;
    final pulse = .5 - .5 * math.cos(t * math.pi * 2);
    switch (phase) {
      case GlassesAnimationPhase.connecting:
        return;
      case GlassesAnimationPhase.capturing:
        _paper(canvas, Offset(w * .5, w * .39), w * .30);
        final frame = Rect.fromLTWH(
          w * (.27 + pulse * .02),
          w * (.11 + pulse * .02),
          w * (.46 - pulse * .04),
          w * (.56 - pulse * .04),
        );
        final paint =
            Paint()
              ..color = accent.withValues(alpha: .35 + pulse * .25)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..strokeCap = StrokeCap.round;
        final length = w * .065;
        for (final corner in [
          frame.topLeft,
          frame.topRight,
          frame.bottomRight,
          frame.bottomLeft,
        ]) {
          final dx = corner.dx == frame.left ? length : -length;
          final dy = corner.dy == frame.top ? length : -length;
          canvas.drawPath(
            Path()
              ..moveTo(corner.dx, corner.dy + dy)
              ..lineTo(corner.dx, corner.dy)
              ..lineTo(corner.dx + dx, corner.dy),
            paint,
          );
        }
      case GlassesAnimationPhase.transferring:
        final phone = Rect.fromLTWH(w * .65, w * .12, w * .29, w * .53);
        canvas.drawShadow(
          Path()..addRRect(
            RRect.fromRectAndRadius(phone, Radius.circular(w * .045)),
          ),
          Colors.black.withValues(alpha: .18),
          8,
          true,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(phone, Radius.circular(w * .045)),
          Paint()..color = surface,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(phone, Radius.circular(w * .045)),
          Paint()
            ..color = ink.withValues(alpha: .4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            phone.deflate(w * .025),
            Radius.circular(w * .025),
          ),
          Paint()..color = accent.withValues(alpha: .08),
        );
        _paper(canvas, Offset(w * .22, w * (.39 - pulse * .012)), w * .25);
        _paper(canvas, phone.center, w * .12, opacity: .15 + pulse * .35);
        canvas.drawLine(
          Offset(phone.center.dx - w * .025, phone.bottom - w * .022),
          Offset(phone.center.dx + w * .025, phone.bottom - w * .022),
          Paint()
            ..color = ink.withValues(alpha: .4)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round,
        );
        for (var i = 0; i < 3; i++) {
          final q = (t + i / 3) % 1;
          final start = Offset(w * .29, w * .38);
          final end = phone.center;
          final control = Offset(w * .49, w * .18);
          final point =
              start * ((1 - q) * (1 - q)) +
              control * (2 * (1 - q) * q) +
              end * (q * q);
          _paper(canvas, point, w * .09, opacity: _fade(q));
        }
      case GlassesAnimationPhase.preparing:
        _paper(
          canvas,
          Offset(w * .5, w * .37),
          w * .36,
          scan: t < .6 ? t / .6 : -1,
        );
        final center = Offset(w * .68, w * .57);
        final alpha = t < .6 ? 0.0 : _fade((t - .6) / .4);
        canvas.drawCircle(
          center,
          w * .07,
          Paint()..color = accent.withValues(alpha: alpha),
        );
        canvas.drawPath(
          Path()
            ..moveTo(center.dx - w * .029, center.dy)
            ..lineTo(center.dx - w * .005, center.dy + w * .022)
            ..lineTo(center.dx + w * .034, center.dy - w * .026),
          Paint()
            ..color = Colors.white.withValues(alpha: alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * .009
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _GlassesProcessPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.accent != accent ||
      oldDelegate.ink != ink ||
      oldDelegate.surface != surface;
}
