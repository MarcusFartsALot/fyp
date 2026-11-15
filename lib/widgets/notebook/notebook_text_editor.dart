import 'package:flutter/material.dart';
import '../../data/notebook_element.dart';
import '../../theme/app_theme.dart';
import 'notebook_shape_painter.dart';

String notebookFontFamily(String family) => switch (family) {
  'serif' => 'NotebookClassic',
  'monospace' => 'NotebookTechnical',
  'Roboto' => 'NotebookModern',
  _ => family,
};

TextStyle notebookTextStyle(TextElement text, [double scale = 1, int? level]) =>
    TextStyle(
      inherit: false,
      textBaseline: TextBaseline.alphabetic,
      height: 1.3,
      color: notebookColor(text.color),
      fontFamily: notebookFontFamily(text.fontFamily),
      fontSize:
          text.fontSize *
          scale *
          (switch (level ?? text.headingLevel) {
            1 => 1.55,
            2 => 1.28,
            3 => 1.12,
            _ => 1,
          }),
      fontWeight:
          text.bold || (level ?? text.headingLevel) > 0
              ? FontWeight.bold
              : FontWeight.normal,
      fontStyle: text.italic ? FontStyle.italic : FontStyle.normal,
      decoration: TextDecoration.combine([
        if (text.underline) TextDecoration.underline,
        if (text.strikethrough) TextDecoration.lineThrough,
      ]),
    );
TextAlign notebookTextAlign(TextElement text) => switch (text.alignment) {
  'center' => TextAlign.center,
  'right' => TextAlign.right,
  'justify' => TextAlign.justify,
  _ => TextAlign.left,
};
String notebookDisplayText(TextElement text) =>
    _listDisplay(text.text, text.listStyle);

TextSpan notebookTextSpan(
  TextElement element, [
  double scale = 1,
  String? display,
]) {
  final value = display ?? notebookDisplayText(element);
  final base = notebookTextStyle(element, scale);
  if (element.paragraphHeadings.isEmpty) {
    return TextSpan(text: value, style: base);
  }
  final lines = value.split('\n');
  return TextSpan(
    style: base,
    children: [
      for (var i = 0; i < lines.length; i++)
        TextSpan(
          text: lines[i] + (i + 1 < lines.length ? '\n' : ''),
          style:
              element.paragraphHeadings[i] == null
                  ? null
                  : notebookTextStyle(
                    element,
                    scale,
                    element.paragraphHeadings[i],
                  ),
        ),
    ],
  );
}

String _listDisplay(String raw, String mode) {
  if (mode == 'none') return raw;
  final lines = raw.split('\n');
  return List.generate(
    lines.length,
    (i) => "${mode == 'numbered' ? '${i + 1}.' : '•'} ${lines[i]}",
  ).join('\n');
}

int _prefixLength(String line, String mode) {
  if (mode == 'none') return 0;
  return (mode == 'numbered' ? RegExp(r'^\d+\.\s?') : RegExp(r'^•\s?'))
          .firstMatch(line)
          ?.end ??
      0;
}

TextEditingValue _rawListValue(TextEditingValue value, String mode) {
  if (mode == 'none') return value;
  final lines = value.text.split('\n');
  int offset(int displayOffset) {
    if (displayOffset < 0) return 0;
    var display = 0, raw = 0;
    for (final line in lines) {
      final prefix = _prefixLength(line, mode);
      if (displayOffset <= display + line.length) {
        return raw +
            (displayOffset - display - prefix).clamp(0, line.length - prefix);
      }
      display += line.length + 1;
      raw += line.length - prefix + 1;
    }
    return raw - 1;
  }

  return TextEditingValue(
    text: lines
        .map((line) => line.substring(_prefixLength(line, mode)))
        .join('\n'),
    selection: TextSelection(
      baseOffset: offset(value.selection.baseOffset),
      extentOffset: offset(value.selection.extentOffset),
    ),
  );
}

TextEditingValue _displayListValue(TextEditingValue raw, String mode) {
  final display = _listDisplay(raw.text, mode);
  if (mode == 'none') return raw.copyWith(composing: TextRange.empty);
  int offset(int rawOffset) {
    rawOffset = rawOffset.clamp(0, raw.text.length);
    final before = raw.text.substring(0, rawOffset).split('\n');
    var added = 0;
    for (var i = 0; i < before.length; i++) {
      added += mode == 'numbered' ? (i + 1).toString().length + 2 : 2;
    }
    return rawOffset + added;
  }

  return TextEditingValue(
    text: display,
    selection: TextSelection(
      baseOffset: offset(raw.selection.baseOffset),
      extentOffset: offset(raw.selection.extentOffset),
    ),
  );
}

