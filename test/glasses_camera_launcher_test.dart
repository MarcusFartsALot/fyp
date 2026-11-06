import 'dart:io';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory base;
  setUp(
    () async =>
        base = await Directory.systemTemp.createTemp('jm_camera_launch_test_'),
  );
  tearDown(() async {
    messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.launcher, null);
    await base.delete(recursive: true);
  });

  test(
    'photo-ready handoff ignores notifications from another launch',
    () async {
      final result = Completer<void>();
      String? request;
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.launcher, (
        call,
      ) async {
        request = call.arguments['request'];
        await result.future;
        return null;
      });
      var ready = 0;
      var closing = 0;
      final photo = MetaGlassesCaptureSource().openCamera(
        dark: true,
        textScale: 1,
        onPhotoReady: () => ready++,
        onCameraClosing: () => closing++,
      );
      await Future<void>.delayed(Duration.zero);
      for (final token in ['old-launch', request!]) {
        for (final event in ['photoReady', 'cameraClosing']) {
          await messenger.handlePlatformMessage(
            MetaGlassesCaptureSource.launcher.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(event, {'request': token}),
            ),
            (_) {},
          );
        }
      }
      expect(ready, 1);
      expect(closing, 1);
      expect(result.isCompleted, isFalse);
      result.complete();
      expect(await photo, isNull);
    },
  );

  test(
    'rapid repeated opens do not create duplicate native camera flows',
    () async {
      final pending = Completer<Map<String, dynamic>?>();
      var opens = 0;
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.launcher, (
        _,
      ) {
        opens++;
        return pending.future;
      });
      final first = MetaGlassesCaptureSource().openCamera(
        dark: true,
        textScale: 1,
      );
      await Future<void>.delayed(Duration.zero);
      final second = await MetaGlassesCaptureSource().openCamera(
        dark: true,
        textScale: 1,
      );
      expect(second, isNull);
      expect(opens, 1);
      pending.complete(null);
      expect(await first, isNull);
    },
  );

  test('only the source owning a pending launch can cancel it', () async {
    final pending = Completer<void>();
    final methods = <String>[];
    messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.launcher, (
      call,
    ) async {
      methods.add(call.method);
      if (call.method == 'openCamera') {
        await pending.future;
      } else if (call.method == 'closeCamera') {
        pending.complete();
      }
      return null;
    });
    final owner = MetaGlassesCaptureSource();
    final opening = owner.openCamera(dark: true, textScale: 1);
    await Future<void>.delayed(Duration.zero);
    await MetaGlassesCaptureSource().cancelOpenCamera();
    expect(methods, ['openCamera']);
    await owner.cancelOpenCamera();
    expect(await opening, isNull);
    expect(methods, ['openCamera', 'closeCamera']);
  });

  test(
    'isolated result transfers the entire session directory to the crop owner',
    () async {
      final root =
          await Directory('${base.path}/jm_glasses_session_test').create();
      final child =
          await Directory('${root.path}/jm_glasses_capture_test').create();
      final photo = await File(
        '${child.path}/capture.jpg',
      ).writeAsBytes([1, 2, 3]);
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.launcher, (
        call,
      ) async {
        expect(call.method, 'openCamera');
        expect(call.arguments['dark'], true);
        expect(call.arguments['textScale'], 1.2);
        expect(call.arguments['request'], isA<String>());
        return {'directory': root.path, 'path': photo.path};
      });
      final result = await MetaGlassesCaptureSource(
        temporaryDirectory: () async => base,
      ).openCamera(dark: true, textScale: 1.2);
      expect(result, isNotNull);
      expect(await photo.readAsBytes(), [1, 2, 3]);
      await result!.dispose();
      expect(await root.exists(), isFalse);
      expect(await base.exists(), isTrue);
    },
  );

  test(
    'native cancellation returns no photo and allocates no Dart session',
    () async {
      messenger.setMockMethodCallHandler(
        MetaGlassesCaptureSource.launcher,
        (_) async => null,
      );
      final result = await MetaGlassesCaptureSource(
        temporaryDirectory: () async => throw StateError('Not needed'),
      ).openCamera(dark: false, textScale: 1);
      expect(result, isNull);
      expect(await base.list().toList(), isEmpty);
    },
  );

  test(
    'a path outside a validated owned directory cannot be adopted or deleted',
    () async {
      final keep = await File('${base.path}/keep.jpg').writeAsBytes([4]);
      messenger.setMockMethodCallHandler(
        MetaGlassesCaptureSource.launcher,
        (_) async => {'directory': base.path, 'path': keep.path},
      );
      await expectLater(
        MetaGlassesCaptureSource(
          temporaryDirectory: () async => base,
        ).openCamera(dark: false, textScale: 1),
        throwsA(isA<GlassesCaptureException>()),
      );
      expect(await keep.readAsBytes(), [4]);
    },
  );

  test(
    'partial result fails and cleans only the verified owned session',
    () async {
      final root =
          await Directory('${base.path}/jm_glasses_session_test').create();
      final child =
          await Directory('${root.path}/jm_glasses_capture_test').create();
      final partial = await File(
        '${child.path}/capture.partial',
      ).writeAsBytes([1]);
      final keep = await File('${base.path}/keep.txt').writeAsString('keep');
      messenger.setMockMethodCallHandler(
        MetaGlassesCaptureSource.launcher,
        (_) async => {'directory': root.path, 'path': partial.path},
      );
      await expectLater(
        MetaGlassesCaptureSource(
          temporaryDirectory: () async => base,
        ).openCamera(dark: false, textScale: 1),
        throwsA(isA<GlassesCaptureException>()),
      );
      expect(await root.exists(), isFalse);
      expect(await keep.readAsString(), 'keep');
    },
  );
}
