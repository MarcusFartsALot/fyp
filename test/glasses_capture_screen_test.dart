import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';
import 'package:jm_notes/widgets/pages/glasses_capture_screen.dart';

class _Capture extends GlassesCapture {
  _Capture() : super(Directory('unused'), 'unused/capture.jpg');
  int disposals = 0;
  @override
  Future<void> dispose() async => disposals++;
}

class _Source implements GlassesCaptureSource {
  _Source() {
    addTearDown(_events.close);
  }
  final _events = StreamController<GlassesCameraEvent>.broadcast();
  Completer<void>? pendingStop;
  int opens = 0;
  int shutters = 0;
  int cancellations = 0;
  int reconnections = 0;
  int metaOpens = 0;
  int updateRequests = 0;
  GlassesCaptureException? setupError;
  Completer<GlassesLivePreview>? pendingStart;
  Completer<GlassesCapture>? pendingPhoto;
  final photo = _Capture();
  @override
  Stream<GlassesCameraEvent> get events => _events.stream;
  void emit(GlassesCameraEvent event) => _events.add(event);
  @override
  Future<GlassesLivePreview> startPreview() async {
    opens++;
    if (setupError != null) throw setupError!;
    return pendingStart?.future ??
        const GlassesLivePreview(textureId: 1, width: 720, height: 1280);
  }

  @override
  Future<void> capture() async {
    shutters++;
  }

  @override
  Future<GlassesCapture> takePhoto() async => pendingPhoto?.future ?? photo;
  @override
  Future<void> cancel() async {
    cancellations++;
    await pendingStop?.future;
  }

  @override
  Future<void> reconnect() async {
    reconnections++;
  }

  @override
  Future<void> openMetaAI() async {
    metaOpens++;
  }

