import 'support/pump_with_io.dart';
import 'dart:io';
import 'dart:convert';
import 'package:jm_notes/services/ocr_image_file.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/pages/ocr_region_editor.dart';

void main() {
  testWidgets(
    'original JPEG orientation is honored without recompressing the captured image',
    (tester) async {
      final root = await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp('jm-exif-');
        await File('${root.path}/source.jpg').writeAsBytes(
          base64Decode(
            '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAoADwDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD3+iiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKAP//Z',
          ),
        );
        return root;
      });
      addTearDown(() => root!.delete(recursive: true));
      final image = await tester.runAsync(
        () => decodeOcrFile('${root!.path}/source.jpg'),
      );
      expect(image!.width, 40);
      expect(image.height, 60);
      image.dispose();
    },
  );

  for (final crop in [false, true]) {
    testWidgets(
      'selection owns its temporary file without changing the source crop=$crop',
      (tester) async {
        final root = await tester.runAsync(() async {
          final root = await Directory.systemTemp.createTemp('jm-crop-io-');
          final recorder = ui.PictureRecorder();
          Canvas(recorder).drawColor(Colors.white, BlendMode.src);
          final picture = recorder.endRecording();
          final image = await picture.toImage(300, 400);
          picture.dispose();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File(
            '${root.path}/source.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          return root;
        });
        addTearDown(() => root!.delete(recursive: true));
        const channel = MethodChannel('plugins.flutter.io/path_provider');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (_) async => root!.path);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        File? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: TextButton(
                      onPressed:
                          () async =>
                              result = await selectOcrRegion(
                                context,
                                '${root!.path}/source.png',
                              ),
                      child: const Text('Import'),
                    ),
                  ),
            ),
          ),
        );
        await tester.runAsync(() async {
          await tester.tap(find.text('Import'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await pumpWithIo(tester);
        if (crop) {
          await tester.drag(
            find.byKey(const ValueKey('ocr_corner_0')),
            const Offset(60, 60),
          );
          await tester.pump();
        }
        await tester.tap(find.text('Extract text'));
        await pumpWithIo(tester);
        await tester.runAsync(() async {
          for (var i = 0; i < 100 && result == null; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(result, isNotNull);
          final source = File('${root!.path}/source.png');
          expect(result!.parent.path, isNot(source.parent.path));
          final sourceBytes = await source.readAsBytes();
          final output = await result!.readAsBytes();
          if (!crop) {
            expect(output, sourceBytes);
          } else {
            final codec = await ui.instantiateImageCodec(output);
            final image = (await codec.getNextFrame()).image;
            codec.dispose();
            expect(image.width, lessThan(300));
            expect(image.height, lessThan(400));
            image.dispose();
          }
          await result!.parent.delete(recursive: true);
          expect(await source.exists(), isTrue);
          expect(await source.readAsBytes(), sourceBytes);
        });
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'large photos use a bounded framing preview but the crop keeps original resolution',
    (tester) async {
      final root = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'jm-large-crop-',
        );
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(Colors.white, BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(2400, 1600);
        picture.dispose();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File(
          '${directory.path}/source.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        return directory;
      });
      addTearDown(() => root!.delete(recursive: true));
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => root!.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      File? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () async =>
                            result = await selectOcrRegion(
                              context,
                              '${root!.path}/source.png',
                            ),
                    child: const Text('Import'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('Import'));
      for (
        var i = 0;
        i < 50 && find.byType(OcrRegionEditor).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await pumpWithIo(tester);
      }
      final editor = tester.widget<OcrRegionEditor>(
        find.byType(OcrRegionEditor),
      );
      expect(editor.image.width, 1600);
      expect(editor.image.height, lessThanOrEqualTo(1600));
      await tester.drag(
        find.byKey(const ValueKey('ocr_corner_0')),
        const Offset(10, 10),
      );
      await tester.pump();
      final region =
          tester
              .state<OcrRegionEditorState>(find.byType(OcrRegionEditor))
              .region;
      await tester.tap(find.text('Extract text'));
      await pumpWithIo(tester);
      for (var i = 0; i < 100 && result == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(result, isNotNull);
      await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(
          await result!.readAsBytes(),
        );
        final crop = (await codec.getNextFrame()).image;
        codec.dispose();
        expect(crop.width, (2400 * region.width).ceil());
        expect(crop.height, (1600 * region.height).ceil());
        expect(crop.width, greaterThan(1600));
        crop.dispose();
        await result!.parent.delete(recursive: true);
        expect(await File('${root!.path}/source.png').exists(), isTrue);
      });
      expect(tester.takeException(), isNull);
    },
  );
}
