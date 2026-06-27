// lib/services/audio_recording_service.dart
// Audio recording service using the `record` package.
// Requires minSdk 26 (Android 8.0) for AudioRecord improvements.

import 'dart:async';
import 'dart:io';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import '../config/app_config.dart';

class AudioRecordingService {
  static final AudioRecordingService _instance =
  AudioRecordingService._internal();
  factory AudioRecordingService() => _instance;
  AudioRecordingService._internal();

  final AudioRecorder _recorder = AudioRecorder();

  bool _isRecording = false;
  String? _currentFilePath;
  DateTime? _recordingStartTime;
  Timer? _durationTimer;

  final StreamController<Duration> _durationController =
  StreamController<Duration>.broadcast();
  final StreamController<double> _amplitudeController =
  StreamController<double>.broadcast();

  Stream<Duration> get durationStream => _durationController.stream;
  Stream<double> get amplitudeStream => _amplitudeController.stream;
  bool get isRecording => _isRecording;

  Future<bool> hasPermission() async {
    return _recorder.hasPermission();
  }

  Future<void> startRecording() async {
    if (_isRecording) return;

    final hasPerms = await hasPermission();
    if (!hasPerms) {
      throw AudioRecordingException('Microphone permission denied.');
    }

    final dir = await getTemporaryDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    _currentFilePath = '${dir.path}/recording_$timestamp.m4a';

    await _recorder.start(
      RecordConfig(
        encoder: AudioEncoder.aacLc,
        sampleRate: AppConfig.audioSampleRate,
        bitRate: AppConfig.audioBitRate,
        numChannels: 1,
        noiseSuppress: true,
        echoCancel: true,
        autoGain: true,
      ),
      path: _currentFilePath!,
    );

    _isRecording = true;
    _recordingStartTime = DateTime.now();

    // Update duration every second
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_recordingStartTime != null) {
        final elapsed = DateTime.now().difference(_recordingStartTime!);
        _durationController.add(elapsed);
      }
    });

    // Amplitude monitoring for waveform visualization
    _recorder.onAmplitudeChanged(const Duration(milliseconds: 100)).listen(
          (amp) => _amplitudeController.add(amp.current),
    );
  }

  /// Stops recording and returns the recorded file.
  Future<RecordingResult?> stopRecording() async {
    if (!_isRecording) return null;

    _durationTimer?.cancel();
    _durationTimer = null;

    final path = await _recorder.stop();
    _isRecording = false;

    final duration = _recordingStartTime != null
        ? DateTime.now().difference(_recordingStartTime!)
        : Duration.zero;
    _recordingStartTime = null;

    if (path == null) return null;

    final file = File(path);
    if (!await file.exists()) return null;

    return RecordingResult(
      file: file,
      duration: duration,
      filePath: path,
    );
  }

  Future<void> pauseRecording() async {
    if (_isRecording) {
      await _recorder.pause();
      _durationTimer?.cancel();
    }
  }

  Future<void> resumeRecording() async {
    await _recorder.resume();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_recordingStartTime != null) {
        final elapsed = DateTime.now().difference(_recordingStartTime!);
        _durationController.add(elapsed);
      }
    });
  }

  Future<void> cancelRecording() async {
    _durationTimer?.cancel();
    _durationTimer = null;
    await _recorder.cancel();
    _isRecording = false;
    _recordingStartTime = null;

    // Clean up temp file
    if (_currentFilePath != null) {
      final file = File(_currentFilePath!);
      if (await file.exists()) {
        await file.delete();
      }
    }
    _currentFilePath = null;
  }

  void dispose() {
    _durationController.close();
    _amplitudeController.close();
    _durationTimer?.cancel();
    _recorder.dispose();
  }
}

class RecordingResult {
  final File file;
  final Duration duration;
  final String filePath;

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

  @override
  String toString() => message;
}