  @override
  Future<void> openGlassesUpdate() async {
    updateRequests++;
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
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.text('Open capture'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  testWidgets(
    'opens a live preview without capturing; repeated shutter captures once',
    (tester) async {
      final source = _Source();
      GlassesCapture? result;
      await open(tester, source, (value) => result = value);
      expect(source.opens, 1);
      expect(source.shutters, 0);
      expect(find.byType(Texture), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      expect(source.shutters, 1);
      source.emit(const GlassesCameraEvent('captured'));
      await tester.pumpAndSettle();
      expect(result, same(source.photo));
      expect(source.photo.disposals, 0);
      expect(source.cancellations, 1);
      expect(find.text('Editor'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('back from an idle preview stops its camera exactly once', (
    tester,
  ) async {
    final source = _Source();
    await open(tester, source, (_) {});
    await tester.binding.handlePopRoute();
    expect(source.cancellations, 1);
    await tester.pumpAndSettle();
    expect(source.cancellations, 1);
    expect(find.text('Editor'), findsOneWidget);
  });

  testWidgets(
    'back during setup cancels; a late preview cannot reopen the route',
    (tester) async {
      final source = _Source()..pendingStart = Completer<GlassesLivePreview>();
      await open(tester, source, (_) {});
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Open live camera'), findsNothing);
      await tester.binding.handlePopRoute();
      source.pendingStart!.complete(
        const GlassesLivePreview(textureId: 1, width: 720, height: 1280),
      );
      await tester.pumpAndSettle();
      expect(source.cancellations, 1);
      expect(find.text('Editor'), findsOneWidget);
      expect(find.byType(Texture), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('late photo after back is disposed and cannot pop the editor', (
    tester,
  ) async {
    final source = _Source()..pendingPhoto = Completer<GlassesCapture>();
    GlassesCapture? result;
    await open(tester, source, (value) => result = value);
    source.emit(const GlassesCameraEvent('captured'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    source.pendingPhoto!.complete(source.photo);
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(source.photo.disposals, 1);
    expect(source.cancellations, 1);
    expect(find.text('Editor'), findsOneWidget);
    expect(Navigator.of(tester.element(find.text('Editor'))).canPop(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a glasses-button capture uses the same result route without phone shutter',
    (tester) async {
      final source = _Source();
      GlassesCapture? result;
      await open(tester, source, (value) => result = value);
      expect(find.textContaining('glasses button'), findsNothing);
      expect(find.textContaining('Hold your head steady'), findsOneWidget);
      source.emit(const GlassesCameraEvent('button', hardwareCapture: true));
      await tester.pump();
      expect(find.textContaining('Hold your head steady'), findsOneWidget);
      expect(find.textContaining('glasses button'), findsOneWidget);
      source.emit(const GlassesCameraEvent('capturing'));
      await tester.pump();
      expect(find.byType(Texture), findsNothing);
      expect(find.text('Taking your photo'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
      source.emit(const GlassesCameraEvent('captured'));
      await tester.pumpAndSettle();
      expect(result, same(source.photo));
      expect(source.shutters, 0);
      expect(source.cancellations, 1);
    },
  );

  testWidgets(
    'photo failure releases the shutter and closes the failed session',
    (tester) async {
      final source = _Source();
      await open(tester, source, (_) {});
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      source.emit(
        const GlassesCameraEvent(
          'error',
          code: 'capture_timeout',
          message: 'Keep your phone nearby and try again',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Keep your phone nearby and try again'), findsOneWidget);
      expect(find.byType(Texture), findsNothing);
      expect(find.text('Open live camera'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(source.shutters, 1);
      expect(source.cancellations, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'background closes live camera; returning does not capture or restart it',
    (tester) async {
      final source = _Source();
      await open(tester, source, (_) {});
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(source.cancellations, 1);
      expect(find.byType(Texture), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(source.opens, 1);
      await tester.tap(find.text('Open live camera'));
      await tester.pumpAndSettle();
      expect(source.opens, 2);
      expect(source.shutters, 0);
      expect(find.byType(Texture), findsOneWidget);
    },
  );

  testWidgets('Meta AI consent during setup does not cancel registration', (
    tester,
  ) async {
    final source = _Source()..pendingStart = Completer<GlassesLivePreview>();
    await open(tester, source, (_) {});
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(source.cancellations, 0);
    source.pendingStart!.complete(
      const GlassesLivePreview(textureId: 1, width: 720, height: 1280),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Texture), findsOneWidget);
  });

  testWidgets(
    'Developer Mode error offers reconnect, then preview without a photo',
    (tester) async {
      final source =
          _Source()
            ..setupError = const GlassesCaptureException(
              'developer_mode_required',
              'Reconnect this app in Meta AI',
            );
      await open(tester, source, (_) {});
      expect(find.text('Reconnect Meta AI'), findsOneWidget);
      source.setupError = null;
      await tester.tap(find.text('Reconnect Meta AI'));
      await tester.pumpAndSettle();
      expect(source.reconnections, 1);
      expect(source.opens, 2);
      expect(source.shutters, 0);
      expect(find.byType(Texture), findsOneWidget);
    },
  );

  testWidgets('denied Nearby access has a phone settings action', (
    tester,
  ) async {
    final source =
        _Source()
          ..setupError = const GlassesCaptureException(
            'nearby_permission_denied',
            'Allow Nearby devices access',
          );
    await open(tester, source, (_) {});
    expect(find.text('Open phone settings'), findsOneWidget);
    expect(find.text('Open live camera'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'received photo opens the next step without waiting for slow camera teardown',
    (tester) async {
      final source = _Source()..pendingStop = Completer<void>();
      GlassesCapture? result;
      await open(tester, source, (value) => result = value);
      source.emit(const GlassesCameraEvent('captured'));
      await tester.pumpAndSettle();
      expect(result, same(source.photo));
      expect(source.cancellations, 1);
      expect(source.photo.disposals, 0);
      source.pendingStop!.complete();
      await tester.pump();
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'camera preview and recovery fit a small phone with large text dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final source = _Source();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
            ),
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
            home: GlassesCaptureScreen(service: source),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        source.emit(
          const GlassesCameraEvent(
            'error',
            code: 'session_ended',
            message:
                'The glasses ended the session; reconnect Meta AI or check its glasses DAT package',
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'capture replaces the paused preview with transfer feedback and real progress',
    (tester) async {
      final source = _Source();
      await open(tester, source, (_) {});
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      source.emit(const GlassesCameraEvent('transferring', fraction: .4));
      await tester.pump();
      expect(find.text('40%'), findsOneWidget);
      expect(find.byType(Texture), findsNothing);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .4,
      );
      source.emit(const GlassesCameraEvent('saving'));
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
      source.emit(const GlassesCameraEvent('captured'));
      await tester.pumpAndSettle();
      expect(source.shutters, 1);
      expect(source.photo.disposals, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'failed capture ignores late live and captured events from the closed session',
    (tester) async {
      final source = _Source();
      await open(tester, source, (_) {});
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      source.emit(
        const GlassesCameraEvent(
          'error',
          message: 'The photo transfer stopped',
        ),
      );
      await tester.pump();
      expect(find.text('The photo transfer stopped'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.byWidgetPredicate((widget) => widget is FilledButton),
            )
            .onPressed,
        isNotNull,
      );
      source.emit(const GlassesCameraEvent('live'));
      source.emit(const GlassesCameraEvent('captured'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.byWidgetPredicate((widget) => widget is FilledButton),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.byType(Texture), findsNothing);
      expect(source.photo.disposals, 0);
      expect(source.cancellations, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'SDK link failure opens Meta AI without unregistering or starting another camera',
    (tester) async {
      final source =
          _Source()
            ..setupError = const GlassesCaptureException(
              'dat_connection_unavailable',
              'Reconnect the glasses in Meta AI',
            );
      await open(tester, source, (_) {});
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Reconnect the glasses in Meta AI'), findsOneWidget);
      expect(find.text('Open Meta AI'), findsOneWidget);
      await tester.tap(find.text('Open Meta AI'));
      await tester.pumpAndSettle();
      expect(source.metaOpens, 1);
      expect(source.reconnections, 0);
      expect(source.opens, 1);
      expect(source.shutters, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'a slow original transfer stays responsive and can be cancelled',
    (tester) async {
      final source = _Source();
      GlassesCapture? result;
      await open(tester, source, (value) => result = value);
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      source.emit(const GlassesCameraEvent('transferring', fraction: .3));
      await tester.pump(const Duration(seconds: 35));
      expect(find.text('Receiving your photo'), findsOneWidget);
      expect(find.text('30%'), findsOneWidget);
      expect(source.shutters, 1);
      await tester.tap(find.text('Cancel capture'));
      await tester.pumpAndSettle();
      expect(source.cancellations, 1);
      expect(result, isNull);
      expect(find.text('Editor'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'failed transfer offers a new camera instead of resuming old bytes',
    (tester) async {
      final source = _Source();
      await open(tester, source, (_) {});
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      source.emit(const GlassesCameraEvent('transferring', fraction: .7));
      await tester.pump();
      source.emit(
        const GlassesCameraEvent(
          'error',
          code: 'photo_transfer_failed',
          message: 'Take another photo',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry transfer'), findsNothing);
      expect(find.text('Open live camera'), findsOneWidget);
      expect(find.text('Receiving photo…'), findsNothing);
      await tester.tap(find.text('Open live camera'));
      await tester.pumpAndSettle();
      expect(source.opens, 2);
      await tester.tap(find.byKey(const ValueKey('glasses_shutter')));
      source.emit(const GlassesCameraEvent('capturing'));
      await tester.pump();
      expect(find.text('Taking your photo'), findsOneWidget);
      expect(source.shutters, 2);
      source.emit(const GlassesCameraEvent('captured'));
      await tester.pumpAndSettle();
      expect(source.cancellations, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
