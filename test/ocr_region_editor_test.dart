import 'support/pump_with_io.dart';
import 'dart:ui' as ui;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/pages/ocr_region_editor.dart';
import 'package:jm_notes/widgets/pages/ocr_crop_frame.dart';
import 'package:jm_notes/config/ocr_config.dart';

void main() {
  testWidgets('all corners track a continuous global pointer across rebuilds', (
    tester,
  ) async {
    final image = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.white, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(300, 400);
      picture.dispose();
      return image;
    });
    addTearDown(image!.dispose);
    var region = const Rect.fromLTWH(.2, .2, .6, .6);
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 400,
              child: StatefulBuilder(
                builder: (context, setState) {
                  update = setState;
                  return OcrCropFrame(
                    image: image,
                    region: region,
                    onChanged: (value) => setState(() => region = value),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    for (var corner = 0; corner < 4; corner++) {
      update(() => region = const Rect.fromLTWH(.2, .2, .6, .6));
      await tester.pump();
      final initial = region;
      final delta = Offset(
        corner == 0 || corner == 3 ? 12 : -12,
        corner < 2 ? 10 : -10,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(ValueKey('ocr_corner_$corner'))),
      );
      for (var step = 1; step <= 5; step++) {
        await gesture.moveBy(delta);
        await tester.pump();
        if (corner == 0 || corner == 3) {
          expect(
            region.left,
            closeTo(initial.left + delta.dx * step / 300, .0001),
          );
          expect(region.right, initial.right);
        } else {
          expect(
            region.right,
            closeTo(initial.right + delta.dx * step / 300, .0001),
          );
          expect(region.left, initial.left);
        }
        if (corner < 2) {
          expect(
            region.top,
            closeTo(initial.top + delta.dy * step / 400, .0001),
          );
        } else {
          expect(
            region.bottom,
            closeTo(initial.bottom + delta.dy * step / 400, .0001),
          );
        }
      }
      await gesture.up();
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'framing and language sheet fit narrow screens with large text dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final capture = Platform.environment['OCR_PREVIEW'] == '1';
        if (capture) {
          await (FontLoader('Roboto')..addFont(
            rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
          )).load();
          await (FontLoader('MaterialIcons')..addFont(
            rootBundle.load('fonts/MaterialIcons-Regular.otf'),
          )).load();
        }
        final image = await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder)
            ..drawColor(const Color(0xfff6f2e9), BlendMode.src);
          final text = TextPainter(
            text: const TextSpan(
              text:
                  'Chapter 1\n\nProject planning\n\n1. Set your goals\n\n2. Plan the next steps\n\n3. Review your notes',
              style: TextStyle(
                color: Colors.black87,
                fontSize: 17,
                fontFamily: 'Roboto',
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: 250);
          text.paint(canvas, const Offset(24, 35));
          text.dispose();
          final picture = recorder.endRecording();
          final image = await picture.toImage(300, 420);
          picture.dispose();
          return image;
        });
        addTearDown(image!.dispose);
        final boundary = GlobalKey();
        Future<void> snapshot(String name) async {
          if (!capture) return;
          await tester.runAsync(() async {
            final render =
                boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final frame = await render.toImage(pixelRatio: 2);
            try {
              final bytes = await frame.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                'build/$name.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
            } finally {
              frame.dispose();
            }
          });
        }

        OcrLanguage? choice;
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(1.8),
                    disableAnimations: dark,
                  ),
                  child: RepaintBoundary(key: boundary, child: child!),
                ),
            home: OcrRegionEditor(
              image: image,
              onLanguageChanged: (value) => choice = value,
            ),
          ),
        );
        await pumpWithIo(tester);
        expect(tester.takeException(), isNull);
        await snapshot('ocr-frame-$dark');
        await tester.tap(find.byKey(const ValueKey('ocr_language_picker')));
        await pumpWithIo(tester);
        expect(
          find.byKey(const ValueKey('ocr_language_sheet_title')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await snapshot('ocr-language-$dark');
        await tester.ensureVisible(find.text('Mixed languages'));
        await tester.tap(find.text('Mixed languages'));
        await pumpWithIo(tester);
        expect(choice, OcrLanguage.mixed);
        await tester.tap(find.byKey(const ValueKey('ocr_language_picker')));
        await pumpWithIo(tester);
        await tester.binding.handlePopRoute();
        await pumpWithIo(tester);
        expect(choice, OcrLanguage.mixed);
        expect(
          find.byKey(const ValueKey('ocr_language_sheet_title')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'system back keeps the crop image alive through the exit animation',
    (tester) async {
      final directory = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'jm-crop-back-test-',
        );
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 200, 100),
          Paint()..color = Colors.white,
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(200, 100);
        picture.dispose();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File(
          '${directory.path}/input.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        return directory;
      });
      addTearDown(() => directory!.delete(recursive: true));
      var finished = false;
      File? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      result = await selectOcrRegion(
                        context,
                        '${directory!.path}/input.png',
                      );
                      finished = true;
                    },
                    child: const Text('Import'),
                  ),
                ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Import'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await pumpWithIo(tester);
      final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
      await tester.binding.handlePopRoute();
      await pumpWithIo(tester);
      expect(find.text('Discard this scan?'), findsOneWidget);
      expect(finished, isFalse);
      await tester.tap(find.text('Keep cropping'));
      await pumpWithIo(tester);
      expect(image.debugDisposed, isFalse);
      expect(find.byType(OcrRegionEditor), findsOneWidget);
      await tester.binding.handlePopRoute();
      await pumpWithIo(tester);
      await tester.tap(find.text('Discard scan'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      expect(
        image.debugDisposed,
        isFalse,
        reason: 'The outgoing route still paints this image.',
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      await pumpWithIo(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      expect(finished, isTrue);
      expect(result, isNull);
      expect(image.debugDisposed, isTrue);
      expect(find.text('Import'), findsOneWidget);
    },
  );

  testWidgets('region adjustment, reset and cancellation', (tester) async {
    late ui.Image image;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 200, 100),
        Paint()..color = Colors.white,
      );
      final picture = recorder.endRecording();
      image = await picture.toImage(200, 100);
      picture.dispose();
    });
    addTearDown(image.dispose);
    Rect? result;
    OcrLanguage? chosenLanguage;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  child: const Text('Import'),
                  onPressed: () async {
                    result = await Navigator.of(context).push<Rect>(
                      MaterialPageRoute(
                        builder:
                            (_) => OcrRegionEditor(
                              image: image,
                              onLanguageChanged:
                                  (value) => chosenLanguage = value,
                            ),
                      ),
                    );
                  },
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Import'));
    await pumpWithIo(tester);
    expect(find.text('Select text region'), findsOneWidget);
    await tester.tap(find.text('English'));
    await pumpWithIo(tester);
    await tester.tap(find.text('Mixed languages').last);
    await pumpWithIo(tester);
    expect(chosenLanguage, OcrLanguage.mixed);
    await tester.drag(
      find.byKey(const ValueKey('ocr_corner_0')),
      const Offset(100, 60),
    );
    await tester.pump();
    await tester.drag(
      find.byKey(const ValueKey('ocr_corner_2')),
      const Offset(-100, -60),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final state = tester.state<OcrRegionEditorState>(
      find.byType(OcrRegionEditor),
    );
    final beforeMove = state.region;
    final bounds = tester.getRect(find.byType(RawImage));
    await tester.dragFrom(
      bounds.topLeft +
          Offset(
            beforeMove.center.dx * bounds.width,
            beforeMove.center.dy * bounds.height,
          ),
      const Offset(12, 8),
    );
    await tester.pump();
    expect(state.region.size, beforeMove.size);
    expect(state.region.center, isNot(beforeMove.center));
    for (var corner = 0; corner < 4; corner++) {
      final state = tester.state<OcrRegionEditorState>(
        find.byType(OcrRegionEditor),
      );
      final before = state.region;
      await tester.drag(
        find.byKey(ValueKey('ocr_corner_$corner')),
        Offset(corner == 0 || corner == 3 ? -40 : 40, corner < 2 ? -35 : 35),
      );
      await tester.pump();
      expect(state.region, isNot(before));
      expect(state.region.left, greaterThanOrEqualTo(0));
      expect(state.region.right, lessThanOrEqualTo(1));
      expect(state.region.top, greaterThanOrEqualTo(0));
      expect(state.region.bottom, lessThanOrEqualTo(1));
    }
    await tester.tap(find.byTooltip('Use full image'));
    await tester.pump();
    await tester.tap(find.text('Extract text'));
    await pumpWithIo(tester);
    expect(result, const Rect.fromLTWH(0, 0, 1, 1));
    result = null;
    await tester.tap(find.text('Import'));
    await pumpWithIo(tester);
    await tester.pageBack();
    await pumpWithIo(tester);
    expect(find.text('Discard this scan?'), findsOneWidget);
    await tester.tap(find.text('Discard scan'));
    await pumpWithIo(tester);
    expect(result, isNull);
  });
}
