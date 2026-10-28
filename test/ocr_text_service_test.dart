import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/ocr_text_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('google_mlkit_text_recognizer');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const service = GoogleMlKitOcrTextService();
  final calls = <MethodCall>[];

  Map<String, Object> block(String text) => {
    'text': text,
    'rect': <String, double>{},
    'recognizedLanguages': <String>[],
    'points': <Object>[],
    'lines': <Object>[],
  };

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'uses local Latin OCR, retains block paragraphs and closes the engine',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'vision#closeTextRecognizer') return null;
        return {
          'text': 'First line\nSecond line\nNext paragraph',
          'blocks': [
            block(' First line\nSecond line '),
            block(' '),
            block('Next paragraph'),
          ],
        };
      });
      expect(
        await service.recognizeImage('/local/image.png'),
        'First line\nSecond line\n\nNext paragraph',
      );
      expect(calls.map((call) => call.method), [
        'vision#startTextRecognizer',
        'vision#closeTextRecognizer',
      ]);
      final arguments = calls.first.arguments as Map;
      expect(arguments['script'], 0);
      expect((arguments['imageData'] as Map)['path'], '/local/image.png');
      expect((calls.last.arguments as Map)['id'], arguments['id']);
    },
  );

  test('empty detection returns empty text and releases the engine', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'vision#startTextRecognizer'
          ? {'text': '', 'blocks': <Object>[]}
          : null;
    });
    expect(await service.recognizeImage('/local/blank.png'), isEmpty);
    expect(calls.last.method, 'vision#closeTextRecognizer');
  });

  test('native OCR failure still releases its engine', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'vision#startTextRecognizer') {
        throw PlatformException(code: 'invalid_image');
      }
      return null;
    });
    await expectLater(
      service.recognizeImage('/local/broken.png'),
      throwsA(isA<PlatformException>()),
    );
    expect(calls.last.method, 'vision#closeTextRecognizer');
  });
}
