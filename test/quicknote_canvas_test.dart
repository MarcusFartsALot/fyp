import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/services/quicknote_canvas.dart';

void main() {
  var id = 0;
  test('a new QuickNote has exactly one empty narrow-ruled page', () {
    final pages = initialQuickNotePages(
      pageId: 'quick',
      text: '',
      now: DateTime.utc(2026),
      newId: () => 'id-${id++}',
    );
    expect(pages, hasLength(1));
    expect(pages.single.paperTemplate, PaperTemplate.ruledNarrow);
    expect(pages.single.pageNumber, 1);
    expect(pages.single.elements, isEmpty);
  });
  test(
    'legacy multiline Unicode text survives migration into editable pages exactly',
    () {
      final text = List.generate(90, (i) => 'Line $i 👩🏽‍💻 中文\n\n').join();
      final pages = initialQuickNotePages(
        pageId: 'old',
        text: text,
        now: DateTime.utc(2026),
        newId: () => 'id-${id++}',
      );
      expect(pages.length, greaterThan(1));
      final restored =
          pages
              .expand((page) => page.elements)
              .whereType<TextElement>()
              .map((element) => element.text)
              .join();
      expect(restored, text);
      expect(
        pages.map((page) => page.pageNumber),
        List.generate(pages.length, (i) => i + 1),
      );
      expect(
        pages.every((p) => p.paperTemplate == PaperTemplate.ruledNarrow),
        isTrue,
      );
    },
  );
}
