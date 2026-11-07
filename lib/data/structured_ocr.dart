import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_quill/quill_delta.dart';

/// Append after all existing content, independent of the editor's old selection.
/// One composed change preserves existing text/embeds and is undoable.
bool appendRecognizedDocument(
  quill.QuillController controller,
  quill.Document reviewed,
) {
  if (reviewed.toPlainText().trim().isEmpty) return false;
  final index = controller.document.length - 1;
  final change = Delta()..retain(index);
  if (index > 0) change.insert('\n\n');
  for (final operation in reviewed.toDelta().toList()) {
    change.push(operation);
  }
  controller.compose(
    change,
    TextSelection.collapsed(offset: index + (index > 0 ? 2 : 0)),
    quill.ChangeSource.local,
  );
  return true;
}

/// Empty unstyled paragraphs between ordered items split Quill into separate
/// lists. Remove only those gaps; headings, body text and embeds remain intact.
List<dynamic> normalizeOrderedListSpacing(List<dynamic> operations) {
  final lines = <List<Map<String, dynamic>>>[];
  var line = <Map<String, dynamic>>[];
  for (final raw in operations) {
    final op = Map<String, dynamic>.from(raw as Map);
    final value = op['insert'];
    if (value is! String) {
      line.add(op);
      continue;
    }
    var start = 0;
    for (var index = 0; index < value.length; index++) {
      if (value[index] != '\n') continue;
      if (index > start) {
        line.add({...op, 'insert': value.substring(start, index)});
      }
      line.add({...op, 'insert': '\n'});
      lines.add(line);
      line = [];
      start = index + 1;
    }
    if (start < value.length) {
      line.add({...op, 'insert': value.substring(start)});
    }
  }
  if (line.isNotEmpty) lines.add(line);
  bool blank(List<Map<String, dynamic>> line) => line.every(
    (op) =>
        op['insert'] is String &&
        (op['insert'] as String).trim().isEmpty &&
        ((op['attributes'] as Map?)?.isEmpty ?? true),
  );
  bool ordered(List<Map<String, dynamic>> line) =>
      (line.last['attributes'] as Map?)?['list'] == 'ordered';
  final result = <dynamic>[];
  for (var i = 0; i < lines.length; i++) {
    if (!blank(lines[i])) {
      result.addAll(lines[i]);
      continue;
    }
    var previous = i - 1;
    while (previous >= 0 && blank(lines[previous])) {
      previous--;
    }
    var next = i + 1;
    while (next < lines.length && blank(lines[next])) {
      next++;
    }
    if (previous >= 0 &&
        next < lines.length &&
        ordered(lines[previous]) &&
        ordered(lines[next])) {
      continue;
    }
    result.addAll(lines[i]);
  }
  return result;
}
