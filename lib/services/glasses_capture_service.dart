import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class GlassesCapture {
  GlassesCapture(this.directory, this.path);
  final Directory directory;
  final String path;
  Future<void>? _cleanup;

  /// Ownership may cross a closing route; repeated cleanup shares one operation.
  Future<void> dispose() => _cleanup ??= _delete();

  Future<void> _delete() async {
    try {
      await directory.delete(recursive: true);
    } on PathNotFoundException {
      // Already removed by the platform or another owner finishing teardown.
    }
  }
}

/// Returns an owned image file; crop, OCR and review stay independent of hardware.
abstract interface class GlassesCaptureSource {
  Future<GlassesCapture> capture();
  Future<void> cancel();
}

/// Sample-only adapter using Meta MockDeviceKit, without physical glasses.
class MockGlassesCaptureSource implements GlassesCaptureSource {
  MockGlassesCaptureSource({Future<Directory> Function()? temporaryDirectory})
    : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;
  final Future<Directory> Function() _temporaryDirectory;
  int _cancellation = 0;
  static const channel = MethodChannel('jm_notes/glasses_capture');
  @override
  Future<void> cancel() async {
    _cancellation++;
    try {
      await channel.invokeMethod<void>('cancel');
    } on MissingPluginException {
      // There is no native session to cancel on unsupported platforms.
    }
  }

  @override
  Future<GlassesCapture> capture() async {
    final cancellation = _cancellation;
    final directory = await (await _temporaryDirectory()).createTemp(
      'jm_glasses_capture_',
    );
    try {
      final source = File('${directory.path}/sample.png');
      final bytes = await rootBundle.load('assets/samples/glasses_note.png');
      await source.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      // Back can be pressed while the sample is still being copied, before
      // there is a native session for cancel() to stop.
      if (cancellation != _cancellation) {
        throw PlatformException(code: 'capture_cancelled');
      }
      final output = '${directory.path}/capture.png';
      final path = await channel.invokeMethod<String>('capture', {
        'input': source.path,
        'output': output,
      });
      // Android may return /data/user/0 while path_provider uses /data/data.
      // Compare actual files rather than rejecting equivalent path aliases.
      if (path == null ||
          !await File(output).exists() ||
          await File(path).resolveSymbolicLinks() !=
              await File(output).resolveSymbolicLinks()) {
        throw StateError('No mock image was received');
      }
      return GlassesCapture(directory, output);
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
  }
}
