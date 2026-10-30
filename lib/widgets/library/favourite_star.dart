import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Translucent fill and a fine edge, confined to the star silhouette itself.
class FavouriteStar extends StatelessWidget {
  const FavouriteStar({super.key, required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 23,
    child: CustomPaint(painter: _StarPainter(active)),
  );
}

class _StarPainter extends CustomPainter {
  const _StarPainter(this.active);
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .44;
    final points = List.generate(10, (i) {
      final angle = -math.pi / 2 + i * math.pi / 5;
      final r = i.isEven ? radius : radius * .48;
      return center + Offset(math.cos(angle), math.sin(angle)) * r;
    });
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final before = Offset.lerp(point, points[(i + 9) % 10], .12)!;
      final after = Offset.lerp(point, points[(i + 1) % 10], .12)!;
      if (i == 0) {
        path.moveTo(before.dx, before.dy);
      } else {
        path.lineTo(before.dx, before.dy);
      }
      path.quadraticBezierTo(point.dx, point.dy, after.dx, after.dy);
    }
    path.close();
    final bounds = Offset.zero & size;
    // A soft edge gives the translucent star definition on white paper.
    canvas.drawShadow(path, Colors.black.withValues(alpha: .22), .7, true);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors:
              active
                  ? const [Color(0xffffa36d), Color(0xfff05a36)]
                  : [
                    Colors.white.withValues(alpha: .82),
                    const Color(0xffd2deec).withValues(alpha: .38),
                  ],
        ).createShader(bounds),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .65
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: .85),
            (active ? const Color(0xffb84625) : const Color(0xff8190a3))
                .withValues(alpha: .48),
          ],
        ).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_StarPainter oldDelegate) => oldDelegate.active != active;
}
