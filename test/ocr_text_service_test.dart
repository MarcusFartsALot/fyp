import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/ocr_text_service.dart';

void main() {
  group('orderRecognizedText', () {
    test('orders blocks top-to-bottom and same-row blocks left-to-right', () {
      const blocks = <JMOcrTextBlock>[
        JMOcrTextBlock(text: 'bottom', top: 80, left: 0),
        JMOcrTextBlock(text: 'right', top: 12, left: 120),
        JMOcrTextBlock(text: 'left', top: 10, left: 10),
      ];

      expect(orderRecognizedText(blocks), 'left\nright\nbottom');
    });

    test('omits blank regions and trims recognized block text', () {
      const blocks = <JMOcrTextBlock>[
        JMOcrTextBlock(text: '  First  ', top: 0, left: 0),
        JMOcrTextBlock(text: '   ', top: 20, left: 0),
        JMOcrTextBlock(text: 'Second', top: 40, left: 0),
      ];

      expect(orderRecognizedText(blocks), 'First\nSecond');
    });

    test('returns an empty string when no readable text is present', () {
      expect(
        orderRecognizedText(
          const [JMOcrTextBlock(text: '  ', top: 0, left: 0)],
        ),
        isEmpty,
      );
    });
  });
}
