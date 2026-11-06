import 'package:flutter/material.dart';
import '../data/ai_notes.dart';
import '../data/notebook_element.dart';
import '../widgets/notebook/notebook_view_transform.dart';

/// Paginate into editable, movable text boxes instead of shrinking one huge box.
List<List<TextElement>> layoutAiNotes(
  AiNotesResult notes, {
  required double pageAspectRatio,
}) {
  final pages = <List<TextElement>>[[]];
  final height = notebookReferenceWidth / pageAspectRatio;
  const left = .09;
  const width = .82;
  var top = .08;
  var count = 0;
  var ordered = 0;
  final painter = TextPainter(textDirection: TextDirection.ltr);
  void nextPage() {
    if (pages.length >= 60) {
      throw const AiNotesException(
        'These notes need too many pages\nGenerate a smaller batch',
      );
    }
    pages.add([]);
    top = .08;
  }

  try {
    for (final block in notes.blocks) {
      final heading =
          block.kind == AiNoteKind.title || block.kind == AiNoteKind.heading;
      final font =
          block.kind == AiNoteKind.title
              ? 28.0
              : heading
              ? 23.0
              : 18.0;
      if (block.kind != AiNoteKind.ordered) ordered = 0;
      var text =
          '${block.kind == AiNoteKind.bullet
              ? '• '
              : block.kind == AiNoteKind.ordered
              ? '${++ordered}. '
              : ''}${block.plainText}';
      if (text.trim().isEmpty) continue;
      if (heading && top > .72) nextPage();
      while (text.isNotEmpty) {
        if (top > .81) nextPage();
        final style = TextStyle(
          fontSize: font,
          fontFamily: 'Roboto',
          fontWeight: heading ? FontWeight.bold : FontWeight.normal,
          height: 1.25,
        );
        double measure(String value) {
          painter.text = TextSpan(text: value, style: style);
          painter.layout(maxWidth: notebookReferenceWidth * width - 16);
          return painter.height + 16;
        }

        final available = (.89 - top) * height;
        var piece = text;
        if (measure(piece) > available) {
          final runes = text.runes.toList();
          var low = 0;
          var high = runes.length;
          while (low < high) {
            final middle = (low + high + 1) ~/ 2;
            if (measure(String.fromCharCodes(runes.take(middle))) <=
                available) {
              low = middle;
            } else {
              high = middle - 1;
            }
          }
          if (low == 0) {
            nextPage();
            continue;
          }
          piece = String.fromCharCodes(runes.take(low));
          final space = piece.lastIndexOf(RegExp(r'\s'));
          if (space > piece.length ~/ 2) piece = piece.substring(0, space);
        }
        final boxHeight = measure(piece) / height;
        pages.last.add(
          TextElement(
            id: 'ai-${notes.jobId}-${count++}',
            x: left,
            y: top,
            width: width,
            height: boxHeight,
            zIndex: count,
            text: piece,
            fontSize: font,
            fontFamily: 'Roboto',
            bold: heading,
          ),
        );
        top += boxHeight + .014;
        text = text.substring(piece.length).trimLeft();
        if (text.isNotEmpty) nextPage();
      }
    }
  } finally {
    painter.dispose();
  }
  return pages.where((page) => page.isNotEmpty).toList();
}
