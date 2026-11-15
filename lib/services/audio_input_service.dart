import 'dart:async';
import 'package:flutter/services.dart';
import 'package:record/record.dart';
import 'audio_transcription_service.dart';

abstract interface class AudioInputService {
  Future<Stream<Uint8List>> start();
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> dispose();
}

class PhoneAudioService implements AudioInputService {
  PhoneAudioService({AudioRecorder? recorder, this.bluetoothDevice})
    : _recorder = recorder ?? AudioRecorder();
  final AudioRecorder _recorder;
  final InputDevice? bluetoothDevice;

  static Future<({bool connected, InputDevice? microphone})>
  bluetoothRoute() async {
    final data = await _routing.invokeMapMethod<String, dynamic>(
      'bluetoothMicrophone',
    );
    final id = data?['id'] as String?;
    return (
      connected: data?['connected'] == true,
      microphone:
          id == null
              ? null
              : InputDevice(
                id: id,
                label: data?['name'] as String? ?? 'Bluetooth microphone',
              ),
    );
  }

  static const _routing = MethodChannel('jm_notes/audio_route');
  bool _paused = false;
  bool _stopped = true;
  bool _disposed = false;

  @override
  Future<Stream<Uint8List>> start() async {
    if (!await _recorder.hasPermission()) {
      throw const AudioTranscriptionException(
        'Microphone permission denied. Allow it in Android settings.',
      );
    }
    if (_disposed) {
      throw const AudioTranscriptionException('Recording cancelled.');
    }
    final deviceId =
        bluetoothDevice?.id ??
        await _routing.invokeMethod<String>('builtInMicrophone');
    if (deviceId == null) {
      throw const AudioTranscriptionException(
        'The phone microphone is unavailable.',
      );
    }
    if (_disposed) {
      throw const AudioTranscriptionException('Recording cancelled.');
    }
    _paused = false;
    _stopped = false;
    final stream = await _recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        streamBufferSize: 3200,
        device:
            bluetoothDevice ??
            InputDevice(id: deviceId, label: 'Phone microphone'),
        androidConfig: AndroidRecordConfig(
          manageBluetooth: bluetoothDevice != null,
          audioSource: AndroidAudioSource.mic,
        ),
      ),
    );
    // Android's setPreferredDevice is only a request. Verify the actual route
    // before forwarding each chunk and reject silencing or an external input.
    return stream.asyncMap((bytes) async {
      if (_paused || _stopped) return Uint8List(0);
      final valid =
          bluetoothDevice == null
              ? await _routing.invokeMethod<bool>('verifyBuiltIn')
              : await _routing.invokeMethod<bool>('verifyBluetooth', {
                'id': deviceId,
              });
      if (valid != true) {
        throw const AudioTranscriptionException(
          'Android interrupted the selected microphone or changed its input. Stop and retry; no source was switched.',
        );
      }
      return _paused || _stopped ? Uint8List(0) : bytes;
    });
  }

  @override
  Future<void> pause() async {
    _paused = true;
    await _recorder.pause();
  }

  @override
  Future<void> resume() async {
    await _recorder.resume();
    _paused = false;
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    await _recorder.stop();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _recorder.dispose();
  }
}

typedef GlassesConnectionInfo =
    ({
      bool registered,
      bool connected,
      bool permitted,
      bool needsAndroidAccess,
    });

class GlassesAudioService implements AudioInputService {
  static const _methods = MethodChannel('jm_notes/glasses_audio');
  static const _audio = EventChannel('jm_notes/glasses_pcm');
  bool _paused = false;
  StreamController<Uint8List>? _controller;
  StreamSubscription<dynamic>? _subscription;

  static Future<String> status() async =>
      await _methods.invokeMethod<String>('status') ?? 'Glasses unavailable';
  static Future<GlassesConnectionInfo> connectionInfo() async {
    final result = await _methods.invokeMapMethod<String, dynamic>(
      'connectionInfo',
    );
    return (
      needsAndroidAccess: result?['needsAndroidAccess'] == true,
      registered: result?['registered'] == true,
      connected: result?['connected'] == true,
      permitted: result?['permitted'] == true,
    );
  }

  static Future<bool> isConnected() async =>
      await _methods.invokeMethod<bool>('isConnected') ?? false;

  static Future<bool> canListen() async =>
      await _methods.invokeMethod<bool>('canListen') ?? false;
  static Future<void> armButton() => _methods.invokeMethod<void>('armButton');
  static Future<void> waitForButton() =>
      _methods.invokeMethod<void>('waitForButton');
  static Future<void> waitForStopButton() =>
      _methods.invokeMethod<void>('waitForStopButton');
  static Future<void> cancelButton() => _methods.invokeMethod<void>('stop');

  static Future<void> register() => _methods.invokeMethod<void>('register');

  @override
  Future<Stream<Uint8List>> start() async {
    _paused = false;
    _controller = StreamController<Uint8List>();
    _subscription = _audio.receiveBroadcastStream().listen((dynamic event) {
      if (!_paused) _controller?.add(event as Uint8List);
    }, onError: (Object error) => _controller?.addError(error));
    try {
      await _methods.invokeMethod<void>('start');
    } catch (_) {
      await stop();
      rethrow;
    }
    return _controller!.stream;
  }

  // Pausing releases the experimental camera/audio session; resume starts a
  // fresh one because stopped DAT camera instances cannot be restarted.
  @override
  Future<void> pause() async {
    _paused = true;
    await _methods.invokeMethod<void>('stop');
  }

  @override
  Future<void> resume() async {
    await _methods.invokeMethod<void>('start');
    _paused = false;
  }

  @override
  Future<void> stop() async {
    if (_controller == null) return;
    _paused = true;
    try {
      await _methods.invokeMethod<void>('stop');
    } finally {
      await _subscription?.cancel();
      _subscription = null;
      unawaited(_controller?.close());
      _controller = null;
    }
  }

  @override
  Future<void> dispose() => stop();
}
