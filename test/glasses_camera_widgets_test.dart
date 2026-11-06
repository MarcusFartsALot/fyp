import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/pages/glasses_camera_widgets.dart';
import 'package:jm_notes/widgets/pages/glasses_capture_illustration.dart';

Future<Uint8List> _pixels(WidgetTester tester, GlobalKey boundary) async {
  final data = await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage();
    try {
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return Uint8List.fromList(raw!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
  return data!;
}

void main() {
  for (final (phase, period) in [
    (GlassesAnimationPhase.connecting, 2600),
    (GlassesAnimationPhase.capturing, 2000),
    (GlassesAnimationPhase.transferring, 2400),
    (GlassesAnimationPhase.preparing, 2200),
  ]) {
    testWidgets(
      'illustration $phase moves and returns to its starting pose every cycle',
      (tester) async {
        final boundary = GlobalKey();
        Widget screen(bool animate) => MaterialApp(
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: boundary,
                child: GlassesCaptureIllustration(
                  animate: animate,
                  phase: phase,
                  width: 240,
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(screen(false));
        await tester.runAsync(
          () => precacheImage(
            const ResizeImage(
              AssetImage('assets/glasses_capture.webp'),
              width: 480,
            ),
            tester.element(find.byType(GlassesCaptureIllustration)),
          ),
        );
        await tester.pump();
        await tester.pumpWidget(screen(true));
        Future<Uint8List> pixels() => _pixels(tester, boundary);

        final start = await pixels();
        await tester.pump(Duration(milliseconds: period ~/ 4));
        final middle = await pixels();
        expect(middle, isNot(orderedEquals(start)));
        await tester.pump(Duration(milliseconds: period - period ~/ 4));
        final end = await pixels();
        expect(end, orderedEquals(start));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('only connection artwork includes the glasses image', (
    tester,
  ) async {
    for (final phase in GlassesAnimationPhase.values) {
      await tester.pumpWidget(
        MaterialApp(home: GlassesCaptureIllustration(phase: phase)),
      );
      expect(
        find.byType(Image),
        phase == GlassesAnimationPhase.connecting
            ? findsOneWidget
            : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('glasses_process_art')),
        phase == GlassesAnimationPhase.connecting
            ? findsNothing
            : findsOneWidget,
      );
    }
  });

  for (final dark in [false, true]) {
    for (final size in [const Size(320, 640), const Size(640, 360)]) {
      for (final stage in ['capturing', 'transferring', 'saving']) {
        testWidgets(
          'transfer fits ${size.width}x${size.height} with large text dark=$dark stage=$stage',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final snapshot = Platform.environment['GLASSES_UI_PREVIEW'] == '1';
            if (snapshot) {
              await (FontLoader('PreviewFont')..addFont(
                rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
              )).load();
              await (FontLoader('MaterialIcons')..addFont(
                rootBundle.load('fonts/MaterialIcons-Regular.otf'),
              )).load();
            }
            final boundary = GlobalKey();
            await tester.pumpWidget(
              MaterialApp(
                theme: ThemeData(
                  brightness: dark ? Brightness.dark : Brightness.light,
                  colorSchemeSeed: const Color(0xff7695e5),
                  fontFamily: snapshot ? 'PreviewFont' : null,
                ),
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(snapshot ? 1 : 2),
                        disableAnimations: true,
                      ),
                      child: RepaintBoundary(key: boundary, child: child!),
                    ),
                home: Scaffold(
                  appBar: AppBar(title: const Text('Glasses camera')),
                  body: GlassesPhotoProgress(stage: stage, fraction: .4),
                  bottomNavigationBar: SafeArea(
                    child: TextButton(
                      onPressed: () {},
                      child: const Text('Cancel capture'),
                    ),
                  ),
                ),
              ),
            );
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 60)),
            );
            await tester.pump(const Duration(milliseconds: 220));
            expect(tester.takeException(), isNull);
            expect(find.byType(GlassesCaptureIllustration), findsOneWidget);
            expect(find.text('Cancel capture'), findsOneWidget);
            expect(find.byType(LinearProgressIndicator), findsOneWidget);
            if (stage == 'transferring') {
              expect(find.text('40%'), findsOneWidget);
            } else {
              expect(find.text('40%'), findsNothing);
            }
            if (snapshot && size.width == 320) {
              await tester.runAsync(() async {
                final render =
                    boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary;
                final image = await render.toImage(pixelRatio: 2);
                try {
                  final data = await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  final file = File(
                    'build/diagnostics/glasses-ui/$stage-$dark.png',
                  );
                  await file.parent.create(recursive: true);
                  await file.writeAsBytes(data!.buffer.asUint8List());
                } finally {
                  image.dispose();
                }
              });
            }
          },
        );
      }
    }
  }

  testWidgets(
    'stalled SDK progress still has motion without inventing percentage; reduced motion stops it',
    (tester) async {
      final boundary = GlobalKey();
      Widget screen(bool reduced) => MaterialApp(
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: child!,
            ),
        home: Scaffold(
          body: RepaintBoundary(
            key: boundary,
            child: const GlassesPhotoProgress(
              stage: 'transferring',
              fraction: .4,
            ),
          ),
        ),
      );
      await tester.pumpWidget(screen(false));
      final start = await _pixels(tester, boundary);
      await tester.pump(const Duration(milliseconds: 650));
      expect(await _pixels(tester, boundary), isNot(orderedEquals(start)));
      expect(find.text('40%'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .4,
      );
      await tester.pumpWidget(screen(true));
      final stopped = await _pixels(tester, boundary);
      await tester.pump(const Duration(milliseconds: 650));
      expect(await _pixels(tester, boundary), orderedEquals(stopped));
      expect(tester.takeException(), isNull);
    },
  );
}
