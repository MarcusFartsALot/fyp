import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:image_picker/image_picker.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';
import 'package:jm_notes/services/ocr_text_service.dart';
import 'package:jm_notes/services/ocr_canvas_text.dart';
import 'package:jm_notes/widgets/pages/image_to_text_flow.dart';
import 'package:jm_notes/widgets/pages/ocr_crop_frame.dart';
import 'package:jm_notes/widgets/pages/ocr_region_editor.dart';
import 'package:jm_notes/widgets/pages/ocr_review_screen.dart';

class _Picker extends ImagePicker {
  _Picker(this.path);
  final String path;
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => XFile(path);
}

class _Glasses implements GlassesCaptureSource {
  _Glasses(this.image);
  final GlassesCapture image;
  @override
  Future<GlassesCapture> capture() async => image;
  @override
  Future<void> cancel() async {}
}

class _Recognizer implements JMOcrTextService {
  String? input;
  @override
  Future<String> recognizeImage(String imagePath) async {
    input = imagePath;
    return 'Sample recognized text';
  }
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  // File reads and codec work complete outside the widget test's fake clock.
  for (var i = 0; i < 50 && !ready(); i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpAndSettle();
  }
  expect(ready(), isTrue);
}

void main() {
  for (final (source, canvasText) in [
    ('camera', false),
    ('gallery', false),
    ('glasses', false),
    ('glasses', true),
  ]) {
    testWidgets('$source shared crop and review canvas=$canvasText', (
      tester,
    ) async {
      final directory = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp('jm-source-');
        final bytes = await rootBundle.load('assets/samples/glasses_note.png');
        await File('${directory.path}/input.png').writeAsBytes(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        return directory;
      });
      addTearDown(() async {
        if (await directory!.exists()) await directory.delete(recursive: true);
      });
      final path = '${directory!.path}/input.png';
      final recognizer = _Recognizer();
      final flow = ImageToTextFlow(
        picker: _Picker(path),
        glasses: _Glasses(GlassesCapture(directory, path)),
        createService: (_) => recognizer,
      );
      // Camera permission is granted only within this host-side widget test.
      const permissions = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(permissions, (_) async => {1: 1});
      addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));
      const storage = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(storage, (_) async => directory.path);
      addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
      var finished = false;
      List<dynamic>? result;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates:
              quill.FlutterQuillLocalizations.localizationsDelegates,
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      result = await flow.run(context, canvasText: canvasText);
                      finished = true;
                    },
                    child: const Text('Import'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(switch (source) {
          'camera' => 'Scan with camera',
          'gallery' => 'Choose existing image',
          _ => 'Glasses capture',
        }),
      );
      await tester.pumpAndSettle();
      if (source == 'glasses') {
        expect(find.text('Simulated input'), findsOneWidget);
        await tester.tap(find.text('Capture sample'));
        await tester.pumpAndSettle();
      }
      await _waitFor(
        tester,
        () => find.byType(OcrRegionEditor).evaluate().isNotEmpty,
      );
      expect(find.byType(OcrRegionEditor), findsOneWidget);
      expect(find.byType(OcrCropFrame), findsOneWidget);
      final frame = tester.getSize(find.byType(OcrCropFrame));
      final state = tester.state<OcrRegionEditorState>(
        find.byType(OcrRegionEditor),
      );
      final languagePicker = tester.widget(
        find.byKey(const ValueKey('ocr_language_picker')),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('ocr_corner_0'))),
      );
      // Sub-slop motion must update immediately, even as the handle moves.
      for (var i = 1; i <= 4; i++) {
        await gesture.moveBy(const Offset(2, 2));
        await tester.pump();
        expect(state.region.left, closeTo(2 * i / frame.width, .0001));
        expect(state.region.top, closeTo(2 * i / frame.height, .0001));
      }
      await gesture.up();
      await tester.pump();
      expect(
        identical(
          languagePicker,
          tester.widget(find.byKey(const ValueKey('ocr_language_picker'))),
        ),
        isTrue,
        reason: 'Dragging must not rebuild the language picker',
      );
      if (canvasText) {
        await tester.tap(find.byTooltip('Use full image'));
        await tester.pump();
        await tester.tap(find.text('Extract text'));
        await tester.pumpAndSettle();
        await _waitFor(
          tester,
          () => find.byType(OcrReviewScreen).evaluate().isNotEmpty,
        );
        expect(
          tester
              .widget<OcrReviewScreen>(find.byType(OcrReviewScreen))
              .allowFormatting,
          isFalse,
        );
        expect(find.text('Add text box'), findsOneWidget);
        expect(find.text('Add below existing content'), findsNothing);
        expect(find.byTooltip('Bold'), findsNothing);
        await tester.runAsync(() async {
          expect(await File(path).exists(), isTrue);
          expect(
            await File(recognizer.input!).exists(),
            isFalse,
            reason: 'The crop is cleaned after recognition, before review',
          );
        });
        await tester.tap(find.text('Add text box'));
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      await _waitFor(tester, () => finished);
      if (canvasText) {
        expect(reviewedOcrPlainText(result!), 'Sample recognized text');
      } else {
        expect(result, isNull);
        expect(recognizer.input, isNull);
      }
      await tester.runAsync(() async {
        expect(await File(path).exists(), source != 'glasses');
      });
      expect(tester.takeException(), isNull);
    });
  }
}
