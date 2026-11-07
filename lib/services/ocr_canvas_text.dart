import 'package:flutter/material.dart';
import '../data/notebook_element.dart';
import '../widgets/notebook/notebook_text_editor.dart';
import '../widgets/notebook/notebook_view_transform.dart';

/// Canvas text boxes store plain text. Preserve paragraph breaks and explicit
/// list markers when adapting the reviewed rich-text result to that model.
String reviewedOcrPlainText(List<dynamic> delta) =>
    _reviewedCanvasText(delta).text;

({String text, Map<int, int> headings}) _reviewedCanvasText(
  List<dynamic> delta,
) {
  final output = StringBuffer();
  final line = StringBuffer();
  final headings = <int, int>{};
  var paragraph = 0;
  var ordered = 0;
  for (final value in delta) {
    if (value is! Map || value['insert'] is! String) continue;
    final attributes = value['attributes'] as Map?;
    final parts = (value['insert'] as String).split('\n');
    for (var i = 0; i < parts.length; i++) {
      line.write(parts[i]);
      if (i == parts.length - 1) continue;
      final list = attributes?['list'];
      final level = attributes?['header'];
      if (level is int && level >= 1 && level <= 3) headings[paragraph] = level;
      if (list == 'ordered') {
        output.write('${++ordered}. ');
      } else {
        ordered = 0;
        if (list == 'bullet') output.write('• ');
      }
      output.writeln(line.toString());
      paragraph++;
      line.clear();
    }
  }
  output.write(line.toString());
  final value = output.toString();
  final leading = value.length - value.trimLeft().length;
  final skipped = '\n'.allMatches(value.substring(0, leading)).length;
  final text = value.trim();
  final count = text.split('\n').length;
  return (
    text: text,
    headings: Map.unmodifiable({
      for (final entry in headings.entries)
        if (entry.key >= skipped && entry.key - skipped < count)
          entry.key - skipped: entry.value,
    }),
  );
}

TextElement? ocrCanvasTextBox(
  List<dynamic> delta, {
  required String id,
  required int zIndex,
  required double pageAspectRatio,
}) {
  final (text: text, headings: headings) = _reviewedCanvasText(delta);
  if (text.isEmpty) return null;
  var element = TextElement(
    id: id,
    text: text,
    paragraphHeadings: headings,
    zIndex: zIndex,
    x: .1,
    y: .1,
    width: .8,
    height: .2,
    fontFamily: 'Roboto',
  );
  final pageHeight = notebookReferenceWidth / pageAspectRatio;
  final painter = TextPainter(textDirection: TextDirection.ltr);
  try {
    var fontSize = 18.0;
    do {
      element = element.copyWith(fontSize: fontSize);
      painter.text = notebookTextSpan(element);
      painter.layout(maxWidth: notebookReferenceWidth * element.width);
      if (painter.height <= pageHeight * .78 || fontSize <= 10) break;
      fontSize -= 1;
    } while (true);
    return element.copyWith(
      height: ((painter.height + 12) / pageHeight).clamp(.12, .8),
    );
  } finally {
    painter.dispose();
  }
}
