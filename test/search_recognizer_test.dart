import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/search/search_issue.dart';
import 'package:jm_notes/search/search_models.dart';
import 'package:jm_notes/search/search_recognizer.dart';
import 'search_test.dart' show sampleSearchLibrary;

void main() {
  const ink = MethodChannel('google_mlkit_digital_ink_recognizer');
  const ocr = MethodChannel('google_mlkit_text_recognizer');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  SearchUnit fixture() {
    final unit = sampleSearchLibrary().units.first;
    return SearchUnit(
      item: unit.item,
      id: unit.id,
      number: 1,
      fingerprint: 'ink',
      text: [],
      notebook: unit.notebook,
      sheet: unit.sheet!.copyWith(
        elements: const [
          StrokeElement(
            id: 'stroke',
            tool: NotebookTool.pen,
            color: '#000000',
            width: 2,
            opacity: 1,
            zIndex: 1,
            points: [NotebookPoint(x: .1, y: .1), NotebookPoint(x: .1, y: .2)],
          ),
        ],
      ),
    );
  }

  Future<RecognitionResult?> recognizeOnAndroid(WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      return await tester.runAsync(
        () => MlKitSearchRecognizer()
            .recognize(fixture())
            .timeout(const Duration(seconds: 8)),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      paths,
      (_) async => Directory.systemTemp.path,
    );
    messenger.setMockMethodCallHandler(
      ocr,
      (call) async =>
          call.method == 'vision#startTextRecognizer'
              ? {'text': '', 'blocks': []}
              : null,
    );
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in [ink, ocr, paths]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  testWidgets(
    'missing native plugin produces an update reason, not a download error',
    (tester) async {
      final result = await recognizeOnAndroid(tester);
      expect(result!.issues, [SearchIssue.appUpdate]);
      expect(result.complete, isFalse);
    },
  );

  testWidgets(
    'model management, ink recognition and unacknowledged Android cleanup complete',
    (tester) async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ink, (call) async {
            calls.add(call.method);
            if (call.method == 'vision#manageInkModels') {
              return call.arguments['task'] == 'check' ? false : 'success';
            }
            if (call.method == 'vision#startDigitalInkRecognizer') {
              return [
                {'text': 'I', 'score': 0.0},
              ];
            }
            // The pinned Android release closes the detector without replying.
            return Completer<Object?>().future;
          });
      final result = await recognizeOnAndroid(tester);
      expect(result!.complete, isTrue);
      expect(result.text.single.text, 'I');
      expect(calls, [
        'vision#manageInkModels',
        'vision#manageInkModels',
        'vision#startDigitalInkRecognizer',
        'vision#closeDigitalInkRecognizer',
      ]);
    },
  );
}