BoxDecoration notebookTextBox(TextElement text, double scale) => BoxDecoration(
  color:
      text.boxStyle.background == null
          ? null
          : notebookColor(
            text.boxStyle.background!,
          ).withValues(alpha: text.boxStyle.opacity),
  border:
      text.boxStyle.borderWidth <= 0
          ? null
          : Border.all(
            color: notebookColor(text.boxStyle.borderColor),
            width: text.boxStyle.borderWidth * scale,
          ),
  borderRadius: BorderRadius.circular(text.boxStyle.cornerRadius * scale),
);

class NotebookTextVisual extends StatelessWidget {
  const NotebookTextVisual({
    super.key,
    required this.text,
    this.scale = 1,
    this.highlight,
    this.highlightOpacity,
    this.paragraphKey,
  });
  final TextElement text;
  final double scale;
  final TextRange? highlight;
  final Animation<double>? highlightOpacity;
  final Key? paragraphKey;
  @override
  Widget build(BuildContext context) => Container(
    decoration: notebookTextBox(text, scale),
    padding: EdgeInsets.all(text.boxStyle.padding * scale),
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: double.infinity,
      child:
          highlightOpacity == null
              ? _paragraph(notebookTextSpan(text, scale))
              : AnimatedBuilder(
                animation: highlightOpacity!,
                builder: (context, _) {
                  final span = notebookTextSpan(text, scale);
                  final range = highlight;
                  return _paragraph(
                    range == null ? span : _highlightRange(span, range),
                  );
                },
              ),
    ),
  );

  Widget _paragraph(TextSpan span) => Text.rich(
    span,
    key: paragraphKey,
    textAlign: notebookTextAlign(text),
    textScaler: TextScaler.noScaling,
  );

  TextSpan _highlightRange(TextSpan span, TextRange range) {
    var offset = 0;
    final background = AppColors.searchHighlight.withValues(
      alpha: highlightOpacity!.value,
    );
    TextSpan visit(TextSpan current) {
      final value = current.text ?? '';
      final start = (range.start - offset).clamp(0, value.length);
      final end = (range.end - offset).clamp(0, value.length);
      offset += value.length;
      return TextSpan(
        style: current.style,
        text: start < end ? null : current.text,
        children: [
          if (start < end) ...[
            TextSpan(text: value.substring(0, start)),
            TextSpan(
              text: value.substring(start, end),
              style: TextStyle(backgroundColor: background),
            ),
            TextSpan(text: value.substring(end)),
          ],
          for (final child in current.children ?? const <InlineSpan>[])
            visit(child as TextSpan),
        ],
      );
    }

    return visit(span);
  }
}

class NotebookInlineTextEditor extends StatefulWidget {
  const NotebookInlineTextEditor({
    super.key,
    required this.element,
    required this.scale,
    required this.onChanged,
  });
  final TextElement element;
  final double scale;
  final ValueChanged<String> onChanged;
  @override
  State<NotebookInlineTextEditor> createState() =>
      _NotebookInlineTextEditorState();
}

class _NotebookInlineTextEditorState extends State<NotebookInlineTextEditor> {
  late final _controller = _NotebookHeadingController(
    widget.element,
    widget.scale,
  );
  final _focus = FocusNode();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void didUpdateWidget(covariant NotebookInlineTextEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.element = widget.element;
    _controller.scale = widget.scale;
    final raw = _rawListValue(_controller.value, oldWidget.element.listStyle);
    final modeChanged = oldWidget.element.listStyle != widget.element.listStyle;
    if (_controller.value.composing.isValid && !modeChanged) return;
    final desired = _displayListValue(
      raw.copyWith(text: widget.element.text),
      widget.element.listStyle,
    );
    if (desired.text != _controller.text || modeChanged) {
      _controller.value = desired;
    }
  }

  void _change(String _) {
    final raw = _rawListValue(_controller.value, widget.element.listStyle);
    if (!_controller.value.composing.isValid) {
      final display = _displayListValue(raw, widget.element.listStyle);
      if (display.text != _controller.text) _controller.value = display;
    }
    widget.onChanged(raw.text);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: notebookTextBox(widget.element, widget.scale),
    child: MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: TextField(
        key: const ValueKey('notebook_inline_text'),
        controller: _controller,
        focusNode: _focus,
        cursorWidth: 2 * widget.scale,
        maxLines: null,
        minLines: 1,
        keyboardType: TextInputType.multiline,
        textAlign: notebookTextAlign(widget.element),
        style: notebookTextStyle(widget.element, widget.scale),
        decoration: InputDecoration(
          filled: false,
          isDense: true,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.all(
            widget.element.boxStyle.padding * widget.scale,
          ),
          hintText: 'Type here',
        ),
        onChanged: _change,
      ),
    ),
  );
}

class _NotebookHeadingController extends TextEditingController {
  _NotebookHeadingController(this.element, this.scale)
    : super(text: notebookDisplayText(element));
  TextElement element;
  double scale;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (element.paragraphHeadings.isEmpty ||
        (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    return notebookTextSpan(element, scale, text);
  }
}
