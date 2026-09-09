import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../data/notebook_element.dart';
import 'notebook_shape_painter.dart';

/// Screen-space placement: the controls never scale with the notebook page.
Rect notebookSelectionToolbarRect(
  Rect selection,
  Size viewport, {
  double bottomInset = 0,
  double bottomClearance = 0,
}) {
  final width = math.min(430.0, math.max(0.0, viewport.width - 16));
  const height = 48.0, gap = 20.0;
  final bottom = math.max(8.0, viewport.height - bottomInset - 8);
  final above = selection.top - gap - height,
      below = selection.bottom + gap + bottomClearance;
  final preferBelow = selection.center.dy < bottom / 2;
  double y;
  if (preferBelow && below + height <= bottom) {
    y = below;
  } else if (!preferBelow && above >= 8) {
    y = above;
  } else if (above >= 8) {
    y = above;
  } else if (below + height <= bottom) {
    y = below;
  } else {
    y = preferBelow ? bottom - height : 8;
  }
  return Rect.fromLTWH(
    (selection.center.dx - width / 2).clamp(
      8.0,
      math.max(8.0, viewport.width - width - 8),
    ),
    y.clamp(8.0, math.max(8.0, bottom - height)),
    width,
    height,
  );
}

class NotebookSelectionToolbar extends StatelessWidget {
  const NotebookSelectionToolbar({
    super.key,
    required this.element,
    required this.onAction,
  });
  final NotebookElement element;
  final ValueChanged<String> onAction;
  @override
  Widget build(BuildContext context) {
    final item = element;
    final connector = item is ShapeElement && isNotebookConnector(item.shape);
    final color =
        item is TextElement
            ? notebookColor(item.color)
            : item is ShapeElement
            ? notebookColor(item.strokeColor)
            : Colors.white;
    final controls = <(String, String, Widget)>[
      if (item is TextElement || item is ShapeElement)
        (
          'color',
          'Selection color',
          Container(
            width: 21,
            height: 21,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white54),
            ),
          ),
        ),
      if (item is TextElement) ...[
        (
          'size',
          'Selection font size',
          Text(
            '${item.fontSize.round()}',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ('font', 'Selection font', const Icon(Icons.font_download_outlined)),
        ('edit', 'Edit text', const Icon(Icons.keyboard_outlined)),
      ],
      if (item is ShapeElement) ...[
        ('stroke', 'Selection stroke settings', const Icon(Icons.line_weight)),
        if (connector) ...[
          ('pattern', 'Line pattern', const Icon(Icons.horizontal_rule)),
          (
            'connector',
            'Connector type',
            SizedBox.square(
              dimension: 22,
              child: CustomPaint(
                painter: NotebookShapePainter(
                  ShapeElement(
                    id: 'icon',
                    shape: item.shape,
                    x: 0,
                    y: 0,
                    width: 1,
                    height: 1,
                    zIndex: 0,
                    strokeWidth: 1.6,
                    strokeColor: '#FFFFFF',
                  ),
                ),
              ),
            ),
          ),
          ('arrows', 'Arrowheads', const Icon(Icons.arrow_forward)),
        ] else ...[
          ('duplicate', 'Duplicate', const Icon(Icons.control_point_duplicate)),
          ('rotate', 'Rotate 15°', const Icon(Icons.rotate_right)),
        ],
      ],
      if (item is! TextElement && item is! ShapeElement) ...[
        ('copy', 'Copy', const Icon(Icons.copy_outlined)),
        ('duplicate', 'Duplicate', const Icon(Icons.control_point_duplicate)),
      ],
      (
        'delete',
        'Delete selected',
        const Icon(Icons.delete_outline, color: Color(0xFFFF655A)),
      ),
      ('more', 'Selection options', const Icon(Icons.more_horiz)),
    ];
    return Material(
      key: const ValueKey('notebook_floating_selection'),
      color: const Color(0xFF252628),
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: IconTheme(
        data: const IconThemeData(color: Colors.white, size: 22),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Row(
            children: [
              for (final control in controls)
                Expanded(
                  child: IconButton(
                    key: ValueKey('notebook_selection_${control.$1}'),
                    tooltip: control.$2,
                    padding: EdgeInsets.zero,
                    color: Colors.white,
                    onPressed: () => onAction(control.$1),
                    icon: control.$3,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
