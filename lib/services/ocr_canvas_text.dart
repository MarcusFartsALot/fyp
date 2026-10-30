import 'package:flutter/material.dart';
import '../data/notebook_element.dart';
import '../widgets/notebook/notebook_text_editor.dart';
import '../widgets/notebook/notebook_view_transform.dart';

/// Canvas text boxes store plain text. Preserve paragraph breaks and explicit
/// list markers when adapting the reviewed rich-text result to that model.
String reviewedOcrPlainText(List<dynamic> delta) {
  final output = StringBuffer();
  final line = StringBuffer();
  var ordered = 0;
  for (final value in delta) {
    if (value is! Map || value['insert'] is! String) continue;
    final attributes = value['attributes'] as Map?;
    final parts = (value['insert'] as String).split('\n');
    for (var i = 0; i < parts.length; i++) {
      line.write(parts[i]);
      if (i == parts.length - 1) continue;
      final list = attributes?['list'];
      if (list == 'ordered') {
        output.write('${++ordered}. ');
      } else {
        ordered = 0;
        if (list == 'bullet') output.write('• ');
      }
      output.writeln(line.toString());
      line.clear();
    }
  }
  output.write(line.toString());
  return output.toString().trim();
}

TextElement? ocrCanvasTextBox(
  List<dynamic> delta, {
  required String id,
  required int zIndex,
  required double pageAspectRatio,
}) {
  final text = reviewedOcrPlainText(delta);
  if (text.isEmpty) return null;
  var element = TextElement(
    id: id,
    text: text,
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
      painter.text = TextSpan(text: text, style: notebookTextStyle(element));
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
