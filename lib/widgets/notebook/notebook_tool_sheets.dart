import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/notebook_element.dart';
import '../../data/notebook_annotation_options.dart';
import '../../data/notebook_ink_style.dart';
import 'notebook_ink_painter.dart';
import 'notebook_tool_icon.dart';

Future<T?> showNotebookSheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (_) => child,
    );

/// A consistent, scrollable sheet keeps controls reachable on small screens.
class NotebookSettingsSheet extends StatelessWidget {
  const NotebookSettingsSheet({
    super.key,
    required this.title,
    required this.children,
  });
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData.dark(useMaterial3: true).copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF58B8E8),
        brightness: Brightness.dark,
      ),
      textTheme: Theme.of(
        context,
      ).textTheme.apply(bodyColor: Colors.white, displayColor: Colors.white),
    ),
    child: Builder(
      builder:
          (context) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Container(
              constraints: BoxConstraints(
                maxHeight:
                    MediaQuery.sizeOf(context).height * .9 -
                    MediaQuery.viewInsetsOf(context).bottom,
                maxWidth: 640,
              ),
              clipBehavior: Clip.antiAlias,
              decoration: const BoxDecoration(
                color: Color(0xFF1C1D1F),
                borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
              ),
              child: Material(
                color: Colors.transparent,
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 8),
                      Container(
                        width: 34,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                        child: Row(
                          children: [
                            IconButton.filledTonal(
                              key: const ValueKey('notebook_sheet_close'),
                              tooltip: 'Close',
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(Icons.close),
                            ),
                            Expanded(
                              child: Text(
                                title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 48),
                          ],
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: children,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
    ),
  );
}

class NotebookToolSettingsSheet extends StatefulWidget {
  const NotebookToolSettingsSheet({
    super.key,
    required this.tool,
    required this.options,
    required this.onChanged,
    this.color = Colors.white,
    this.thicknessOnly = false,
  });
  final NotebookTool tool;
  final NotebookToolOptions options;
  final ValueChanged<NotebookToolOptions> onChanged;
  final Color color;
  final bool thicknessOnly;
  @override
  State<NotebookToolSettingsSheet> createState() =>
      _NotebookToolSettingsSheetState();
}

class _NotebookToolSettingsSheetState extends State<NotebookToolSettingsSheet> {
  late NotebookToolOptions _options = widget.options;
  void _change(NotebookToolOptions options) {
    setState(() => _options = options);
    widget.onChanged(options);
  }

  @override
  Widget build(BuildContext context) {
    final tool = widget.tool;
    return NotebookSettingsSheet(
      title:
          widget.thicknessOnly
              ? '${notebookToolLabel(tool, _options.inkStyle.pen)} · Stroke'
              : notebookToolLabel(tool, _options.inkStyle.pen),
      children: [
        if (tool != NotebookTool.eraser)
          _InkPreview(tool: tool, options: _options),
        if (tool == NotebookTool.pen && !widget.thicknessOnly) ...[
          Row(
            children: [
              for (final pen in NotebookPenStyle.values)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Semantics(
                      selected: _options.inkStyle.pen == pen,
                      button: true,
                      child: InkWell(
                        key: ValueKey('notebook_pen_${pen.name}'),
                        borderRadius: BorderRadius.circular(22),
                        onTap:
                            () => _change(
                              _options.copyWith(
                                inkStyle: _options.inkStyle.copyWith(pen: pen),
                              ),
                            ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          decoration: BoxDecoration(
                            color:
                                _options.inkStyle.pen == pen
                                    ? Colors.white.withValues(alpha: .09)
                                    : null,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Column(
                            children: [
                              NotebookToolIcon(
                                NotebookTool.pen,
                                pen: pen,
                                size: 29,
                                color:
                                    _options.inkStyle.pen == pen
                                        ? const Color(0xFF58B8E8)
                                        : Colors.white70,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                pen.label,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          if (_options.inkStyle.pen != NotebookPenStyle.ball)
            _Group(
              children: [
                if (_options.inkStyle.pen == NotebookPenStyle.fountain)
                  _SettingSlider(
                    label: 'Tip sharpness',
                    value: _options.inkStyle.tipSharpness,
                    onChanged:
                        (v) => _change(
                          _options.copyWith(
                            inkStyle: _options.inkStyle.copyWith(
                              tipSharpness: v,
                            ),
                          ),
                        ),
                  ),
                _SettingSlider(
                  label: 'Pressure sensitivity',
                  value: _options.inkStyle.pressureSensitivity,
                  onChanged:
                      (v) => _change(
                        _options.copyWith(
                          inkStyle: _options.inkStyle.copyWith(
                            pressureSensitivity: v,
                          ),
                        ),
                      ),
                ),
                if (_options.inkStyle.pen == NotebookPenStyle.fountain)
                  _SettingSlider(
                    label: 'Tip flatness',
                    value: _options.inkStyle.tipFlatness,
                    valueLabel:
                        _options.inkStyle.tipFlatness == 0
                            ? 'Round'
                            : '${(_options.inkStyle.tipFlatness * 100).round()}%',
                    onChanged:
                        (v) => _change(
                          _options.copyWith(
                            inkStyle: _options.inkStyle.copyWith(
                              tipFlatness: v,
                            ),
                          ),
                        ),
                  ),
              ],
            ),
          const SizedBox(height: 16),
          Text(
            _options.inkStyle.pen == NotebookPenStyle.ball
                ? 'An even line at any writing angle.'
                : _options.inkStyle.pen == NotebookPenStyle.brush
                ? 'Write faster with a finger for finer ink, or vary the pressure of your stylus.'
                : 'Pressure response works with a pressure-sensitive stylus.',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          const SizedBox(height: 18),
        ],
        if (tool == NotebookTool.eraser) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: NotebookToolIcon(NotebookTool.eraser, size: 48),
            ),
          ),
          const Text(
            'Erase only the ink you touch. The rest of each stroke stays on the page.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 24),
        ],
        if (widget.thicknessOnly || tool == NotebookTool.eraser)
          _widthControls(),
        if (!widget.thicknessOnly && tool != NotebookTool.eraser) ...[
          const _SectionTitle('Settings'),
          _Group(
            children: [
              if (tool == NotebookTool.pencil ||
                  tool == NotebookTool.highlighter)
                SwitchListTile.adaptive(
                  title: const Text('Reduce Latency'),
                  subtitle: const Text(
                    'Show the tip position directly; turn off for smoother input.',
                  ),
                  value: _options.reduceLatency,
                  onChanged:
                      (v) => _change(_options.copyWith(reduceLatency: v)),
                ),
              if (tool == NotebookTool.pencil)
                SwitchListTile.adaptive(
                  title: const Text('Draw and Hold'),
                  subtitle: const Text(
                    'Hold the tip still to turn your stroke into a straight line.',
                  ),
                  value: _options.drawAndHold,
                  onChanged: (v) => _change(_options.copyWith(drawAndHold: v)),
                ),
              if (tool == NotebookTool.highlighter)
                SwitchListTile.adaptive(
                  title: const Text('Draw in Straight Line'),
                  value: _options.straightLine,
                  onChanged: (v) => _change(_options.copyWith(straightLine: v)),
                ),
              ListTile(
                title: const Text('Stroke width & style'),
                trailing: const Icon(Icons.chevron_right),
                onTap:
                    () => showNotebookSheet<void>(
                      context,
                      NotebookToolSettingsSheet(
                        tool: tool,
                        options: _options,
                        onChanged: _change,
                        thicknessOnly: true,
                      ),
                    ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _widthControls() {
    final eraser = widget.tool == NotebookTool.eraser;
    final marker = widget.tool == NotebookTool.highlighter;
    final presets =
        eraser
            ? [12.0, 24.0, 40.0]
            : marker
            ? [10.0, 18.0, 28.0]
            : [1.5, 3.0, 6.0];
    final maximum =
        eraser
            ? 60.0
            : marker
            ? 36.0
            : 12.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < presets.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Tooltip(
                  message:
                      eraser
                          ? '${['Small', 'Medium', 'Large'][i]} eraser'
                          : '${presets[i]} pt',
                  child: IconButton.filledTonal(
                    key: ValueKey('notebook_width_preset_$i'),
                    isSelected: (_options.width - presets[i]).abs() < .01,
                    onPressed:
                        () => _change(_options.copyWith(width: presets[i])),
                    icon: Container(
                      width: eraser ? 12.0 + i * 6 : 24,
                      height: eraser ? 12.0 + i * 6 : 1.5 + i * 2.0,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(30),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        _Group(
          children: [
            _SettingSlider(
              label: eraser ? 'Eraser size' : 'Stroke width',
              value: _options.width,
              min: eraser ? 6 : .5,
              max: maximum,
              valueLabel: '${_options.width.toStringAsFixed(1)} pt',
              onChanged:
                  (v) =>
                      _change(_options.copyWith(width: (v * 10).round() / 10)),
            ),
            if (!eraser)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Stroke Type'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final pattern in NotebookStrokePattern.values)
                          ChoiceChip(
                            label: Text(
                              '${pattern.name[0].toUpperCase()}${pattern.name.substring(1)}',
                            ),
                            selected: _options.inkStyle.pattern == pattern,
                            onSelected:
                                (_) => _change(
                                  _options.copyWith(
                                    inkStyle: _options.inkStyle.copyWith(
                                      pattern: pattern,
                                    ),
                                  ),
                                ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _InkPreview extends StatelessWidget {
  const _InkPreview({required this.tool, required this.options});
  final NotebookTool tool;
  final NotebookToolOptions options;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 126,
    child: CustomPaint(
      painter: NotebookInkPainter(
        StrokeElement(
          id: 'preview',
          tool: tool,
          color: tool == NotebookTool.highlighter ? '#FFE665' : '#FFFFFF',
          width: options.width * (tool == NotebookTool.highlighter ? 1 : 2),
          opacity: tool == NotebookTool.pencil ? .7 : 1,
          zIndex: 0,
          inkStyle: options.inkStyle,
          points: List.generate(90, (i) {
            final t = i / 89;
            return NotebookPoint(
              x: .07 + t * .86,
              y:
                  tool == NotebookTool.highlighter && options.straightLine
                      ? .5
                      : .5 + math.sin(t * math.pi * 2) * .25,
              pressure: .2 + .8 * math.sin(t * math.pi),
            );
          }),
        ),
      ),
    ),
  );
}

class NotebookToolsSheet extends StatelessWidget {
  const NotebookToolsSheet({
    super.key,
    required this.selected,
    required this.pen,
    required this.onSelected,
    required this.onAudio,
    this.onImageToText,
    this.onRuler,
    this.rulerVisible = false,
  });
  final NotebookTool selected;
  final NotebookPenStyle pen;
  final ValueChanged<NotebookTool> onSelected;
  final VoidCallback onAudio;
  final VoidCallback? onImageToText;
  final VoidCallback? onRuler;
  final bool rulerVisible;
  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Tools',
    children: [
      _Group(
        children: [
          for (final tool in [
            NotebookTool.pen,
            NotebookTool.eraser,
            NotebookTool.text,
            NotebookTool.element,
            NotebookTool.image,
            NotebookTool.shape,
            NotebookTool.laser,
          ].where(
            (tool) =>
                tool == NotebookTool.pen
                    ? !isWritingTool(selected)
                    : tool != selected,
          ))
            ListTile(
              key: ValueKey('notebook_pick_${tool.name}'),
              leading: NotebookToolIcon(tool, pen: pen),
              title: Text(
                tool == NotebookTool.pen
                    ? 'Writing Tools'
                    : notebookToolLabel(tool, pen),
              ),
              trailing:
                  selected == tool
                      ? const Icon(Icons.check, color: Color(0xFF58B8E8))
                      : null,
              onTap: () {
                Navigator.pop(context);
                onSelected(tool);
              },
            ),
        ],
      ),
      const _SectionTitle('Accessories'),
      _Group(
        children: [
          if (onRuler != null)
            ListTile(
              key: const ValueKey('notebook_ruler_accessory'),
              leading: const Icon(Icons.straighten),
              title: Text(rulerVisible ? 'Hide ruler' : 'Ruler'),
              trailing: rulerVisible ? const Icon(Icons.check) : null,
              onTap: () {
                Navigator.pop(context);
                onRuler!();
              },
            ),
          ListTile(
            leading: const Icon(Icons.mic_none_rounded),
            title: const Text('Recordings & transcripts'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.pop(context);
              onAudio();
            },
          ),
          if (onImageToText != null)
            ListTile(
              key: const ValueKey('notebook_image_to_text'),
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('Image to text'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final route = ModalRoute.of(context);
                Navigator.pop(context);
                // Finish closing Tools before presenting the source picker.
                if (route != null) await route.completed;
                onImageToText!();
              },
            ),
        ],
      ),
    ],
  );
}

class NotebookColorSheet extends StatefulWidget {
  const NotebookColorSheet({
    super.key,
    required this.color,
    required this.history,
    required this.onChanged,
    this.title = 'Pen Color',
    this.footer,
  });
  final Color color;
  final List<Color> history;
  final String title;
  final Widget? footer;
  final ValueChanged<Color> onChanged;
  @override
  State<NotebookColorSheet> createState() => _NotebookColorSheetState();
}

class _NotebookColorSheetState extends State<NotebookColorSheet> {
  late Color _color = widget.color;
  late final TextEditingController _hex = TextEditingController(
    text: _hexOf(_color),
  );
  int _tab = 0;
  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _select(Color color, {bool updateText = true}) {
    setState(() => _color = color);
    if (updateText) _hex.text = _hexOf(color);
    widget.onChanged(color);
  }

  static const _presets = [
    0xFFF44336,
    0xFFFF8A26,
    0xFFFFD528,
    0xFF4CAF50,
    0xFF46B5CC,
    0xFF55AAFF,
    0xFFB988E8,
    0xFFEA64B1,
    0xFFA62222,
    0xFF9D3F12,
    0xFF956000,
    0xFF087E24,
    0xFF00788C,
    0xFF345CAE,
    0xFF7048A1,
    0xFF8E356C,
    0xFFFFFFFF,
    0xFFEAE8DE,
    0xFFAEAEA6,
    0xFF686864,
    0xFF000000,
  ];
  @override
  Widget build(BuildContext context) {
    final hsv = HSVColor.fromColor(_color);
    return NotebookSettingsSheet(
      title: widget.title,
      children: [
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Presets')),
              ButtonSegment(value: 1, label: Text('Custom')),
              ButtonSegment(value: 2, label: Text('History')),
            ],
            selected: {_tab},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _tab = v.first),
          ),
        ),
        const SizedBox(height: 24),
        if (_tab != 1)
          LayoutBuilder(
            builder: (context, constraints) {
              final colors =
                  _tab == 0 ? _presets.map(Color.new).toList() : widget.history;
              if (colors.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(28),
                  child: Text(
                    'Colors you choose appear here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54),
                  ),
                );
              }
              final columns = (constraints.maxWidth / 48).floor().clamp(4, 7);
              return Wrap(
                children: [
                  for (final color in colors)
                    SizedBox(
                      width: constraints.maxWidth / columns,
                      height: 54,
                      child: Center(
                        child: Semantics(
                          selected: color.toARGB32() == _color.toARGB32(),
                          button: true,
                          label: 'Color ${_hexOf(color)}',
                          child: Tooltip(
                            message: '#${_hexOf(color)}',
                            child: InkWell(
                              key: ValueKey('notebook_color_${_hexOf(color)}'),
                              onTap: () => _select(color),
                              customBorder: const CircleBorder(),
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: color,
                                  border: Border.all(
                                    color:
                                        color.toARGB32() == _color.toARGB32()
                                            ? Colors.white
                                            : Colors.white24,
                                    width:
                                        color.toARGB32() == _color.toARGB32()
                                            ? 3
                                            : 1,
                                  ),
                                ),
                                child:
                                    color.toARGB32() == _color.toARGB32()
                                        ? Icon(
                                          Icons.check,
                                          size: 20,
                                          color:
                                              color.computeLuminance() > .45
                                                  ? Colors.black
                                                  : Colors.white,
                                        )
                                        : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        if (_tab == 1)
          _Group(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _color,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white30),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('notebook_custom_color'),
                        controller: _hex,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          labelText: 'Hex color',
                          prefixText: '#',
                          counterText: '',
                        ),
                        onChanged: (text) {
                          if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(text)) {
                            _select(
                              Color(0xFF000000 | int.parse(text, radix: 16)),
                              updateText: false,
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              _SettingSlider(
                label: 'Hue',
                value: hsv.hue,
                max: 360,
                valueLabel: '${hsv.hue.round()}°',
                onChanged: (v) => _select(hsv.withHue(v).toColor()),
              ),
              _SettingSlider(
                label: 'Saturation',
                value: hsv.saturation,
                onChanged: (v) => _select(hsv.withSaturation(v).toColor()),
              ),
              _SettingSlider(
                label: 'Brightness',
                value: hsv.value,
                onChanged: (v) => _select(hsv.withValue(v).toColor()),
              ),
            ],
          ),
        if (widget.footer != null) ...[
          const SizedBox(height: 20),
          widget.footer!,
        ],
      ],
    );
  }
}

String _hexOf(Color color) =>
    color
        .toARGB32()
        .toRadixString(16)
        .padLeft(8, '0')
        .substring(2)
        .toUpperCase();

class NotebookAiSheet extends StatelessWidget {
  const NotebookAiSheet({super.key});
  @override
  Widget build(BuildContext context) => const NotebookSettingsSheet(
    title: 'Ask AI',
    children: [
      Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Icon(
          Icons.auto_awesome_outlined,
          size: 48,
          color: Color(0xFF58B8E8),
        ),
      ),
      Text(
        'Not connected yet',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      SizedBox(height: 12),
      Text(
        'Your notebook’s AI assistant will live here. An AI service needs to be connected before it can answer questions about your notes.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white70, height: 1.5),
      ),
      SizedBox(height: 24),
    ],
  );
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 24, 0, 12),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: Colors.white54,
      ),
    ),
  );
}

class _SettingSlider extends StatelessWidget {
  const _SettingSlider({
    required this.label,
    required this.value,
    required this.onChanged,
    this.valueLabel,
    this.min = 0,
    this.max = 1,
  });
  final String label;
  final double value;
  final String? valueLabel;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
            Text(
              valueLabel ?? '${(value * 100).round()}%',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
        Slider(
          key: ValueKey('notebook_slider_$label'),
          semanticFormatterCallback:
              (v) =>
                  valueLabel == null
                      ? '${(v * 100).round()} percent'
                      : v.toStringAsFixed(1),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    ),
  );
}
