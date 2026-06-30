// lib/services/audio_recording_service.dart
// Uses record: ^6.2.1
// All sub-packages (record_windows, record_linux, record_platform_interface)
// are aligned at this version — no dependency_overrides needed.
// Requires minSdk = 26 for AudioEncoder.aacLc + noise suppression.
import 'dart:async';
import 'dart:io';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import '../config/app_config.dart';

class AudioRecordingService {
  static final AudioRecordingService _i = AudioRecordingService._();
  factory AudioRecordingService() => _i;
  AudioRecordingService._();

  final AudioRecorder _recorder = AudioRecorder();

  bool      _isRecording = false;
  String?   _currentPath;
  DateTime? _startTime;
  Timer?    _timer;
  StreamSubscription? _amplitudeSub;

  final _durationCtrl  = StreamController<Duration>.broadcast();
  final _amplitudeCtrl = StreamController<double>.broadcast();

  Stream<Duration> get durationStream  => _durationCtrl.stream;
  Stream<double>   get amplitudeStream => _amplitudeCtrl.stream;
  bool             get isRecording     => _isRecording;

  Future<bool> hasPermission() => _recorder.hasPermission();

  Future<void> startRecording() async {
    if (_isRecording) return;
    if (!await hasPermission()) {
      throw AudioRecordingException('Microphone permission denied.');
    }

    final dir    = await getTemporaryDirectory();
    final ts     = DateTime.now().millisecondsSinceEpoch;
    _currentPath = '${dir.path}/rec_$ts.m4a';

    await _recorder.start(
      RecordConfig(
        encoder:       AudioEncoder.aacLc,
        sampleRate:    AppConfig.audioSampleRate,
        bitRate:       AppConfig.audioBitRate,
        numChannels:   1,
        noiseSuppress: true,
        echoCancel:    true,
        autoGain:      true,
      ),
      path: _currentPath!,
    );

    _isRecording = true;
    _startTime   = DateTime.now();

    // Tick duration every second
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_startTime != null) {
        _durationCtrl.add(DateTime.now().difference(_startTime!));
      }
    });

    // Subscribe to amplitude for waveform visualisation
    // record 6.x: onAmplitudeChanged returns Stream<Amplitude>
    _amplitudeSub = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 100))
        .listen((a) => _amplitudeCtrl.add(a.current));
  }

  Future<RecordingResult?> stopRecording() async {
    if (!_isRecording) return null;

    _timer?.cancel();
    _timer = null;
    await _amplitudeSub?.cancel();
    _amplitudeSub = null;

    final path     = await _recorder.stop();
    final duration = _startTime != null
        ? DateTime.now().difference(_startTime!)
        : Duration.zero;

    _isRecording = false;
    _startTime   = null;

    if (path == null) return null;
    final file = File(path);
    if (!await file.exists()) return null;

    return RecordingResult(file: file, duration: duration, filePath: path);
  }

  Future<void> pauseRecording() async {
    if (_isRecording) {
      await _recorder.pause();
      _timer?.cancel();
    }
  }

  Future<void> resumeRecording() async {
    await _recorder.resume();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_startTime != null) {
        _durationCtrl.add(DateTime.now().difference(_startTime!));
      }
    });
  }

  Future<void> cancelRecording() async {
    _timer?.cancel();
    _timer = null;
    await _amplitudeSub?.cancel();
    _amplitudeSub = null;
    await _recorder.cancel();
    _isRecording = false;
    _startTime   = null;
    if (_currentPath != null) {
      final f = File(_currentPath!);
      if (await f.exists()) await f.delete();
    }
    _currentPath = null;
  }

  void dispose() {
    _durationCtrl.close();
    _amplitudeCtrl.close();
    _timer?.cancel();
    _amplitudeSub?.cancel();
    _recorder.dispose();
  }
}

class RecordingResult {
  final File     file;
  final Duration duration;
  final String   filePath;

  const RecordingResult({
    required this.file,
    required this.duration,
    required this.filePath,
  });

  int get durationSeconds => duration.inSeconds;
}

class AudioRecordingException implements Exception {
  final String message;
  const AudioRecordingException(this.message);
  @override String toString() => message;
}