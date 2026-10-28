import 'dart:ui' as ui;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/pages/ocr_region_editor.dart';

void main() {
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
      await tester.pumpAndSettle();
      final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
      await tester.binding.handlePopRoute();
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
      await tester.pumpAndSettle();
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
                        builder: (_) => OcrRegionEditor(image: image),
                      ),
                    );
                  },
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.text('Select text region'), findsOneWidget);
    final preview = find.byType(RawImage);
    await tester.dragFrom(
      tester.getTopLeft(preview) + const Offset(10, 10),
      const Offset(300, 180),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    for (var corner = 0; corner < 4; corner++) {
      final state = tester.state<OcrRegionEditorState>(
        find.byType(OcrRegionEditor),
      );
      await tester.dragFrom(
        tester.getTopLeft(preview) + const Offset(100, 80),
        const Offset(300, 180),
      );
      await tester.pump();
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
    await tester.tap(find.text('Recognize selected region'));
    await tester.pumpAndSettle();
    expect(result, const Rect.fromLTWH(0, 0, 1, 1));
    result = null;
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
