import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';
import 'package:jm_notes/widgets/pages/glasses_camera_launcher_screen.dart';

class _Source extends MetaGlassesCaptureSource {
  var pending = Completer<GlassesCapture?>();
  int opens = 0;
  int closes = 0;
  void Function()? ready;
  void Function()? closing;
  @override
  Future<GlassesCapture?> openCamera({
    required bool dark,
    required double textScale,
    void Function()? onPhotoReady,
    void Function()? onCameraClosing,
  }) {
    opens++;
    ready = onPhotoReady;
    closing = onCameraClosing;
    return pending.future;
  }

  @override
  Future<void> cancelOpenCamera() async {
    closes++;
    pending.complete(null);
  }
}

void main() {
  testWidgets(
    'native cancellation reveals the editor while cleanup retains the route guard',
    (tester) async {
      final source = _Source();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () => Navigator.of(context).push(
                          PageRouteBuilder<void>(
                            opaque: false,
                            pageBuilder:
                                (_, __, ___) => GlassesCameraLauncherScreen(
                                  source: source,
                                  dark: true,
                                  textScale: 1,
                                ),
                          ),
                        ),
                    child: const Text('Editor'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('Editor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Connecting to your glasses'), findsOneWidget);
      source.closing!();
      await tester.pump();
      expect(find.text('Connecting to your glasses'), findsNothing);
      expect(find.text('Editor'), findsOneWidget);
      expect(source.pending.isCompleted, isFalse);
      expect(find.byType(GlassesCameraLauncherScreen), findsOneWidget);
      source.pending.complete(null);
      await tester.pumpAndSettle();
      expect(find.byType(GlassesCameraLauncherScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed launch stays in one recovery state and retry starts a fresh launch',
    (tester) async {
      final source = _Source();
      await tester.pumpWidget(
        MaterialApp(
          home: GlassesCameraLauncherScreen(
            source: source,
            dark: true,
            textScale: 1,
          ),
        ),
      );
      await tester.pump();
      source.pending.completeError(
        const GlassesCaptureException(
          'camera_start_timeout',
          'The camera did not open\nTry again',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('The camera did not open\nTry again'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Connecting to your glasses'), findsNothing);
      source.pending = Completer<GlassesCapture?>();
      await tester.tap(find.text('Open live camera'));
      await tester.pump();
      expect(source.opens, 2);
      expect(find.text('Connecting to your glasses'), findsOneWidget);
      expect(find.text('The camera did not open\nTry again'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(source.closes, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'startup gives immediate connection guidance and back cancels the pending native launch',
    (tester) async {
      final source = _Source();
      var returned = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => TextButton(
                  onPressed: () async {
                    final result = await Navigator.of(
                      context,
                    ).push<GlassesCapture>(
                      MaterialPageRoute(
                        builder:
                            (_) => GlassesCameraLauncherScreen(
                              source: source,
                              dark: true,
                              textScale: 1,
                            ),
                      ),
                    );
                    expect(result, isNull);
                    returned = true;
                  },
                  child: const Text('Open'),
                ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Connecting to your glasses'), findsOneWidget);
      expect(find.textContaining('Connect them in Meta AI'), findsOneWidget);
      expect(source.opens, 1);
      expect(source.pending.isCompleted, isFalse);
      source.ready!();
      await tester.pump();
      expect(find.text('Opening your photo'), findsOneWidget);
      expect(find.text('Connecting to your glasses'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(source.closes, 1);
      expect(returned, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
