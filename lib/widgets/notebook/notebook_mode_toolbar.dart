import 'package:flutter/material.dart';
import '../../data/notebook_element.dart';
import '../../data/notebook_annotation_options.dart';
import '../../theme/app_theme.dart';
import 'notebook_tool_icon.dart';
import 'notebook_shape_painter.dart';

class NotebookModeToolbar extends StatelessWidget {
  const NotebookModeToolbar({
    super.key,
    required this.tool,
    required this.text,
    required this.shape,
    required this.eraser,
    required this.onReadOnly,
    required this.onAction,
    required this.onEraserSize,
    required this.onShapeKind,
  });
  final NotebookTool tool;
  final TextElement text;
  final ShapeElement shape;
  final NotebookEraserOptions eraser;
  final VoidCallback onReadOnly;
  final ValueChanged<String> onAction, onShapeKind;
  final ValueChanged<double> onEraserSize;
  Widget _button(
    String label,
    IconData icon,
    String action, {
    bool selected = false,
  }) => IconButton(
    key: ValueKey('notebook_action_$action'),
    tooltip: label,
    isSelected: selected,
    onPressed: () => onAction(action),
    icon: Icon(icon, size: 23),
  );
  @override
  Widget build(BuildContext context) {
    if (tool == NotebookTool.shape) {
      return _NotebookShapesToolbar(
        shape: shape,
        onReadOnly: onReadOnly,
        onAction: onAction,
        onShapeKind: onShapeKind,
      );
    }
    return Material(
      color: AppColors.surfaceOf(context),
      child: SizedBox(
        key: const ValueKey('notebook_annotation_toolbar'),
        height: 54,
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('notebook_exit_annotation'),
              tooltip: 'Back to Read Only',
              onPressed: onReadOnly,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(height: 28, child: VerticalDivider(width: 1)),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (tool == NotebookTool.eraser) ...[
                      IconButton(
                        key: const ValueKey('notebook_eraser_type'),
                        tooltip: 'Eraser Type',
                        onPressed: () => onAction('eraser_type'),
                        icon: const NotebookToolIcon(NotebookTool.eraser),
                      ),
                      _button(
                        'Advanced eraser settings',
                        Icons.tune,
                        'eraser_advanced',
                      ),
                      for (var i = 0; i < eraser.sizes.length; i++)
                        IconButton(
                          key: ValueKey('notebook_eraser_size_$i'),
                          tooltip: '${['Small', 'Medium', 'Large'][i]} eraser',
                          onPressed: () => onEraserSize(eraser.sizes[i]),
                          icon: Container(
                            width: 12 + i * 8.0,
                            height: 12 + i * 8.0,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.secondaryTextOf(
                                context,
                              ).withValues(alpha: .2),
                              border: Border.all(
                                color:
                                    (eraser.size - eraser.sizes[i]).abs() < .01
                                        ? Theme.of(context).colorScheme.primary
                                        : IconTheme.of(context).color ??
                                            AppColors.borderOf(context),
                                width:
                                    (eraser.size - eraser.sizes[i]).abs() < .01
                                        ? 3
                                        : 1,
                              ),
                            ),
                          ),
                        ),
                    ],
                    if (tool == NotebookTool.text) ...[
                      IconButton(
                        key: const ValueKey('notebook_text_color'),
                        tooltip: 'Text Color',
                        onPressed: () => onAction('text_color'),
                        icon: Container(
                          width: 23,
                          height: 23,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: notebookColor(text.color),
                            border: Border.all(
                              color: AppColors.secondaryTextOf(context),
                            ),
                          ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('notebook_text_size'),
                        onPressed: () => onAction('text_size'),
                        child: Row(
                          children: [
                            Text('${text.fontSize.round()}'),
                            Icon(
                              Icons.keyboard_arrow_down,
                              size: 16,
                              color: IconTheme.of(context).color,
                            ),
                          ],
                        ),
                      ),
                      _button(
                        'Font',
                        Icons.font_download_outlined,
                        'text_font',
                      ),
                      _button('Text Format', Icons.format_bold, 'text_format'),
                      _button(
                        'Text Box Style',
                        Icons.crop_square_rounded,
                        'text_box',
                      ),
                      _button(
                        text.locked ? 'Unpin text box' : 'Pin text box',
                        text.locked ? Icons.push_pin : Icons.push_pin_outlined,
                        'text_pin',
                        selected: text.locked,
                      ),
                    ],
                    if (tool == NotebookTool.element) ...[
                      _button(
                        'Elements',
                        Icons.emoji_emotions_outlined,
                        'elements',
                      ),
                      const Text('Choose a reusable element'),
                    ],
                    if (tool == NotebookTool.image) ...[
                      _button(
                        'Insert image',
                        Icons.add_photo_alternate_outlined,
                        'image',
                      ),
                      const Text('Select, move or resize an image'),
                    ],
                    if (tool == NotebookTool.select)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'Tap an object to select it',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NotebookTextEditingBar extends StatelessWidget {
  const NotebookTextEditingBar({
    super.key,
    required this.text,
    required this.onChanged,
    required this.onSave,
    required this.onCancel,
  });
  final TextElement text;
  final ValueChanged<TextElement> onChanged;
  final VoidCallback onSave, onCancel;
  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surfaceOf(context),
    child: Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in [
                  (
                    'Bold',
                    Icons.format_bold,
                    text.bold,
                    () => onChanged(text.copyWith(bold: !text.bold)),
                  ),
                  (
                    'Italic',
                    Icons.format_italic,
                    text.italic,
                    () => onChanged(text.copyWith(italic: !text.italic)),
                  ),
                  (
                    'Underline',
                    Icons.format_underline,
                    text.underline,
                    () => onChanged(text.copyWith(underline: !text.underline)),
                  ),
                  (
                    'Strikethrough',
                    Icons.format_strikethrough,
                    text.strikethrough,
                    () => onChanged(
                      text.copyWith(strikethrough: !text.strikethrough),
                    ),
                  ),
                ])
                  IconButton(
                    tooltip: item.$1,
                    isSelected: item.$3,
                    onPressed: item.$4,
                    icon: Icon(item.$2),
                  ),
                IconButton(
                  tooltip: 'Text alignment',
                  onPressed:
                      () => onChanged(
                        text.copyWith(
                          alignment: switch (text.alignment) {
                            'left' => 'center',
                            'center' => 'right',
                            _ => 'left',
                          },
                        ),
                      ),
                  icon: Icon(switch (text.alignment) {
                    'center' => Icons.format_align_center,
                    'right' => Icons.format_align_right,
                    _ => Icons.format_align_left,
                  }),
                ),
                IconButton(
                  tooltip: 'Bulleted list',
                  isSelected: text.listStyle == 'bulleted',
                  onPressed:
                      () => onChanged(
                        text.copyWith(
                          listStyle:
                              text.listStyle == 'bulleted'
                                  ? 'none'
                                  : 'bulleted',
                        ),
                      ),
                  icon: const Icon(Icons.format_list_bulleted),
                ),
                IconButton(
                  tooltip: 'Numbered list',
                  isSelected: text.listStyle == 'numbered',
                  onPressed:
                      () => onChanged(
                        text.copyWith(
                          listStyle:
                              text.listStyle == 'numbered'
                                  ? 'none'
                                  : 'numbered',
                        ),
                      ),
                  icon: const Icon(Icons.format_list_numbered),
                ),
              ],
            ),
          ),
        ),
        TextButton(onPressed: onCancel, child: const Text('Cancel')),
        TextButton(onPressed: onSave, child: const Text('Save')),
      ],
    ),
  );
}

