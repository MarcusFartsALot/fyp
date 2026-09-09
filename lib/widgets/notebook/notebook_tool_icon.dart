import 'package:flutter/material.dart';
import '../../data/notebook_element.dart';
import '../../data/notebook_ink_style.dart';

String notebookToolLabel(
  NotebookTool tool, [
  NotebookPenStyle pen = NotebookPenStyle.fountain,
]) => switch (tool) {
  NotebookTool.pen => pen.label,
  NotebookTool.pencil => 'Standard Pencil',
  NotebookTool.highlighter => 'Highlighter',
  NotebookTool.eraser => 'Eraser',
  NotebookTool.select => 'Select',
  NotebookTool.text => 'Text',
  NotebookTool.image => 'Images',
  NotebookTool.shape => 'Shapes',
  NotebookTool.element => 'Elements',
  NotebookTool.laser => 'Laser Pointer',
};

class NotebookToolIcon extends StatelessWidget {
  const NotebookToolIcon(
    this.tool, {
    super.key,
    this.size = 24,
    this.color,
    this.pen = NotebookPenStyle.fountain,
  });
  final NotebookTool tool;
  final double size;
  final Color? color;
  final NotebookPenStyle pen;

  @override
  Widget build(BuildContext context) {
    final ink =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    if (tool == NotebookTool.pen ||
        tool == NotebookTool.eraser ||
        tool == NotebookTool.highlighter) {
      return SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _NibIconPainter(tool, pen, ink)),
      );
    }
    return Icon(
      switch (tool) {
        NotebookTool.pencil => Icons.edit_outlined,
        NotebookTool.select => Icons.highlight_alt_outlined,
        NotebookTool.text => Icons.text_fields_rounded,
        NotebookTool.image => Icons.image_outlined,
        NotebookTool.shape => Icons.category_outlined,
        NotebookTool.element => Icons.emoji_emotions_outlined,
        NotebookTool.laser => Icons.highlight_rounded,
        _ => Icons.edit_outlined,
      },
      size: size,
      color: ink,
    );
  }
}

class _NibIconPainter extends CustomPainter {
  const _NibIconPainter(this.tool, this.pen, this.color);
  final NotebookTool tool;
  final NotebookPenStyle pen;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24);
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
    final path = Path();
    if (tool == NotebookTool.eraser) {
      path.moveTo(3, 15);
      path.lineTo(14, 3);
      path.lineTo(22, 10);
      path.lineTo(12, 21);
      path.lineTo(9, 21);
      path.close();
      canvas.drawPath(path, paint);
      canvas.drawLine(const Offset(7, 11), const Offset(15, 18), paint);
    } else if (tool == NotebookTool.highlighter) {
      path.moveTo(8, 12);
      path.lineTo(15, 3);
      path.lineTo(22, 9);
      path.lineTo(15, 17);
      path.close();
      canvas.drawPath(path, paint);
      path.reset();
      path.moveTo(8, 12);
      path.lineTo(5, 16);
      path.lineTo(9, 20);
      path.lineTo(15, 17);
      canvas.drawPath(path, paint);
      canvas.drawLine(
        const Offset(4, 20),
        const Offset(8, 20),
        paint..strokeWidth = 3,
      );
      canvas.drawLine(
        const Offset(13, 22),
        const Offset(22, 22),
        paint..strokeWidth = 1.5,
      );
    } else if (pen == NotebookPenStyle.fountain) {
      path.moveTo(3, 21);
      path.lineTo(6, 9);
      path.lineTo(14, 5);
      path.lineTo(19, 10);
      path.lineTo(15, 18);
      path.close();
      canvas.drawPath(path, paint);
      canvas.drawLine(const Offset(3, 21), const Offset(11, 13), paint);
      canvas.drawCircle(const Offset(12, 12), 1.4, paint);
      canvas.drawLine(const Offset(14, 5), const Offset(17, 2), paint);
      canvas.drawLine(const Offset(19, 10), const Offset(22, 7), paint);
    } else if (pen == NotebookPenStyle.ball) {
      path.moveTo(3, 21);
      path.lineTo(5, 15);
      path.lineTo(17, 3);
      path.quadraticBezierTo(23, 3, 21, 7);
      path.lineTo(9, 19);
      path.close();
      canvas.drawPath(path, paint);
      canvas.drawLine(const Offset(5, 15), const Offset(9, 19), paint);
    } else {
      path.moveTo(9, 15);
      path.cubicTo(10, 9, 19, 1, 22, 2);
      path.cubicTo(23, 5, 16, 14, 12, 17);
      path.close();
      canvas.drawPath(path, paint);
      path.reset();
      path.moveTo(10, 16);
      path.cubicTo(3, 13, 8, 21, 2, 22);
      path.cubicTo(9, 24, 15, 20, 10, 16);
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NibIconPainter oldDelegate) =>
      oldDelegate.tool != tool ||
      oldDelegate.pen != pen ||
      oldDelegate.color != color;
}
