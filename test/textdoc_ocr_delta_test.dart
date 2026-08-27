import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/table_embed_model.dart';
import 'package:jm_notes/data/textdoc_ocr_insert.dart';

void main() {
  test('inserts OCR text at a collapsed caret', () {
    final controller = quill.QuillController(
      document: quill.Document()..insert(0, 'Hello world'),
      selection: const TextSelection.collapsed(offset: 6),
    );

    expect(insertRecognizedText(controller, 'scanned '), isTrue);

    expect(controller.document.toPlainText(), 'Hello scanned world\n');
    expect(controller.selection, const TextSelection.collapsed(offset: 14));
    controller.dispose();
  });

  test('replaces a reverse selection in one edit', () {
    final controller = quill.QuillController(
      document: quill.Document.fromJson(const [
        {'insert': 'Replace this text\n'},
      ]),
      selection: const TextSelection(baseOffset: 12, extentOffset: 8),
    );

    expect(insertRecognizedText(controller, 'OCR'), isTrue);

    expect(controller.document.toPlainText(), 'Replace OCR text\n');
    expect(controller.selection, const TextSelection.collapsed(offset: 11));
    controller.undo();
    expect(controller.document.toPlainText(), 'Replace this text\n');
    controller.dispose();
  });

  test('empty OCR leaves the document unchanged', () {
    final controller = quill.QuillController.basic();
    final before = controller.document.toDelta().toJson();

    expect(insertRecognizedText(controller, '  \n '), isFalse);
    expect(controller.document.toDelta().toJson(), before);
    controller.dispose();
  });

  test('OCR insertion beside a table does not mutate or duplicate it', () {
    final controller = quill.QuillController.basic();
    final table = JMTableEmbedData.empty(
      id: 'stable-table',
      rowCount: 1,
      columnCount: 2,
    );
    insertJMTable(controller, table);
    controller.updateSelection(
      const TextSelection.collapsed(offset: 1),
      quill.ChangeSource.local,
    );

    expect(insertRecognizedText(controller, 'Recognized text'), isTrue);

    final tableEmbeds = controller.document
        .toDelta()
        .toJson()
        .map((operation) =>
            JMTableEmbedData.tryFromDeltaInsert(operation['insert']))
        .whereType<JMTableEmbedData>()
        .toList();
    expect(tableEmbeds, hasLength(1));
    expect(tableEmbeds.single.id, 'stable-table');
    expect(controller.document.toPlainText(), contains('Recognized text'));
    controller.dispose();
  });
}
