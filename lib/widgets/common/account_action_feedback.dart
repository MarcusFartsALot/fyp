import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

enum AccountFeedbackState { working, success, information, error }

/// Compact feedback that remains with the action, instead of queuing toasts.
class AccountActionFeedback extends StatelessWidget {
  const AccountActionFeedback({
    super.key,
    required this.state,
    required this.title,
    this.message,
  });
  final AccountFeedbackState state;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final color = switch (state) {
      AccountFeedbackState.success => AppColors.success,
      AccountFeedbackState.error => AppColors.error,
      _ => Theme.of(context).colorScheme.primary,
    };
    final duration =
        reducedMotion || state == AccountFeedbackState.working
            ? Duration.zero
            : const Duration(milliseconds: 350);
    return Semantics(
      liveRegion: true,
      child: AnimatedContainer(
        duration: duration,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.18)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox.square(
              dimension: 28,
              child: AnimatedSwitcher(
                key: ValueKey(state == AccountFeedbackState.working),
                duration: duration,
                transitionBuilder:
                    (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.8,
                          end: 1,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                child: switch (state) {
                  AccountFeedbackState.working =>
                    reducedMotion
                        ? Icon(
                          Icons.hourglass_top_rounded,
                          key: const ValueKey('working'),
                          color: color,
                          size: 28,
                        )
                        : SizedBox.square(
                          key: const ValueKey('working'),
                          dimension: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: color,
                          ),
                        ),
                  AccountFeedbackState.success => TweenAnimationBuilder<double>(
                    key: const ValueKey('success'),
                    tween: Tween(begin: 0, end: 1),
                    duration: duration,
                    builder:
                        (_, progress, _) => CustomPaint(
                          size: const Size.square(28),
                          painter: _SuccessMark(color, progress),
                        ),
                  ),
                  AccountFeedbackState.error => Icon(
                    Icons.error_outline_rounded,
                    key: const ValueKey('error'),
                    color: color,
                    size: 28,
                  ),
                  AccountFeedbackState.information => Icon(
                    Icons.info_outline_rounded,
                    key: const ValueKey('information'),
                    color: color,
                    size: 28,
                  ),
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      message!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.secondaryTextOf(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuccessMark extends CustomPainter {
  const _SuccessMark(this.color, this.progress);
  final Color color;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      size.center(Offset.zero),
      size.width / 2,
      Paint()..color = color,
    );
    final tick =
        Path()
          ..moveTo(size.width * 0.25, size.height * 0.52)
          ..lineTo(size.width * 0.43, size.height * 0.68)
          ..lineTo(size.width * 0.76, size.height * 0.33);
    final metric = tick.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SuccessMark oldDelegate) =>
      color != oldDelegate.color || progress != oldDelegate.progress;
}