class _NotebookShapesToolbar extends StatelessWidget {
  const _NotebookShapesToolbar({
    required this.shape,
    required this.onReadOnly,
    required this.onAction,
    required this.onShapeKind,
  });
  final ShapeElement shape;
  final VoidCallback onReadOnly;
  final ValueChanged<String> onAction, onShapeKind;

  Widget _shapeButton(BuildContext context, String kind, double width) =>
      SizedBox(
        width: width,
        height: 50,
        child: IconButton(
          key: ValueKey('notebook_shape_$kind'),
          tooltip: notebookShapeLabel(kind),
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            backgroundColor:
                shape.shape == kind
                    ? Theme.of(context).colorScheme.primaryContainer
                    : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: () => onShapeKind(kind),
          icon: SizedBox.square(
            dimension: 22,
            child: CustomPaint(
              painter: NotebookShapePainter(
                ShapeElement(
                  id: 'icon',
                  shape: kind,
                  x: 0,
                  y: 0,
                  width: 1,
                  height: 1,
                  zIndex: 0,
                  strokeWidth: 1.5,
                  strokeColor: notebookColorHex(
                    shape.shape == kind
                        ? Theme.of(context).colorScheme.onSurface
                        : IconTheme.of(context).color ??
                            Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surfaceOf(context),
    child: SizedBox(
      key: const ValueKey('notebook_annotation_toolbar'),
      height: 54,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cell = (constraints.maxWidth - 14) / 9;
          Widget action(
            String label,
            IconData icon,
            VoidCallback tap,
            String key,
          ) => SizedBox(
            width: cell,
            child: IconButton(
              key: ValueKey(key),
              tooltip: label,
              padding: EdgeInsets.zero,
              onPressed: tap,
              icon: Icon(icon, size: 23),
            ),
          );
          return Row(
            children: [
              action(
                'Back to Read Only',
                Icons.arrow_back_rounded,
                onReadOnly,
                'notebook_exit_annotation',
              ),
              const SizedBox(height: 28, child: VerticalDivider(width: 7)),
              Row(
                key: const ValueKey('notebook_connectors'),
                children: [
                  for (final kind in notebookShapeKinds.where(
                    isNotebookConnector,
                  ))
                    _shapeButton(context, kind, cell),
                ],
              ),
              const SizedBox(
                key: ValueKey('notebook_shapes_divider'),
                height: 28,
                child: VerticalDivider(width: 7),
              ),
              SizedBox(
                width: cell * 3,
                child: SingleChildScrollView(
                  key: const ValueKey('notebook_scrollable_shapes'),
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final kind in notebookShapeKinds.where(
                        (k) => !isNotebookConnector(k),
                      ))
                        _shapeButton(context, kind, cell),
                    ],
                  ),
                ),
              ),
              action(
                'Stroke Settings',
                Icons.line_weight,
                () => onAction('shape_stroke'),
                'notebook_action_shape_stroke',
              ),
              action(
                'Shape Color',
                Icons.color_lens_outlined,
                () => onAction('shape_color'),
                'notebook_action_shape_color',
              ),
            ],
          );
        },
      ),
    ),
  );
}
