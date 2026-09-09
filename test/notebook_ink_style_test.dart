import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_ink_style.dart';

void main() {
  test('older saved ink keeps an even ball-pen line', () {
    final stroke =
        NotebookElement.fromJson({
              'id': 'old',
              'type': 'stroke',
              'points': [
                {'x': .1, 'y': .2},
                {'x': .8, 'y': .4},
              ],
            })
            as StrokeElement;
    expect(stroke.inkStyle.pen, NotebookPenStyle.ball);
    expect(stroke.inkStyle.pattern, NotebookStrokePattern.solid);
    expect(stroke.width, 3);
  });

  test(
    'every pen style survives a document round trip with its tip settings',
    () {
      for (final pen in NotebookPenStyle.values) {
        final original = StrokeElement(
          id: pen.name,
          tool: NotebookTool.pen,
          color: '#123456',
          width: 6,
          opacity: 1,
          zIndex: 2,
          inkStyle: NotebookInkStyle(
            pen: pen,
            pressureSensitivity: .8,
            tipSharpness: .3,
            tipFlatness: .6,
            pattern: NotebookStrokePattern.dotted,
          ),
          points: const [
            NotebookPoint(x: .1, y: .2, pressure: .3),
            NotebookPoint(x: .8, y: .4, pressure: 1),
          ],
        );
        expect(
          NotebookElement.fromJson(original.toJson()).toJson(),
          original.toJson(),
        );
      }
    },
  );
}
