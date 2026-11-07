import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/ocr_canvas_text.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/widgets/notebook/notebook_text_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'reviewed canvas text preserves Chinese, paragraphs and list numbering',
    () {
      final delta = [
        {'insert': '标题 中文 English\n'},
        {'insert': 'First'},
        {
          'insert': '\n',
          'attributes': {'list': 'ordered'},
        },
        {'insert': 'Second'},
        {
          'insert': '\n',
          'attributes': {'list': 'ordered'},
        },
        {'insert': '最后'},
        {
          'insert': '\n',
          'attributes': {'list': 'bullet'},
        },
      ];
      final box =
          ocrCanvasTextBox(delta, id: 'ocr', zIndex: 7, pageAspectRatio: .7)!;
      expect(box.text, '标题 中文 English\n1. First\n2. Second\n• 最后');
      expect(box.locked, isFalse);
      expect(box.x + box.width, lessThanOrEqualTo(1));
      expect(box.y + box.height, lessThanOrEqualTo(1));
      expect(TextElement.fromJson(box.toJson()).text, box.text);
      expect(box.zIndex, 7);
    },
  );
  test('empty review does not create a blank box', () {
    expect(
      ocrCanvasTextBox(
        [
          {'insert': '\n'},
        ],
        id: 'none',
        zIndex: 0,
        pageAspectRatio: .7,
      ),
      isNull,
    );
  });

  test(
    'reviewed headings survive reopening and stay on their paragraphs after edits',
    () {
      final delta = [
        {'insert': 'Title'},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
        {'insert': 'Section'},
        {
          'insert': '\n',
          'attributes': {'header': 2},
        },
        {'insert': 'Topic'},
        {
          'insert': '\n',
          'attributes': {'header': 3},
        },
        {'insert': 'Body\n'},
      ];
      final box =
          ocrCanvasTextBox(
            delta,
            id: 'heading',
            zIndex: 1,
            pageAspectRatio: .7,
          )!;
      final reopened = TextElement.fromJson(box.toJson());
      expect(reopened.paragraphHeadings, {0: 1, 1: 2, 2: 3});
      final changed = reopened.copyWith(text: 'New line\n${reopened.text}');
      expect(changed.paragraphHeadings, {1: 1, 2: 2, 3: 3});
      final spans = notebookTextSpan(changed).children!;
      expect(spans[1].style!.fontSize!, greaterThan(spans[2].style!.fontSize!));
      expect(spans[2].style!.fontSize!, greaterThan(spans[3].style!.fontSize!));
    },
  );
}
