import 'package:flutter/material.dart';

const folderArtworkAspectRatio = 1.12;

/// Layered folder silhouette. The default has no badge; custom icons are
/// printed directly on the folder front.
class FolderArtwork extends StatelessWidget {
  const FolderArtwork({super.key, required this.color, this.icon});
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: folderArtworkAspectRatio,
    child: CustomPaint(
      painter: _FolderPainter(color),
      child: LayoutBuilder(
        builder:
            (context, box) => Padding(
              padding: EdgeInsets.only(top: box.maxHeight * .16),
              child: Center(
                child:
                    icon == null
                        ? null
                        : Icon(
                          icon,
                          size: box.maxWidth * .23,
                          color: Colors.white.withValues(alpha: .65),
                        ),
              ),
            ),
      ),
    ),
  );
}

class _FolderPainter extends CustomPainter {
  const _FolderPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 120, size.height / 108);
    final back =
        Path()
          ..moveTo(2, 99)
          ..lineTo(2, 14)
          ..quadraticBezierTo(2, 4, 12, 4)
          ..lineTo(34, 4)
          ..cubicTo(43, 4, 46, 13, 53, 13)
          ..lineTo(107, 13)
          ..quadraticBezierTo(118, 13, 118, 25)
          ..lineTo(118, 99)
          ..close();
    canvas.drawPath(
      back,
      Paint()..color = Color.lerp(color, Colors.black, .23)!,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(4, 20, 112, 83),
        const Radius.circular(9),
      ),
      Paint()..color = Color.lerp(color, Colors.white, .23)!,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(2, 25, 116, 80),
        const Radius.circular(9),
      ),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(color, Colors.white, .13)!, color],
        ).createShader(const Rect.fromLTWH(2, 25, 116, 80)),
    );
    canvas.drawPath(
      back,
      Paint()
        ..color = Colors.white.withValues(alpha: .15)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FolderPainter oldDelegate) => oldDelegate.color != color;
}

class EmptyFolderArtwork extends StatelessWidget {
  const EmptyFolderArtwork({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 220,
    height: 200,
    child: Stack(
      children: [
        Positioned(
          top: 6,
          left: 66,
          child: Transform.rotate(
            angle: -.13,
            child: Container(
              width: 100,
              height: 120,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xff8db9cf),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xffdfd498), width: 3),
              ),
              child: const Icon(
                Icons.notes_rounded,
                size: 54,
                color: Color(0xfff4e8ad),
              ),
            ),
          ),
        ),
        const Positioned(
          bottom: 0,
          left: 20,
          right: 20,
          child: FolderArtwork(
            color: Color(0xff964b45),
            icon: Icons.sentiment_satisfied_alt,
          ),
        ),
        const Positioned(
          left: 2,
          top: 58,
          child: Icon(Icons.auto_awesome, color: Color(0xffdfd498)),
        ),
        const Positioned(
          right: 2,
          top: 25,
          child: Icon(Icons.add, color: Color(0xffdfd498)),
        ),
      ],
    ),
  );
}
