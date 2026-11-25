import 'support/pump_with_io.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:image_picker/image_picker.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';
import 'package:jm_notes/services/ocr_text_service.dart';
import 'package:jm_notes/services/ocr_image_file.dart';
import 'package:jm_notes/services/ocr_canvas_text.dart';
import 'package:jm_notes/widgets/pages/image_to_text_flow.dart';
import 'package:jm_notes/widgets/pages/ocr_crop_frame.dart';
import 'package:jm_notes/widgets/pages/ocr_region_editor.dart';
import 'package:jm_notes/widgets/pages/ocr_review_screen.dart';

class _Picker extends ImagePicker {
  _Picker(this.path);
  final String path;
  double? width;
  double? height;
  int? quality;
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    width = maxWidth;
    height = maxHeight;
    quality = imageQuality;
    return XFile(path);
  }
}

class _Glasses implements GlassesCaptureSource {
  _Glasses(GlassesCapture image) : this.sequence([image]);
  _Glasses.sequence(this.images) {
    addTearDown(_events.close);
  }
  final List<GlassesCapture> images;
  int previews = 0;
  final _events = StreamController<GlassesCameraEvent>.broadcast();
  @override
  Stream<GlassesCameraEvent> get events => _events.stream;
  @override
  Future<GlassesLivePreview> startPreview() async {
    previews++;
    return const GlassesLivePreview(textureId: 1, width: 720, height: 1280);
  }

  @override
  Future<void> capture() async =>
      _events.add(const GlassesCameraEvent('captured'));
  @override
  Future<GlassesCapture> takePhoto() async => images.removeAt(0);
  @override
  Future<void> openMetaAI() async {}

  @override
  Future<void> openGlassesUpdate() async {}
  @override
  Future<void> reconnect() async {}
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
    await pumpWithIo(tester);
  }
  expect(ready(), isTrue);
}

