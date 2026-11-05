import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/pages/ocr_region_editor.dart';

void main() {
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
        await tester.runAsync(() => tester.tap(find.text('Import')));
        // File IO and image decoding use real time, while pumpAndSettle advances
        // the fake test clock. Wait for the actual editor instead of assuming
        // decoding always finishes within 50 ms on a loaded Windows runner.
        for (
          var attempt = 0;
          attempt < 500 && find.text('Extract text').evaluate().isEmpty;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(find.text('Extract text'), findsOneWidget);
        if (crop) {
          await tester.drag(
            find.byKey(const ValueKey('ocr_corner_0')),
            const Offset(60, 60),
          );
          await tester.pump();
        }
        await tester.tap(find.text('Extract text'));
        await tester.pumpAndSettle();
        for (var attempt = 0; attempt < 500 && result == null; attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(result, isNotNull);
        await tester.runAsync(() async {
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
}
