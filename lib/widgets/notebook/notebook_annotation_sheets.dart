import 'package:flutter/material.dart';
import '../../data/notebook_element.dart';
import '../../data/notebook_annotation_options.dart';
import 'notebook_shape_painter.dart';
import 'notebook_text_editor.dart';
import 'notebook_tool_icon.dart';
import 'notebook_tool_sheets.dart';

class NotebookEraserSheet extends StatefulWidget {
  const NotebookEraserSheet({
    super.key,
    required this.options,
    required this.onChanged,
    required this.onClearPage,
    this.advanced = false,
  });
  final NotebookEraserOptions options;
  final ValueChanged<NotebookEraserOptions> onChanged;
  final VoidCallback onClearPage;
  final bool advanced;
  @override
  State<NotebookEraserSheet> createState() => _NotebookEraserSheetState();
}

class _NotebookEraserSheetState extends State<NotebookEraserSheet> {
  late var _options = widget.options;
  void _change(NotebookEraserOptions value) {
    setState(() => _options = value);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: widget.advanced ? 'Advanced Settings' : 'Eraser Type',
    children: [
      if (!widget.advanced) ...[
        Row(
          children: [
            for (final mode in NotebookEraserMode.values)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: InkWell(
                    key: ValueKey('notebook_eraser_mode_${mode.name}'),
                    onTap:
                        () => _change(
                          _options.copyWith(
                            mode: mode,
                            size: mode == NotebookEraserMode.precision ? 8 : 24,
                          ),
                        ),
                    borderRadius: BorderRadius.circular(22),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 24,
                        horizontal: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _options.mode == mode ? Colors.white12 : null,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Column(
                        children: [
                          NotebookToolIcon(
                            NotebookTool.eraser,
                            size: 30,
                            color:
                                _options.mode == mode
                                    ? const Color(0xFF58B8E8)
                                    : Colors.white70,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            mode.label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text(switch (_options.mode) {
          NotebookEraserMode.precision =>
            'A small tip for accurate cuts in crowded handwriting',
          NotebookEraserMode.standard =>
            'Erase the touched parts of a stroke and keep the remaining ink',
          NotebookEraserMode.stroke =>
            'Remove an entire ink stroke when you touch any part of it',
        }, style: const TextStyle(color: Colors.white60, height: 1.5)),
        const SizedBox(height: 16),
      ],
      if (widget.advanced) ...[
        const AnnotationSection('ERASER FILTER'),
        AnnotationGroup(
          children: [
            SwitchListTile(
              title: const Text('Pen'),
              secondary: const NotebookToolIcon(NotebookTool.pen),
              value: _options.erasePen,
              onChanged: (v) => _change(_options.copyWith(erasePen: v)),
            ),
            SwitchListTile(
              title: const Text('Pencil'),
              secondary: const NotebookToolIcon(NotebookTool.pencil),
              value: _options.erasePencil,
              onChanged: (v) => _change(_options.copyWith(erasePencil: v)),
            ),
            SwitchListTile(
              title: const Text('Highlighter'),
              secondary: const NotebookToolIcon(NotebookTool.highlighter),
              value: _options.eraseHighlighter,
              onChanged: (v) => _change(_options.copyWith(eraseHighlighter: v)),
            ),
            ListTile(
              title: const Text('Select all'),
              onTap:
                  () => _change(
                    _options.copyWith(
                      erasePen: true,
                      erasePencil: true,
                      eraseHighlighter: true,
                    ),
                  ),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'The eraser ignores ink from tools that are turned off',
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ),
        AnnotationGroup(
          children: [
            ListTile(
              key: const ValueKey('notebook_clear_page'),
              title: const Text(
                'Clear Page',
                style: TextStyle(color: Colors.redAccent),
              ),
              onTap: () {
                Navigator.pop(context);
                widget.onClearPage();
              },
            ),
            SwitchListTile(
              title: const Text('Auto-Deselect'),
              subtitle: const Text(
                'Return to your last writing tool after erasing',
              ),
              value: _options.autoDeselect,
              onChanged: (v) => _change(_options.copyWith(autoDeselect: v)),
            ),
          ],
        ),
      ],
      AnnotationSlider(
        label: 'Eraser size',
        value: _options.size,
        min: 2,
        max: 60,
        onChanged: (v) => _change(_options.copyWith(size: v.roundToDouble())),
      ),
    ],
  );
}

class NotebookTextSettingsSheet extends StatefulWidget {
  const NotebookTextSettingsSheet({
    super.key,
    required this.text,
    required this.section,
    required this.onChanged,
  });
  final TextElement text;
  final String section;
  final ValueChanged<TextElement> onChanged;
  @override
  State<NotebookTextSettingsSheet> createState() =>
      _NotebookTextSettingsSheetState();
}

class _NotebookTextSettingsSheetState extends State<NotebookTextSettingsSheet> {
  late TextElement _text = widget.text;
  bool _advanced = false;
  void _change(TextElement value) {
    setState(() => _text = value);
    widget.onChanged(value);
  }

  void _box(NotebookTextBoxStyle style) =>
      _change(_text.copyWith(boxStyle: style));
  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: switch (widget.section) {
      'font' => 'Font',
      'size' => 'Font Size',
      'format' => 'Text Format',
      _ => 'Text Box Style',
    },
    children: [
      if (widget.section == 'font')
        AnnotationGroup(
          children: [
            for (final font in [
              ('Modern', 'Roboto'),
              ('Classic', 'serif'),
              ('Technical', 'monospace'),
            ])
              ListTile(
                key: ValueKey('notebook_font_${font.$1}'),
                title: Text(
                  font.$1,
                  style: TextStyle(
                    fontFamily: notebookFontFamily(font.$2),
                    fontSize: 20,
                  ),
                ),
                trailing:
                    _text.fontFamily == font.$2
                        ? const Icon(Icons.check, color: Color(0xFF58B8E8))
                        : null,
                onTap: () => _change(_text.copyWith(fontFamily: font.$2)),
              ),
          ],
        ),
      if (widget.section == 'size') ...[
        Row(
          children: [
            SizedBox(
              width: 56,
              child: Text(
                '${_text.fontSize.round()} pt',
                textAlign: TextAlign.center,
              ),
            ),
            Expanded(
              child: Slider(
                key: const ValueKey('notebook_font_size_slider'),
                value: _text.fontSize.clamp(8, 96),
                min: 8,
                max: 96,
                onChanged:
                    (v) => _change(_text.copyWith(fontSize: v.roundToDouble())),
              ),
            ),
            IconButton(
              key: const ValueKey('notebook_font_smaller'),
              tooltip: 'Smaller text',
              onPressed:
                  _text.fontSize > 8
                      ? () =>
                          _change(_text.copyWith(fontSize: _text.fontSize - 1))
                      : null,
              icon: const Icon(Icons.remove),
            ),
            IconButton(
              key: const ValueKey('notebook_font_larger'),
              tooltip: 'Larger text',
              onPressed:
                  _text.fontSize < 96
                      ? () =>
                          _change(_text.copyWith(fontSize: _text.fontSize + 1))
                      : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          'Your next idea',
          textAlign: TextAlign.center,
          style: notebookTextStyle(_text).copyWith(color: Colors.white),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
      ],
      if (widget.section == 'format') ...[
        AnnotationGroup(
          children: [
            ListTile(
              title: const Text('Text box heading'),
              trailing: DropdownButton<int>(
                value:
                    _text.paragraphHeadings.isEmpty ? _text.headingLevel : null,
                hint: const Text('Mixed'),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('Body text')),
                  for (var level = 1; level <= 3; level++)
                    DropdownMenuItem(
                      value: level,
                      child: Text('Heading $level'),
                    ),
                ],
                onChanged: (level) {
                  if (level == null) return;
                  _change(
                    _text.copyWith(
                      headingLevel: level,
                      paragraphHeadings: const {},
                      listStyle: level == 0 ? null : 'none',
                    ),
                  );
                },
              ),
            ),
            SwitchListTile(
              title: const Text('Bold'),
              value: _text.bold,
              onChanged: (v) => _change(_text.copyWith(bold: v)),
            ),
            SwitchListTile(
              title: const Text('Italic'),
              value: _text.italic,
              onChanged: (v) => _change(_text.copyWith(italic: v)),
            ),
            SwitchListTile(
              title: const Text('Underline'),
              value: _text.underline,
              onChanged: (v) => _change(_text.copyWith(underline: v)),
            ),
            SwitchListTile(
              title: const Text('Strikethrough'),
              value: _text.strikethrough,
              onChanged: (v) => _change(_text.copyWith(strikethrough: v)),
            ),
          ],
        ),
        const AnnotationSection('ALIGNMENT'),
        Wrap(
          spacing: 8,
          children: [
            for (final align in ['left', 'center', 'right', 'justify'])
              ChoiceChip(
                label: Text(align),
                selected: _text.alignment == align,
                onSelected: (_) => _change(_text.copyWith(alignment: align)),
              ),
          ],
        ),
        const AnnotationSection('LIST'),
        Wrap(
          spacing: 8,
          children: [
            for (final list in ['none', 'bulleted', 'numbered'])
              ChoiceChip(
                label: Text(list),
                selected: _text.listStyle == list,
                onSelected: (_) => _change(_text.copyWith(listStyle: list)),
              ),
          ],
        ),
      ],
      if (widget.section == 'box') ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Presets')),
            ButtonSegment(value: true, label: Text('Advanced')),
          ],
          selected: {_advanced},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _advanced = v.first),
        ),
        const SizedBox(height: 20),
        if (!_advanced)
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final color in <String?>[
                null,
                '#393F49',
                '#B3FF55',
                '#FFDDD2',
                '#FFFFFF',
                '#FF5555',
                '#FFFF55',
                '#EDF8FF',
                '#526382',
              ])
                InkWell(
                  key: ValueKey('notebook_text_box_${color ?? 'none'}'),
                  onTap:
                      () => _box(
                        NotebookTextBoxStyle(
                          background: color,
                          padding: color == null ? 4 : 10,
                          cornerRadius: color == null ? 0 : 8,
                        ),
                      ),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color:
                          color == null
                              ? Colors.transparent
                              : notebookColor(color),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color:
                            _text.boxStyle.background == color
                                ? const Color(0xFF58B8E8)
                                : Colors.white24,
                        width: 2,
                      ),
                    ),
                    child:
                        color == null
                            ? const Icon(Icons.format_color_reset)
                            : null,
                  ),
                ),
            ],
          ),
        if (_advanced)
          AnnotationGroup(
            children: [
              SwitchListTile(
                title: const Text('Background fill'),
                value: _text.boxStyle.background != null,
                onChanged:
                    (v) => _box(
                      _text.boxStyle.copyWith(
                        background: '#FFFFFF',
                        clearBackground: !v,
                      ),
                    ),
              ),
              ListTile(
                title: const Text('Background color'),
                trailing: const Icon(Icons.chevron_right),
                onTap:
                    () => showNotebookSheet<void>(
                      context,
                      NotebookColorSheet(
                        title: 'Background Color',
                        color: notebookColor(
                          _text.boxStyle.background ?? '#FFFFFF',
                        ),
                        history: const [],
                        onChanged:
                            (c) => _box(
                              _text.boxStyle.copyWith(
                                background: notebookColorHex(c),
                              ),
                            ),
                      ),
                    ),
              ),
              ListTile(
                title: const Text('Border color'),
                trailing: const Icon(Icons.chevron_right),
                onTap:
                    () => showNotebookSheet<void>(
                      context,
                      NotebookColorSheet(
                        title: 'Border Color',
                        color: notebookColor(_text.boxStyle.borderColor),
                        history: const [],
                        onChanged:
                            (c) => _box(
                              _text.boxStyle.copyWith(
                                borderColor: notebookColorHex(c),
                              ),
                            ),
                      ),
                    ),
              ),
              AnnotationSlider(
                label: 'Border width',
                value: _text.boxStyle.borderWidth,
                min: 0,
                max: 8,
                onChanged: (v) => _box(_text.boxStyle.copyWith(borderWidth: v)),
              ),
              AnnotationSlider(
                label: 'Rounded corners',
                value: _text.boxStyle.cornerRadius,
                min: 0,
                max: 32,
                onChanged:
                    (v) => _box(_text.boxStyle.copyWith(cornerRadius: v)),
              ),
              AnnotationSlider(
                label: 'Padding',
                value: _text.boxStyle.padding,
                min: 0,
                max: 24,
                onChanged: (v) => _box(_text.boxStyle.copyWith(padding: v)),
              ),
              AnnotationSlider(
                label: 'Fill opacity',
                value: _text.boxStyle.opacity,
                min: 0,
                max: 1,
                percent: true,
                onChanged: (v) => _box(_text.boxStyle.copyWith(opacity: v)),
              ),
            ],
          ),
        const SizedBox(height: 24),
        Center(
          child: Container(
            width: 230,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF9F7ED),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Container(
              padding: EdgeInsets.all(_text.boxStyle.padding),
              decoration: notebookTextBox(_text, 1),
              child: Text(
                'A little room for your thoughts',
                style: notebookTextStyle(_text).copyWith(fontSize: 18),
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 18),
    ],
  );
}

class NotebookShapeSettingsSheet extends StatefulWidget {
  const NotebookShapeSettingsSheet({
    super.key,
    required this.shape,
    required this.onChanged,
  });
  final ShapeElement shape;
  final ValueChanged<ShapeElement> onChanged;
  @override
  State<NotebookShapeSettingsSheet> createState() =>
      _NotebookShapeSettingsSheetState();
}

class _NotebookShapeSettingsSheetState
    extends State<NotebookShapeSettingsSheet> {
  late var _shape = widget.shape;
  void _change(ShapeElement shape) {
    setState(() => _shape = shape);
    widget.onChanged(shape);
  }

  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Stroke Settings',
    children: [
      SizedBox(
        height: 80,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 14),
          child: CustomPaint(
            painter: NotebookShapePainter(
              _shape.copyWith(strokeColor: '#58B8E8'),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
      Wrap(
        alignment: WrapAlignment.spaceAround,
        spacing: 12,
        children: [
          for (final pattern in ['solid', 'dashed', 'dotted'])
            ChoiceChip(
              label: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(pattern),
              ),
              selected: _shape.shapeStyle.pattern == pattern,
              onSelected:
                  (_) => _change(
                    _shape.copyWith(
                      shapeStyle: _shape.shapeStyle.copyWith(pattern: pattern),
                    ),
                  ),
            ),
        ],
      ),
      const AnnotationSection('WIDTH'),
      AnnotationSlider(
        label: 'Stroke width',
        value: _shape.strokeWidth,
        min: .5,
        max: 12,
        onChanged: (v) => _change(_shape.copyWith(strokeWidth: v)),
      ),
      const AnnotationSection('CORNERS'),
      AnnotationGroup(
        children: [
          SwitchListTile(
            title: const Text('Rounded'),
            value: _shape.shapeStyle.rounded,
            onChanged:
                (v) => _change(
                  _shape.copyWith(
                    shapeStyle: _shape.shapeStyle.copyWith(rounded: v),
                  ),
                ),
          ),
        ],
      ),
      const AnnotationSection('ARROWHEADS'),
      const Text(
        'For lines and connectors',
        style: TextStyle(color: Colors.white54, fontSize: 12),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          for (final start in [true, false])
            Expanded(
              child: Column(
                children: [
                  Text(start ? 'Start' : 'End'),
                  const SizedBox(height: 8),
                  for (final kind in ['none', 'open', 'filled'])
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: ChoiceChip(
                        key: ValueKey(
                          'notebook_arrow_${start ? 'start' : 'end'}_$kind',
                        ),
                        showCheckmark: false,
                        tooltip: "${start ? 'Start' : 'End'}: $kind",
                        label: SizedBox(
                          width: 52,
                          height: 28,
                          child: CustomPaint(
                            painter: _ArrowheadPreview(start, kind),
                          ),
                        ),
                        selected:
                            (start
                                ? _shape.shapeStyle.startArrow
                                : _shape.shapeStyle.endArrow) ==
                            kind,
                        onSelected:
                            (_) => _change(
                              _shape.copyWith(
                                shapeStyle:
                                    start
                                        ? _shape.shapeStyle.copyWith(
                                          startArrow: kind,
                                        )
                                        : _shape.shapeStyle.copyWith(
                                          endArrow: kind,
                                        ),
                              ),
                            ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    ],
  );
}

class _ArrowheadPreview extends CustomPainter {
  const _ArrowheadPreview(this.start, this.kind);
  final bool start;
  final String kind;
  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = const Color(0xFF58B8E8)
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke;
    final y = size.height / 2, left = 6.0, right = size.width - 6;
    canvas.drawLine(Offset(left, y), Offset(right, y), paint);
    if (kind == 'none') return;
    final tip = start ? left : right, base = tip + (start ? 10 : -10);
    final path =
        Path()
          ..moveTo(base, y - 7)
          ..lineTo(tip, y)
          ..lineTo(base, y + 7);
    if (kind == 'filled') {
      path.close();
      paint.style = PaintingStyle.fill;
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ArrowheadPreview old) =>
      old.start != start || old.kind != kind;
}

class NotebookShapeColorSheet extends StatefulWidget {
  const NotebookShapeColorSheet({
    super.key,
    required this.shape,
    required this.history,
    required this.onChanged,
  });
  final ShapeElement shape;
  final List<Color> history;
  final ValueChanged<ShapeElement> onChanged;
  @override
  State<NotebookShapeColorSheet> createState() =>
      _NotebookShapeColorSheetState();
}

class _NotebookShapeColorSheetState extends State<NotebookShapeColorSheet> {
  late var _shape = widget.shape;
  void _change(ShapeElement shape) {
    setState(() => _shape = shape);
    widget.onChanged(shape);
  }

  @override
  Widget build(BuildContext context) => NotebookColorSheet(
    title: 'Color',
    color: notebookColor(_shape.strokeColor),
    history: widget.history,
    onChanged:
        (color) => _change(
          _shape.copyWith(
            strokeColor: notebookColorHex(color),
            fillColor:
                _shape.fillColor == null ? null : notebookColorHex(color),
          ),
        ),
    footer: Column(
      children: [
        SwitchListTile(
          title: const Text('Fill Color'),
          value: _shape.fillColor != null,
          onChanged:
              (v) => _change(
                _shape.copyWith(fillColor: _shape.strokeColor, clearFill: !v),
              ),
        ),
        AnnotationSlider(
          label: 'Opacity',
          value: _shape.shapeStyle.fillOpacity,
          min: 0,
          max: 1,
          percent: true,
          onChanged:
              (v) => _change(
                _shape.copyWith(
                  shapeStyle: _shape.shapeStyle.copyWith(fillOpacity: v),
                ),
              ),
        ),
      ],
    ),
  );
}

class NotebookElementsSheet extends StatelessWidget {
  const NotebookElementsSheet({super.key, required this.onSelected});
  final ValueChanged<String> onSelected;
  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Elements',
    children: [
      const Text(
        'Reusable marks for your notes',
        style: TextStyle(color: Colors.white54),
      ),
      const SizedBox(height: 20),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final item in ['star', 'heart', 'check', 'sticky'])
            InkWell(
              key: ValueKey('notebook_element_$item'),
              onTap: () {
                Navigator.pop(context);
                onSelected(item);
              },
              borderRadius: BorderRadius.circular(18),
              child: Container(
                width: 130,
                height: 130,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child:
                          item == 'sticky'
                              ? const Icon(
                                Icons.sticky_note_2_outlined,
                                size: 44,
                                color: Color(0xFFFFDF73),
                              )
                              : CustomPaint(
                                painter: NotebookShapePainter(
                                  ShapeElement(
                                    id: 'preview',
                                    x: 0,
                                    y: 0,
                                    width: 1,
                                    height: 1,
                                    zIndex: 0,
                                    shape: item,
                                    strokeColor:
                                        item == 'heart' ? '#FF788B' : '#58B8E8',
                                    strokeWidth: 3,
                                  ),
                                ),
                                child: const SizedBox.expand(),
                              ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      item == 'sticky'
                          ? 'Sticky note'
                          : notebookShapeLabel(item),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ],
  );
}

class AnnotationGroup extends StatelessWidget {
  const AnnotationGroup({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: const Color(0xFF292A2C),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            const Divider(
              height: 1,
              indent: 16,
              endIndent: 16,
              color: Colors.white10,
            ),
          children[i],
        ],
      ],
    ),
  );
}

class AnnotationSection extends StatelessWidget {
  const AnnotationSection(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 24, 8, 12),
    child: Text(
      label,
      style: const TextStyle(color: Colors.white54, fontSize: 12),
    ),
  );
}

class AnnotationSlider extends StatelessWidget {
  const AnnotationSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.percent = false,
  });
  final String label;
  final double value, min, max;
  final bool percent;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text(
              percent ? '${(value * 100).round()}%' : value.toStringAsFixed(1),
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ],
        ),
        Slider(
          key: ValueKey('notebook_setting_$label'),
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    ),
  );
}
