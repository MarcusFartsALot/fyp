import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// Paints immediately while the existing initialization runs once, without a
/// minimum splash duration or waiting for an animation cycle to finish.
class AppStartup extends StatefulWidget {
  const AppStartup({super.key, required this.initialize});
  final Future<Widget> Function() initialize;
  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup> {
  Widget? _app;
  bool _failed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _start() async {
    try {
      final app = await widget.initialize();
      if (mounted) setState(() => _app = app);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'app startup',
        ),
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) =>
      _app ??
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child:
                  _failed
                      ? const Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'Could not start J&M Notes\nClose the app and try again',
                          textAlign: TextAlign.center,
                        ),
                      )
                      : const NotebookWritingAnimation(),
            ),
          ),
        ),
      );
}

class NotebookWritingAnimation extends StatefulWidget {
  const NotebookWritingAnimation({super.key});
  @override
  State<NotebookWritingAnimation> createState() =>
      _NotebookWritingAnimationState();
}

class _NotebookWritingAnimationState extends State<NotebookWritingAnimation>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)) {
      _motion.stop();
      _motion.value = .70;
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Opening J&M Notes',
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: 184,
        child: CustomPaint(
          painter: _NotebookPainter(
            _motion,
            Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    ),
  );
}

/// Five short handwritten strokes. Path metrics are cached, not rebuilt on
/// every animation frame. One clock draws the ink and moves the same pen tip.
class _NotebookPainter extends CustomPainter {
  _NotebookPainter(this.motion, this.accent) : super(repaint: motion);
  final Animation<double> motion;
  final Color accent;
  static const _rows = 5;
  static final _lines = List.generate(_rows, (row) {
    final y = 45.0 + row * 15;
    final end = row == _rows - 1 ? 94.0 : 111.0;
    return Path()
      ..moveTo(57, y)
      ..cubicTo(64, y - 2, 67, y + 2, 74, y)
      ..cubicTo(81, y - 2, 84, y + 2, 91, y)
      ..cubicTo(98, y - 2, 102, y + 1, end, y);
  });
  static final _metrics = _lines
      .map((path) => path.computeMetrics().first)
      .toList(growable: false);

  Offset _point(int row, double fraction) =>
      _metrics[row]
          .getTangentForOffset(_metrics[row].length * fraction)!
          .position;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 160);
    final outline =
        Paint()
          ..color = accent.withValues(alpha: .55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.7
          ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(39, 24, 84, 112),
        const Radius.circular(7),
      ),
      outline,
    );
    canvas.drawLine(
      const Offset(48, 25),
      const Offset(48, 135),
      outline..color = accent.withValues(alpha: .25),
    );

    final t = motion.value;
    final written = (t / .72 * _rows).clamp(0.0, _rows.toDouble());
    final row = math.min(_rows - 1, written.floor());
    final step = (written - row).clamp(0.0, 1.0);
    final stroke = (step / .80).clamp(0.0, 1.0);
    final opacity = t < .74 ? 1.0 : (1 - (t - .74) / .12).clamp(0.0, 1.0);
    final ink =
        Paint()
          ..color = accent.withValues(alpha: opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round;
    for (var i = 0; i < _rows; i++) {
      final fraction =
          i < row
              ? 1.0
              : i == row
              ? stroke
              : 0.0;
      if (fraction > 0 && opacity > 0) {
        canvas.drawPath(
          _metrics[i].extractPath(0, _metrics[i].length * fraction),
          ink,
        );
      }
    }

    Offset tip;
    if (t < .72) {
      tip = _point(row, stroke);
      if (step > .80 && row < _rows - 1) {
        final returnToLine = Curves.easeInOut.transform((step - .80) / .20);
        tip =
            Offset.lerp(tip, _point(row + 1, 0), returnToLine)! -
            Offset(0, math.sin(returnToLine * math.pi) * 8);
      }
    } else {
      final reset = Curves.easeInOut.transform(
        ((t - .72) / .28).clamp(0.0, 1.0),
      );
      tip =
          Offset.lerp(_point(_rows - 1, 1), _point(0, 0), reset)! -
          Offset(0, math.sin(reset * math.pi) * 18);
    }
    // A restrained line-drawn pen rather than a filled sticker or emoji.
    canvas.drawLine(
      tip + const Offset(2, -3),
      tip + const Offset(19, -31),
      Paint()
        ..color = accent
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      tip,
      tip + const Offset(2, -3),
      Paint()
        ..color = accent.withValues(alpha: .75)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NotebookPainter oldDelegate) =>
      oldDelegate.accent != accent;
}
