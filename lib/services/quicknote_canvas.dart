import '../data/notebook_element.dart';
import '../data/notebook_model.dart';
import '../data/notebook_page_model.dart';

/// Preserve legacy text exactly, including Unicode and blank lines, while
/// spreading it across editable text boxes that fit the notebook paper.
List<NotebookPage> initialQuickNotePages({
  required String pageId,
  required String text,
  required DateTime now,
  required String Function() newId,
}) {
  final chunks = <String>[];
  final buffer = StringBuffer();
  var characters = 0;
  var lines = 0;
  for (final rune in text.runes) {
    buffer.writeCharCode(rune);
    characters++;
    if (rune == 10) lines++;
    if (characters >= 1100 || lines >= 28) {
      chunks.add(buffer.toString());
      buffer.clear();
      characters = 0;
      lines = 0;
    }
  }
  if (buffer.isNotEmpty) chunks.add(buffer.toString());
  if (chunks.isEmpty) chunks.add('');
  return [
    for (var i = 0; i < chunks.length; i++)
      NotebookPage.paper(
        id: newId(),
        notebookId: pageId,
        pageNumber: i + 1,
        paperTemplate: PaperTemplate.ruledNarrow,
        now: now,
      ).copyWith(
        elements: [
          if (chunks[i].isNotEmpty)
            TextElement(
              id: newId(),
              x: .08,
              y: .07,
              width: .84,
              height: .84,
              zIndex: 1,
              fontSize: 18,
              text: chunks[i],
            ),
        ],
      ),
  ];
}
