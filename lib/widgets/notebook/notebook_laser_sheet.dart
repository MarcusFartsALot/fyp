import 'package:flutter/material.dart';
import '../../data/notebook_annotation_options.dart';
import 'notebook_tool_sheets.dart';

const notebookLaserRed = Color(0xFFFF3B30);

class NotebookLaserSheet extends StatefulWidget {
  const NotebookLaserSheet({
    super.key,
    required this.mode,
    required this.onChanged,
  });
  final NotebookLaserMode mode;
  final ValueChanged<NotebookLaserMode> onChanged;
  @override
  State<NotebookLaserSheet> createState() => _NotebookLaserSheetState();
}

class _NotebookLaserSheetState extends State<NotebookLaserSheet> {
  late var _mode = widget.mode;
  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Laser Pointer',
    children: [
      Row(
        children: [
          for (final mode in NotebookLaserMode.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Material(
                  color:
                      _mode == mode
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    key: ValueKey('notebook_laser_mode_${mode.name}'),
                    borderRadius: BorderRadius.circular(24),
                    onTap: () {
                      setState(() => _mode = mode);
                      widget.onChanged(mode);
                    },
                    child: Semantics(
                      selected: _mode == mode,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Column(
                          children: [
                            SizedBox(
                              width: 40,
                              height: 30,
                              child: CustomPaint(
                                painter: NotebookLaserPreview(mode),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              mode == NotebookLaserMode.dot ? 'Dot' : 'Line',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ],
  );
}

class NotebookLaserPreview extends CustomPainter {
  const NotebookLaserPreview(this.mode);
  final NotebookLaserMode mode;
  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = notebookLaserRed
          ..strokeCap = StrokeCap.round;
    if (mode == NotebookLaserMode.dot) {
      canvas.drawCircle(
        size.center(Offset.zero),
        8,
        Paint()
          ..color = notebookLaserRed.withValues(alpha: .3)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawCircle(size.center(Offset.zero), 3, paint);
    } else {
      final path =
          Path()
            ..moveTo(size.width * .2, size.height * .4)
            ..quadraticBezierTo(
              size.width * .5,
              size.height * .8,
              size.width * .8,
              size.height * .35,
            );
      canvas.drawPath(
        path,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(NotebookLaserPreview oldDelegate) =>
      oldDelegate.mode != mode;
}
