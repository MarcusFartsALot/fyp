import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';
import 'package:jm_notes/widgets/pages/glasses_capture_screen.dart';

class _Source implements GlassesCaptureSource {
  final stream = StreamController<GlassesCameraEvent>.broadcast();
  final stop = Completer<void>();
  var opens = 0;
  var cancellations = 0;
  GlassesCaptureException? failure;
  @override
  Stream<GlassesCameraEvent> get events => stream.stream;
  @override
  Future<GlassesLivePreview> startPreview() async {
    opens++;
    if (failure != null) throw failure!;
    return const GlassesLivePreview(textureId: 1, width: 720, height: 1280);
  }

  @override
  Future<void> capture() async {}
  @override
  Future<void> cancel() async {
    cancellations++;
    await stop.future;
  }

  @override
  Future<GlassesCapture> takePhoto() async =>
      GlassesCapture(Directory('unused'), 'unused/capture.jpg');
  @override
  Future<void> reconnect() async {}
  @override
  Future<void> openGlassesUpdate() async {}
  @override
  Future<void> openMetaAI() async {}
  Future<void> close() async {
    if (!stop.isCompleted) stop.complete();
    await stream.close();
  }
}

void main() {
  testWidgets(
    'isolated back returns cancellation without waiting for a stuck SDK stop',
    (tester) async {
      final source = _Source();
      addTearDown(source.close);
      var returned = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: GlassesCaptureScreen(
            service: source,
            onFinished: (photo) async {
              expect(photo, isNull);
              returned++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      expect(returned, 1);
      expect(source.cancellations, 1);
      expect(source.stop.isCompleted, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed transfer retries in a new process even while old cancellation is blocked',
    (tester) async {
      final source = _Source();
      addTearDown(source.close);
      final restarts = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: GlassesCaptureScreen(
            service: source,
            onFinished: (_) async {},
            onRestart: (reconnect) async => restarts.add(reconnect),
          ),
        ),
      );
      await tester.pumpAndSettle();
      source.stream.add(const GlassesCameraEvent('transferring', fraction: .7));
      await tester.pump();
      source.stream.add(
        const GlassesCameraEvent(
          'error',
          code: 'photo_transfer_failed',
          message: 'The photo could not be received',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(Texture), findsNothing);
      expect(source.stop.isCompleted, isFalse);
      await tester.tap(find.text('Open live camera'));
      await tester.pumpAndSettle();
      expect(restarts, [false]);
      expect(source.opens, 1);
      expect(source.cancellations, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'retry after a blocked native call requests a fresh process, not the old worker',
    (tester) async {
      final source =
          _Source()
            ..failure = const GlassesCaptureException(
              'sdk_connection_busy',
              'SDK stalled',
            );
      source.stop.complete();
      addTearDown(source.close);
      final restarts = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: GlassesCaptureScreen(
            service: source,
            onFinished: (_) async {},
            onRestart: (reconnect) async => restarts.add(reconnect),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(source.opens, 1);
      expect(restarts, isEmpty);
      await tester.tap(find.text('Open live camera'));
      await tester.pumpAndSettle();
      expect(restarts, [false]);
      expect(source.opens, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
