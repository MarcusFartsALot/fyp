import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/ocr_text_service.dart';
import 'package:jm_notes/config/ocr_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('google_mlkit_text_recognizer');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    calls.clear();
  });

  for (final language in OcrLanguage.values) {
    test(
      '${language.label} selects its own model and retains paragraphs',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'vision#closeTextRecognizer') return null;
          return {
            'text': 'Line one\nLine two\n中文',
            'blocks': [
              for (final text in ['Line one\nLine two', '中文'])
                {
                  'text': text,
                  'rect': <String, double>{},
                  'recognizedLanguages': <String>[],
                  'points': <Object>[],
                  'lines': <Object>[],
                },
            ],
          };
        });
        final result = await GoogleMlKitOcrTextService(
          language: language,
        ).recognizeImage('/local/image.png');
        expect(result, 'Line one\nLine two\n\n中文');
        expect((calls.first.arguments as Map)['script'], language.script.index);
        expect(calls.last.method, 'vision#closeTextRecognizer');
        expect(
          (calls.last.arguments as Map)['id'],
          (calls.first.arguments as Map)['id'],
        );
      },
    );
  }
  test('English notes default to Latin rather than Chinese', () {
    expect(const GoogleMlKitOcrTextService().language, OcrLanguage.english);
  });

  test('keeps native text if the recognizer provides no blocks', () async {
    const text = 'Chapter 5: A literal label\nsplit wor\nd\n\n2. 标题';
    messenger.setMockMethodCallHandler(channel, (call) async {
      return call.method == 'vision#startTextRecognizer'
          ? {'text': text, 'blocks': <Object>[]}
          : null;
    });
    expect(
      await const GoogleMlKitOcrTextService().recognizeImage('/local/text.png'),
      text,
    );
  });

  test('empty image returns no text and closes native resources', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'vision#startTextRecognizer'
          ? {'text': '', 'blocks': <Object>[]}
          : null;
    });
    expect(
      await const GoogleMlKitOcrTextService().recognizeImage(
        '/local/blank.png',
      ),
      isEmpty,
    );
    expect(calls.last.method, 'vision#closeTextRecognizer');
  });
  test('OCR errors still close native resources', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'vision#startTextRecognizer') {
        throw PlatformException(code: 'invalid_image');
      }
      return null;
    });
    await expectLater(
      const GoogleMlKitOcrTextService().recognizeImage('/local/broken.png'),
      throwsA(isA<PlatformException>()),
    );
    expect(calls.last.method, 'vision#closeTextRecognizer');
  });
}
