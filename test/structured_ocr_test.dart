import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/structured_ocr.dart';

void main() {
  test(
    'OCR block gaps do not restart ordered lists and sections stay separate',
    () {
      final document = structuredOcrDocument(
        'Method 1: First section\n\n'
        '1. First\n\n2. Second\n\n3. Third\n\n'
        'Method 2: Second section\n\n1. Start again\n\n2. Continue',
      );
      final plain = document.toPlainText();
      expect(plain, contains('First\nSecond\nThird'));
      expect(plain, contains('Third\n\nMethod 2:'));
      final repaired = normalizeOrderedListSpacing(document.toDelta().toJson());
      expect(quill.Document.fromJson(repaired).toPlainText(), plain);
    },
  );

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

  test(
    'OCR joins wrapped paragraphs and produces editable headings and lists',
    () {
      final document = structuredOcrDocument(
        'Introduction wraps\nonto another line.\n\n'
        'Method 1: Delete a Page\n'
        '1. Click anywhere inside\nthe page to delete.\n'
        '2. Press Ctrl + G\n\n'
        'Method 2: Navigation\n'
        '1. Go to View\n2. Open Navigation',
      );
      final delta = document.toDelta().toJson();
      expect(
        document.toPlainText(),
        contains('Introduction wraps onto another line.'),
      );
      expect(
        document.toPlainText(),
        contains('Click anywhere inside the page to delete.'),
      );
      expect(document.toPlainText(), isNot(contains('1. Click')));
      expect(
        delta.where((op) => (op['attributes'] as Map?)?['header'] == 2),
        hasLength(2),
      );
      expect(
        delta.where((op) => (op['attributes'] as Map?)?['list'] == 'ordered'),
        hasLength(4),
      );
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
    final reviewed = structuredOcrDocument(
      'Method 1: New notes\n1. First\n2. Second',
    );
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
          structuredOcrDocument('## A heading\n\n• First item'),
        ),
        isTrue,
      );
      expect(controller.document.toPlainText(), startsWith('A heading\n'));
    },
  );
}
