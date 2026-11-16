import 'package:flutter/material.dart';
import 'dart:math' as math;
import '../data/ai_notes.dart';
import '../data/notebook_element.dart';
import '../widgets/notebook/notebook_view_transform.dart';
import '../widgets/notebook/notebook_text_editor.dart';

/// Paginate into editable, movable text boxes instead of shrinking one huge box.
List<List<TextElement>> layoutAiNotes(
  AiNotesResult notes, {
  required double pageAspectRatio,
  List<NotebookElement> existingElements = const [],
  double? continuationAspectRatio,
}) {
  final pages = <List<TextElement>>[[]];
  var height = notebookReferenceWidth / pageAspectRatio;
  const left = .09;
  const width = .82;
  var top = .08;
  var baseZ = 0;
  for (final element in existingElements) {
    baseZ = math.max(baseZ, element.zIndex + 1);
    if (element is StrokeElement && element.points.isNotEmpty) {
      top = math.max(
        top,
        element.points.map((point) => point.y).reduce(math.max) + .03,
      );
    } else {
      final json = element.toJson();
      if (json['y'] is! num || json['height'] is! num) continue;
      final y = (json['y'] as num).toDouble();
      final h = (json['height'] as num).toDouble();
      final w = (json['width'] as num? ?? 0).toDouble();
      final rotation = (json['rotation'] as num? ?? 0).toDouble();
      final bottom =
          y +
          h / 2 +
          (h * math.cos(rotation)).abs() / 2 +
          (w * pageAspectRatio * math.sin(rotation)).abs() / 2;
      top = math.max(top, bottom + .03);
    }
  }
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
    height =
        notebookReferenceWidth / (continuationAspectRatio ?? pageAspectRatio);
  }

  try {
    for (final block in notes.blocks) {
      final heading = block.headingLevel > 0;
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
        final prototype = TextElement(
          id: 'layout',
          x: left,
          y: top,
          width: width,
          height: 0,
          zIndex: baseZ + count,
          fontFamily: 'Roboto',
          headingLevel: block.headingLevel,
        );
        final style = notebookTextStyle(prototype);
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
          prototype.copyWith(
            id: 'ai-${notes.jobId}-${count++}',
            height: boxHeight,
            zIndex: baseZ + count,
            text: piece,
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
  return pages.any((page) => page.isNotEmpty) ? pages : [];
}
