import 'package:flutter/material.dart';

import '../../data/notebook_element.dart';
import '../../theme/app_theme.dart';

class NotebookToolbar extends StatelessWidget {
  const NotebookToolbar({
    super.key,
    required this.tool,
    required this.color,
    required this.canUndo,
    required this.canRedo,
    required this.hasSelection,
    required this.onToolChanged,
    required this.onColorChanged,
    required this.onUndo,
    required this.onRedo,
    required this.onDelete,
    required this.onZoomIn,
    required this.onZoomOut,
    this.onPagesPressed,
    this.showHistoryActions = true,
  });

  final NotebookTool tool;
  final Color color;
  final bool canUndo;
  final bool canRedo;
  final bool hasSelection;
  final ValueChanged<NotebookTool> onToolChanged;
  final ValueChanged<Color> onColorChanged;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback? onDelete;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback? onPagesPressed;
  final bool showHistoryActions;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.surfaceOf(context),
        elevation: 0,
        shape: Border(
          bottom: BorderSide(color: AppColors.borderOf(context)),
        ),
        child: SizedBox(
          height: 58,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            children: [
              if (onPagesPressed != null) ...[
                IconButton.filledTonal(
                  key: const ValueKey('notebook_pages_button'),
                  tooltip: 'Pages',
                  onPressed: onPagesPressed,
                  icon: const Icon(Icons.view_sidebar_outlined),
                ),
                const VerticalDivider(),
              ],
              _toolButton(
                  NotebookTool.select, Icons.near_me_outlined, 'Select'),
              _toolButton(NotebookTool.pen, Icons.draw_outlined, 'Pen'),
              _toolButton(NotebookTool.pencil, Icons.edit_outlined, 'Pencil'),
              _toolButton(
                NotebookTool.highlighter,
                Icons.border_color_outlined,
                'Highlighter',
              ),
              _toolButton(
                NotebookTool.eraser,
                Icons.auto_fix_normal_outlined,
                'Eraser',
              ),
              _toolButton(NotebookTool.text, Icons.text_fields, 'Text'),
              _toolButton(NotebookTool.image, Icons.image_outlined, 'Image'),
              _toolButton(NotebookTool.shape, Icons.crop_square, 'Shape'),
              const VerticalDivider(),
              ...[
                Colors.black,
                const Color(0xFFD32F2F),
                const Color(0xFF1565C0),
                const Color(0xFFFFEB3B),
              ].map((choice) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: InkWell(
                      onTap: () => onColorChanged(choice),
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        width: 32,
                        height: 32,
                        margin: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: choice,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: color == choice
                                ? Theme.of(context).colorScheme.primary
                                : Colors.grey,
                            width: color == choice ? 3 : 1,
                          ),
                        ),
                      ),
                    ),
                  )),
              const VerticalDivider(),
              if (showHistoryActions) ...[
                IconButton(
                  tooltip: 'Undo',
                  onPressed: canUndo ? onUndo : null,
                  icon: const Icon(Icons.undo),
                ),
                IconButton(
                  tooltip: 'Redo',
                  onPressed: canRedo ? onRedo : null,
                  icon: const Icon(Icons.redo),
                ),
              ],
              IconButton(
                tooltip: 'Delete selected element',
                onPressed: hasSelection ? onDelete : null,
                icon: const Icon(Icons.delete_outline),
              ),
              IconButton(
                tooltip: 'Zoom out',
                onPressed: onZoomOut,
                icon: const Icon(Icons.zoom_out),
              ),
              IconButton(
                tooltip: 'Zoom in',
                onPressed: onZoomIn,
                icon: const Icon(Icons.zoom_in),
              ),
            ],
          ),
        ),
      );

  Widget _toolButton(NotebookTool value, IconData icon, String tooltip) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: IconButton.filledTonal(
          tooltip: tooltip,
          isSelected: tool == value,
          onPressed: () => onToolChanged(value),
          icon: Icon(icon),
        ),
      );
}
