import 'dart:typed_data';
import 'package:record/record.dart' show InputDevice;
import '../data/audio_source.dart';
import 'audio_input_service.dart';
import 'audio_transcription_service.dart';
import 'notebook_audio_service.dart';

/// Keeps document WAV storage while sharing the verified phone/DAT inputs.
class SourceNotebookAudioRecorder
    implements
        NotebookAudioRecorderDriver,
        NotebookAudioStreamingRecorderDriver,
        NotebookAudioPausableRecorderDriver {
  AudioSourceType source = AudioSourceType.phone;
  InputDevice? bluetoothDevice;
  AudioInputService? _input;
  Pcm16WavCapture? _capture;
  @override
  Future<bool> hasPermission() async => true; // Input requests its own permissions.
  @override
  Future<void> start({required String path}) async {
    final stream = await startPcm16Stream(path: path);
    stream.listen((_) {}, onError: (Object _) {});
  }

  @override
  Future<Stream<Uint8List>> startPcm16Stream({required String path}) async {
    final input = switch (source) {
      AudioSourceType.phone => PhoneAudioService(),
      AudioSourceType.glasses => GlassesAudioService(),
      AudioSourceType.bluetooth => PhoneAudioService(
        bluetoothDevice:
            bluetoothDevice ??
            (throw StateError('Bluetooth microphone disconnected')),
      ),
    };
    _input = input;
    try {
      final capture = await Pcm16WavCapture.create(path);
      _capture = capture;
      capture.bind(await input.start());
      return capture.stream;
    } catch (_) {
      await cancel();
      rethrow;
    }
  }

  @override
  Future<void> pause() async {
    await _input?.pause();
  }

  @override
  Future<void> resume() async {
    await _input?.resume();
  }

  @override
  Future<String?> stop() async {
    final capture = _capture;
    if (capture == null) return null;
    try {
      await _input?.stop();
      await capture.completed.timeout(
        const Duration(seconds: 5),
        onTimeout: capture.forceFinish,
      );
      if (!capture.hasAudio) {
        await capture.abort(deleteFile: true);
        throw const AudioTranscriptionException(
          'The microphone sent no audio. Please reconnect it and try again.',
        );
      }
      return capture.path;
    } finally {
      await _input?.dispose();
      _input = null;
      _capture = null;
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await _input?.stop();
    } finally {
      await _capture?.abort(deleteFile: true);
      await _input?.dispose();
      _input = null;
      _capture = null;
    }
  }

  @override
  Future<void> dispose() => cancel();
}
