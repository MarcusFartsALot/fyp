import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';
import 'package:jm_notes/widgets/pages/glasses_capture_screen.dart';

class _Capture extends GlassesCapture {
  _Capture() : super(Directory('unused'), 'unused/capture.png');
  int disposals = 0;
  @override
  Future<void> dispose() async => disposals++;
}

class _Source implements GlassesCaptureSource {
  final pending = <Completer<GlassesCapture>>[];
  int cancellations = 0;
  bool failCancel = false;
  @override
  Future<GlassesCapture> capture() {
    final request = Completer<GlassesCapture>();
    pending.add(request);
    return request.future;
  }

  @override
  Future<void> cancel() async {
    cancellations++;
    if (failCancel) throw PlatformException(code: 'disconnected');
  }
}

void main() {
  Future<void> open(
    WidgetTester tester,
    _Source source,
    ValueChanged<GlassesCapture?> result,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  child: const Text('Open editor'),
                  onPressed:
                      () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder:
                              (context) => Scaffold(
                                body: Column(
                                  children: [
                                    const Text('Editor'),
                                    TextButton(
                                      child: const Text('Open capture'),
                                      onPressed: () async {
                                        final capture = await Navigator.of(
                                          context,
                                        ).push<GlassesCapture>(
                                          MaterialPageRoute(
                                            builder:
                                                (_) => GlassesCaptureScreen(
                                                  service: source,
                                                ),
                                          ),
                                        );
                                        result(capture);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                        ),
                      ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open capture'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'double tap captures once and success does not cancel or delete the result',
    (tester) async {
      final source = _Source();
      GlassesCapture? result;
      await open(tester, source, (value) => result = value);
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<ResizeImage>());
      final scale = MediaQuery.devicePixelRatioOf(
        tester.element(find.byType(Image)),
      );
      expect((image.image as ResizeImage).height, (300 * scale).ceil());
      await tester.tap(find.text('Capture sample'));
      await tester.tap(find.text('Capture sample'));
      expect(source.pending, hasLength(1));
      final capture = _Capture();
      source.pending.single.complete(capture);
      await tester.pumpAndSettle();
      expect(result, same(capture));
      expect(capture.disposals, 0, reason: 'The caller owns an accepted image');
      expect(source.cancellations, 0);
      expect(find.text('Editor'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'back during capture cancels once and a late result cannot pop the editor',
    (tester) async {
      final source = _Source()..failCancel = true;
      GlassesCapture? result;
      await open(tester, source, (value) => result = value);
      await tester.tap(find.text('Capture sample'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      expect(
        source.cancellations,
        1,
        reason: 'Cancel before the exit animation finishes',
      );
      final capture = _Capture();
      source.pending.single.complete(capture);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(capture.disposals, 1);
      expect(source.cancellations, 1);
      expect(find.text('Editor'), findsOneWidget);
      expect(
        Navigator.of(tester.element(find.text('Editor'))).canPop(),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('capture failure can be retried without leaving the screen', (
    tester,
  ) async {
    final source = _Source();
    GlassesCapture? result;
    await open(tester, source, (value) => result = value);
    await tester.tap(find.text('Capture sample'));
    source.pending.single.completeError(
      PlatformException(code: 'mock_capture'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Capture did not complete'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Capture sample'), 100);
    await tester.tap(find.text('Capture sample'));
    expect(source.pending, hasLength(2));
    final capture = _Capture();
    source.pending.last.complete(capture);
    await tester.pumpAndSettle();
    expect(result, same(capture));
    expect(source.cancellations, 0);
    expect(tester.takeException(), isNull);
  });
}
