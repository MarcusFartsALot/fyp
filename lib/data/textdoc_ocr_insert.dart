import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

/// Inserts one OCR result as one Quill edit, preserving Undo/Redo semantics.
/// Invalid selections are normalized before Quill's terminal newline.
bool insertRecognizedText(
  quill.QuillController controller,
  String recognizedText,
) {
  final trimmedText = recognizedText.trim();
  if (trimmedText.isEmpty) return false;

  final selection = controller.selection;
  final index = selection.isValid
      ? selection.start
      : math.max(0, controller.document.length - 1);
  final replacedLength =
      selection.isValid ? selection.end - selection.start : 0;
  final plainText = controller.document.toPlainText();
  final nextIndex = index + replacedLength;
  final needsLeadingSpace = index > 0 &&
      index <= plainText.length &&
      _isWordCharacter(plainText[index - 1]) &&
      _isWordCharacter(trimmedText[0]);
  final needsTrailingSpace = nextIndex >= 0 &&
      nextIndex < plainText.length &&
      _isWordCharacter(plainText[nextIndex]) &&
      _isWordCharacter(trimmedText[trimmedText.length - 1]);
  final text = '${needsLeadingSpace ? ' ' : ''}$trimmedText'
      '${needsTrailingSpace ? ' ' : ''}';
  controller.replaceText(
    index,
    replacedLength,
    text,
    TextSelection.collapsed(offset: index + text.length),
  );
  return true;
}

bool _isWordCharacter(String character) =>
    RegExp(r'[A-Za-z0-9]').hasMatch(character);
