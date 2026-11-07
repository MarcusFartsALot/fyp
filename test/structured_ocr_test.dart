import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/structured_ocr.dart';

void main() {
  test(
    'repair old saved list gaps preserves bold, body paragraphs and embeds',
    () {
      final old = [
        {
          'insert': 'First',
          'attributes': {'bold': true},
        },
        {
          'insert': '\n',
          'attributes': {'list': 'ordered'},
        },
        {'insert': '\n\n'},
        {'insert': 'Second'},
        {
          'insert': '\n',
          'attributes': {'list': 'ordered'},
        },
        {'insert': '\nBody paragraph\n\nAnother paragraph\n'},
      ];
      final repaired = quill.Document.fromJson(
        normalizeOrderedListSpacing(old),
      );
      expect(
        repaired.toPlainText(),
        'First\nSecond\n\nBody paragraph\n\nAnother paragraph\n',
      );
      expect(repaired.toDelta().toJson().first['attributes'], {'bold': true});
    },
  );

  test('append preserves selected first words, existing styles and undo', () {
    final document = quill.Document.fromJson([
      {'insert': 'Keep this heading'},
      {
        'insert': '\n',
        'attributes': {'header': 1},
      },
      {'insert': 'Keep this body\n'},
    ]);
    final controller = quill.QuillController(
      document: document,
      selection: const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    addTearDown(controller.dispose);
    final before = document.toDelta().toJson();
    final reviewed = quill.Document.fromJson([
      {'insert': 'New notes'},
      {
        'insert': '\n',
        'attributes': {'header': 2},
      },
      {'insert': 'First\nSecond\n'},
    ]);
    expect(appendRecognizedDocument(controller, reviewed), isTrue);
    expect(
      controller.document.toPlainText(),
      startsWith('Keep this heading\nKeep this body\n\n'),
    );
    expect(controller.document.toPlainText(), contains('New notes'));
    expect(controller.document.toDelta().toJson().first, before.first);
    controller.undo();
    expect(controller.document.toDelta().toJson(), before);
    controller.redo();
    expect(controller.document.toPlainText(), contains('New notes'));
  });

  test(
    'empty OCR cannot change content and empty document accepts rich text',
    () {
      final controller = quill.QuillController.basic();
      addTearDown(controller.dispose);
      expect(appendRecognizedDocument(controller, quill.Document()), isFalse);
      expect(
        appendRecognizedDocument(
          controller,
          quill.Document.fromJson([
            {'insert': 'A heading'},
            {
              'insert': '\n',
              'attributes': {'header': 2},
            },
            {'insert': 'First item\n'},
          ]),
        ),
        isTrue,
      );
      expect(controller.document.toPlainText(), startsWith('A heading\n'));
    },
  );
}
