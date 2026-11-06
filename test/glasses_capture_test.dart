import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const preview = {'textureId': 7, 'width': 720, 'height': 1280};
  Map<String, dynamic> reply(MethodCall call) => {
    ...preview,
    'protocol': MetaGlassesCaptureSource.protocolVersion,
    'session': (call.arguments as Map)['session'],
  };
  Matcher failure(String code) =>
      isA<GlassesCaptureException>().having((e) => e.code, 'code', code);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('jm_capture_test_');
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, null);
    await root.delete(recursive: true);
  });

  test(
    'preview does not capture; accepted image survives stopping the camera',
    () async {
      final original = File('${root.path}/keep.txt');
      await original.writeAsString('keep');
      File? output;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
        call,
      ) async {
        calls.add(call.method);
        if (call.method == 'startPreview') {
          final args = Map<String, dynamic>.from(call.arguments as Map);
          expect(args.keys, containsAll(['output', 'session']));
          expect(args['session'], isA<String>());
          output = File(args['output'] as String);
          return reply(call);
        }
        if (call.method == 'capture') await output!.writeAsBytes([1, 2, 3]);
        {
          return null;
        }
      });
      final source = MetaGlassesCaptureSource(
        temporaryDirectory: () async => root,
      );
      final live = await source.startPreview();
      expect(live.textureId, 7);
      expect(await output!.exists(), isFalse);
      await source.capture();
      final capture = await source.takePhoto();
      await source.cancel();
      expect(calls, ['startPreview', 'capture', 'cancel']);
      expect(await File(capture.path).length(), 3);
      await Future.wait([capture.dispose(), capture.dispose()]);
      expect(await capture.directory.exists(), isFalse);
      expect(await original.readAsString(), 'keep');
    },
  );

  test('Meta app actions do not capture a photo', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
      call,
    ) async {
      calls.add(call.method);
      return null;
    });
    final source = MetaGlassesCaptureSource();
    await source.reconnect();
    await source.openGlassesUpdate();
    await source.openMetaAI();
    expect(calls, ['reconnect', 'openGlassesUpdate', 'openMetaAI']);
  });

  test(
    'capture before live preview fails without calling native code',
    () async {
      await expectLater(
        MetaGlassesCaptureSource().capture(),
        throwsA(failure('camera_not_ready')),
      );
    },
  );

  test(
    'malformed preview metadata is rejected and its temporary image removed',
    () async {
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
        call,
      ) async {
        if (call.method == 'startPreview') {
          return {'textureId': 1, 'width': 0, 'height': 1280};
        }
        return null;
      });
      await expectLater(
        MetaGlassesCaptureSource(
          temporaryDirectory: () async => root,
        ).startPreview(),
        throwsA(failure('preview_failed')),
      );
      expect(await root.list().toList(), isEmpty);
    },
  );

  test('permission failure retains actionable error and cleans up', () async {
    messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
      call,
    ) async {
      if (call.method == 'startPreview') {
        throw PlatformException(
          code: 'camera_permission_denied',
          message: 'Approve camera access in Meta AI',
        );
      }
      return null;
    });
    await expectLater(
      MetaGlassesCaptureSource(
        temporaryDirectory: () async => root,
      ).startPreview(),
      throwsA(failure('camera_permission_denied')),
    );
    expect(await root.list().toList(), isEmpty);
  });

  test(
    'empty captured file is not transferred and cancellation removes it',
    () async {
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
        call,
      ) async {
        if (call.method == 'startPreview') {
          await File(
            (call.arguments as Map)['output'] as String,
          ).writeAsBytes([]);
          return reply(call);
        }
        return null;
      });
      final source = MetaGlassesCaptureSource(
        temporaryDirectory: () async => root,
      );
      await source.startPreview();
      await expectLater(source.takePhoto(), throwsA(failure('invalid_image')));
      await source.cancel();
      expect(await root.list().toList(), isEmpty);
    },
  );

  test('back while preparing files prevents starting the camera', () async {
    final directory = Completer<Directory>();
    final requestedDirectory = Completer<void>();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
      call,
    ) async {
      calls.add(call.method);
      return null;
    });
    final source = MetaGlassesCaptureSource(
      temporaryDirectory: () {
        requestedDirectory.complete();
        return directory.future;
      },
    );
    final pending = expectLater(
      source.startPreview(),
      throwsA(failure('capture_cancelled')),
    );
    await requestedDirectory.future;
    await source.cancel();
    directory.complete(root);
    await pending;
    expect(calls.where((method) => method == 'startPreview'), isEmpty);
    expect(await root.list().toList(), isEmpty);
  });

  test(
    'concurrent opens are rejected; cancellation waits for native stop before deleting',
    () async {
      final started = Completer<File>();
      final opened = Completer<Map<String, int>>();
      final stopping = Completer<void>();
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
        call,
      ) async {
        if (call.method == 'cancel') {
          await stopping.future;
          return null;
        }
        final file = File((call.arguments as Map)['output'] as String);
        await file.writeAsString('pending image');
        started.complete(file);
        return opened.future;
      });
      final source = MetaGlassesCaptureSource(
        temporaryDirectory: () async => root,
      );
      final pending = expectLater(
        source.startPreview(),
        throwsA(failure('capture_cancelled')),
      );
      final file = await started.future;
      await expectLater(source.startPreview(), throwsA(failure('busy')));
      final cancelled = source.cancel();
      expect(await file.exists(), isTrue);
      stopping.complete();
      await cancelled;
      opened.complete(preview);
      await pending;
      expect(await file.exists(), isFalse);
      expect(await root.list().toList(), isEmpty);
    },
  );

  test('cleanup tolerates an already missing capture directory', () async {
    await GlassesCapture(
      Directory('${root.path}/missing'),
      '${root.path}/missing/capture.jpg',
    ).dispose();
  });
  test(
    'a hung cancellation is bounded and late cleanup cannot delete the next photo',
    () async {
      final oldStop = Completer<void>();
      final outputs = <String, File>{};
      String? first;
      String? last;
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
        call,
      ) async {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final id = args['session'] as String;
        if (call.method == 'startPreview') {
          first ??= id;
          last = id;
          final output = File(args['output'] as String);
          await output.writeAsBytes([1, 2]);
          outputs[id] = output;
          return reply(call);
        }
        if (call.method == 'cancel' && id == first) await oldStop.future;
        return null;
      });
      final source = MetaGlassesCaptureSource(
        temporaryDirectory: () async => root,
        cancelTimeout: const Duration(milliseconds: 30),
      );
      await source.startPreview();
      await expectLater(
        source.cancel(),
        throwsA(failure('camera_cleanup_timeout')),
      );
      expect(await outputs[first]!.exists(), isTrue);
      await source.startPreview();
      expect(last, isNot(first));
      oldStop.complete();
      await Future.doWhile(() async {
        if (!await outputs[first]!.exists()) return false;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return true;
      }).timeout(const Duration(seconds: 2));
      expect(await outputs[last]!.exists(), isTrue);
      await source.capture();
      await source.cancel();
      expect(await root.list().toList(), isEmpty);
    },
  );

  test(
    'a late opening response cannot reset or cancel the next operation',
    () async {
      final started = Completer<void>();
      final latePreview = Completer<Map<String, int>>();
      var opens = 0;
      String? current;
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
        call,
      ) async {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        if (call.method == 'startPreview') {
          opens++;
          if (opens == 1) {
            started.complete();
            return latePreview.future;
          }
          current = args['session'] as String;
          return reply(call);
        }
        if (call.method == 'capture') expect(args['session'], current);
        return null;
      });
      final source = MetaGlassesCaptureSource(
        temporaryDirectory: () async => root,
      );
      final first = expectLater(
        source.startPreview(),
        throwsA(failure('capture_cancelled')),
      );
      await started.future;
      await source.cancel();
      await source.startPreview();
      latePreview.complete(preview);
      await first;
      await source.capture();
      await source.cancel();
      expect(opens, 2);
    },
  );

  test(
    'an unresponsive native opening reports a timeout and releases ownership',
    () async {
      final opening = Completer<Map<String, int>>();
      var opens = 0;
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
        call,
      ) async {
        if (call.method == 'startPreview') {
          return ++opens == 1 ? opening.future : reply(call);
        }
        return null;
      });
      final source = MetaGlassesCaptureSource(
        temporaryDirectory: () async => root,
        startupTimeout: const Duration(milliseconds: 30),
      );
      await expectLater(
        source.startPreview(),
        throwsA(failure('camera_setup_timeout')),
      );
      await source.startPreview();
      opening.complete(preview);
      await source.cancel();
      expect(await root.list().toList(), isEmpty);
    },
  );

  test(
    'late native events are scoped and share one native event subscription',
    () async {
      const eventChannel = MethodChannel('jm_notes/glasses_capture/progress');
      var listens = 0;
      messenger.setMockMethodCallHandler(eventChannel, (call) async {
        if (call.method == 'listen') listens++;
        return null;
      });
      String? id;
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
        call,
      ) async {
        if (call.method == 'startPreview') {
          id = (call.arguments as Map)['session'] as String;
          return reply(call);
        }
        return null;
      });
      final a = MetaGlassesCaptureSource(temporaryDirectory: () async => root);
      final b = MetaGlassesCaptureSource(temporaryDirectory: () async => root);
      final aEvents = <String>[];
      final bEvents = <String>[];
      final subscriptionA = a.events.listen(
        (event) => aEvents.add(event.stage),
      );
      final subscriptionB = b.events.listen(
        (event) => bEvents.add(event.stage),
      );
      Future<void> send(String session, String stage) async {
        await messenger.handlePlatformMessage(
          'jm_notes/glasses_capture/progress',
          const StandardMethodCodec().encodeSuccessEnvelope({
            'session': session,
            'stage': stage,
          }),
          (_) {},
        );
        await Future<void>.delayed(Duration.zero);
      }

      try {
        await a.startPreview();
        final old = id!;
        await a.cancel();
        await b.startPreview();
        await send(old, 'stopped');
        await send(id!, 'live');
        expect(aEvents, isEmpty);
        expect(bEvents, ['live']);
        expect(listens, 1);
        await b.cancel();
      } finally {
        await subscriptionA.cancel();
        await subscriptionB.cancel();
        messenger.setMockMethodCallHandler(eventChannel, null);
      }
    },
  );
  test(
    'an outdated native bridge reports an update instead of losing capture events',
    () async {
      messenger.setMockMethodCallHandler(MetaGlassesCaptureSource.channel, (
        call,
      ) async {
        return call.method == 'startPreview' ? preview : null;
      });
      await expectLater(
        MetaGlassesCaptureSource(
          temporaryDirectory: () async => root,
        ).startPreview(),
        throwsA(failure('sdk_update_required')),
      );
      expect(await root.list().toList(), isEmpty);
    },
  );
}