void main() {
  testWidgets(
    'one shared scan flow ignores duplicate opens and becomes available again after cancel',
    (tester) async {
      final flow = ImageToTextFlow();
      var completed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      final first = flow.run(context);
                      expect(await flow.run(context), isNull);
                      await first;
                      completed++;
                    },
                    child: const Text('Scan'),
                  ),
                ),
          ),
        ),
      );
      for (var attempt = 0; attempt < 2; attempt++) {
        await tester.tap(find.text('Scan'));
        await tester.pumpAndSettle();
        expect(find.text('Image to text'), findsOneWidget);
        final panel = find.byKey(const ValueKey('image_to_text_sheet'));
        final handle = find.byKey(const ValueKey('image_to_text_handle'));
        final compact = tester.getSize(panel);
        if (attempt == 0) {
          await tester.drag(handle, const Offset(0, -300));
          await tester.pumpAndSettle();
          expect(tester.getSize(panel).height, greaterThan(compact.height));
          await tester.tap(find.byTooltip('Close'));
        } else {
          await tester.drag(handle, Offset(0, compact.height + 80));
        }
        await tester.pumpAndSettle();
        expect(completed, attempt + 1);
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final (source, canvasText) in [
    ('camera', false),
    ('camera', true),
    ('gallery', false),
    ('gallery', true),
    ('glasses', false),
    ('glasses', true),
  ]) {
    testWidgets('$source shared crop and review canvas=$canvasText', (
      tester,
    ) async {
      final directory = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp('jm-source-');
        await File(
          'test/fixtures/ocr_input.png',
        ).copy('${directory.path}/input.png');
        return directory;
      });
      addTearDown(() async {
        if (await directory!.exists()) await directory.delete(recursive: true);
      });
      final path = '${directory!.path}/input.png';
      final recognizer = _Recognizer();
      final picker = _Picker(path);
      final glasses = _Glasses(GlassesCapture(directory, path));
      final flow = ImageToTextFlow(
        picker: picker,
        glasses: glasses,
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
      await pumpWithIo(tester);
      expect(find.text('Import Meta AI photo'), findsNothing);
      final option = find.text(switch (source) {
        'camera' => 'Scan with camera',
        'gallery' => 'Choose existing image',
        _ => 'Glasses capture',
      });
      await tester.ensureVisible(option);
      await tester.tap(option);
      await pumpWithIo(tester);
      if (source == 'gallery') {
        expect(picker.width, isNull);
        expect(picker.height, isNull);
        expect(picker.quality, isNull);
        expect(glasses.previews, 0);
      }
      if (source == 'glasses') {
        expect(find.byType(Texture), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
        await pumpWithIo(tester);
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
        await tester.tap(find.text('Extract text'));
        await pumpWithIo(tester);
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
            isTrue,
            reason: 'The exact OCR crop stays available throughout review',
          );
          final original = await decodeOcrFile(path);
          final cropped = await decodeOcrFile(recognizer.input!);
          try {
            expect(cropped.width, lessThan(original.width));
            expect(cropped.height, lessThan(original.height));
          } finally {
            original.dispose();
            cropped.dispose();
          }
        });
        expect(
          tester
              .widget<OcrReviewScreen>(find.byType(OcrReviewScreen))
              .sourceImagePath,
          recognizer.input,
        );
        await tester.tap(find.byTooltip('View scanned image'));
        await pumpWithIo(tester);
        final preview = tester.widget<Image>(find.byType(Image));
        final provider =
            (preview.image as ResizeImage).imageProvider as FileImage;
        expect(provider.file.path, recognizer.input);
        expect(preview.fit, BoxFit.contain);
        await tester.tap(find.byType(BackButton));
        await pumpWithIo(tester);
        await tester.tap(find.text('Add text box'));
      } else {
        await tester.binding.handlePopRoute();
        await pumpWithIo(tester);
        await tester.tap(find.text('Discard scan'));
      }
      await pumpWithIo(tester);
      await _waitFor(tester, () => finished);
      if (canvasText) {
        expect(reviewedOcrPlainText(result!), 'Sample recognized text');
      } else {
        expect(result, isNull);
        expect(recognizer.input, isNull);
      }
      await tester.runAsync(() async {
        expect(await File(path).exists(), source != 'glasses');
        if (recognizer.input != null) {
          expect(await File(recognizer.input!).parent.exists(), isFalse);
        }
      });
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'Retake releases the old photo and opens another full-quality glasses session',
    (tester) async {
      final root = await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp('jm-retake-');
        for (final name in ['first', 'second']) {
          await Directory('${root.path}/$name').create();
          await File(
            'test/fixtures/ocr_input.png',
          ).copy('${root.path}/$name/capture.jpg');
        }
        return root;
      });
      addTearDown(() => root!.delete(recursive: true));
      final first = GlassesCapture(
        Directory('${root!.path}/first'),
        '${root.path}/first/capture.jpg',
      );
      final second = GlassesCapture(
        Directory('${root.path}/second'),
        '${root.path}/second/capture.jpg',
      );
      final source = _Glasses.sequence([first, second]);
      final recognizer = _Recognizer();
      final flow = ImageToTextFlow(
        glasses: source,
        createService: (_) => recognizer,
      );
      var finished = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      await flow.run(context);
                      finished = true;
                    },
                    child: const Text('Import'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('Import'));
      await pumpWithIo(tester);
      await tester.tap(find.text('Glasses capture'));
      await pumpWithIo(tester);
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      await pumpWithIo(tester);
      await _waitFor(
        tester,
        () => find.byType(OcrRegionEditor).evaluate().isNotEmpty,
      );
      await tester.tap(find.byTooltip('Retake photo'));
      await tester.tap(find.byTooltip('Retake photo'), warnIfMissed: false);
      await pumpWithIo(tester);
      await _waitFor(tester, () => find.byType(Texture).evaluate().isNotEmpty);
      expect(source.previews, 2);
      await tester.runAsync(() async {
        expect(await File(first.path).exists(), isFalse);
      });
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      await pumpWithIo(tester);
      await _waitFor(
        tester,
        () => find.byType(OcrRegionEditor).evaluate().isNotEmpty,
      );
      await tester.binding.handlePopRoute();
      await pumpWithIo(tester);
      await tester.tap(find.text('Discard scan'));
      await pumpWithIo(tester);
      await _waitFor(tester, () => finished);
      expect(recognizer.input, isNull);
      await tester.runAsync(() async {
        expect(await File(second.path).exists(), isFalse);
      });
      expect(tester.takeException(), isNull);
    },
  );
}
