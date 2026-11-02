import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/glasses_capture_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('jm_mock_test_');
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MockGlassesCaptureSource.channel, null);
    await root.delete(recursive: true);
  });

  test(
    'capture accepts equivalent paths and deletes only its owned directory',
    () async {
      final original = File('${root.path}/keep.txt');
      await original.writeAsString('keep');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MockGlassesCaptureSource.channel, (
            call,
          ) async {
            final args = Map<String, dynamic>.from(call.arguments as Map);
            await File(args['input'] as String).copy(args['output'] as String);
            final output = File(args['output'] as String);
            return '${output.parent.path}/./capture.png';
          });
      final capture =
          await MockGlassesCaptureSource(
            temporaryDirectory: () async => root,
          ).capture();
      expect(await File(capture.path).length(), greaterThan(0));
      await Future.wait([capture.dispose(), capture.dispose()]);
      await capture.dispose();
      expect(await capture.directory.exists(), false);
      expect(await original.readAsString(), 'keep');
    },
  );

  test('cleanup tolerates an already missing capture directory', () async {
    final capture = GlassesCapture(
      Directory('${root.path}/already-removed'),
      '${root.path}/already-removed/capture.png',
    );
    await capture.dispose();
  });

  test(
    'unexpected native output is rejected without deleting that file',
    () async {
      final outside = File('${root.path}/keep.txt');
      await outside.writeAsString('keep');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MockGlassesCaptureSource.channel, (
            call,
          ) async {
            final args = Map<String, dynamic>.from(call.arguments as Map);
            await File(args['input'] as String).copy(args['output'] as String);
            return outside.path;
          });
      await expectLater(
        MockGlassesCaptureSource(
          temporaryDirectory: () async => root,
        ).capture(),
        throwsA(isA<StateError>()),
      );
      expect(await outside.readAsString(), 'keep');
      expect(await root.list().length, 1);
    },
  );

  test('failed native capture removes the temporary input', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          MockGlassesCaptureSource.channel,
          (_) async => throw PlatformException(code: 'mock_capture'),
        );
    await expectLater(
      MockGlassesCaptureSource(temporaryDirectory: () async => root).capture(),
      throwsA(isA<PlatformException>()),
    );
    expect(await root.list().toList(), isEmpty);
  });

  test(
    'back during sample preparation never starts a native capture',
    () async {
      final directory = Completer<Directory>();
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MockGlassesCaptureSource.channel, (
            call,
          ) async {
            calls.add(call.method);
            return null;
          });
      final source = MockGlassesCaptureSource(
        temporaryDirectory: () => directory.future,
      );
      final pending = source.capture();
      final check = expectLater(
        pending,
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'capture_cancelled',
          ),
        ),
      );
      await source.cancel();
      directory.complete(root);
      await check;
      expect(calls, ['cancel']);
      expect(await root.list().toList(), isEmpty);
    },
  );
}
