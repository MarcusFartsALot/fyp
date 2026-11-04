import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../config/transcription_config.dart';
import '../data/live_transcript.dart';
import 'audio_input_service.dart';
import 'audio_transcription_service.dart';
import 'transcription_websocket_service.dart';

enum LiveRecordingState {
  idle,
  connecting,
  recording,
  paused,
  stopping,
  completed,
  failed,
}

class LiveTranscriptionController extends ChangeNotifier {
  LiveTranscriptionController({
    required this.userId,
    required this.currentUserId,
    AudioInputService Function(AudioSourceType)? inputFactory,
    LiveTranscriptionConnection Function()? connectionFactory,
  }) : _inputFactory =
           inputFactory ??
           ((source) =>
               source == AudioSourceType.phone
                   ? PhoneAudioService()
                   : GlassesAudioService()),
       _connectionFactory =
           connectionFactory ?? TranscriptionWebSocketService.new;

  final String userId;
  final String? Function() currentUserId;
  final AudioInputService Function(AudioSourceType) _inputFactory;
  final LiveTranscriptionConnection Function() _connectionFactory;
  AudioInputService? _input;
  LiveTranscriptionConnection? _connection;
  StreamSubscription<dynamic>? _audioSubscription;
  StreamSubscription<TranscriptEvent>? _eventSubscription;
  Timer? _timer;
  Completer<void>? _audioDone;
  int _epoch = 0;
  bool _disposed = false;
  bool _action = false;
  int _cleaning = 0;
  DateTime _lastAudio = DateTime.now();
  int _bytes = 0;
  final Map<int, String> _segments = {};

  LiveRecordingState state = LiveRecordingState.idle;
  AudioSourceType source = AudioSourceType.phone;
  String language = 'auto';
  String partial = '';
  String finalText = '';
  String? error;
  double durationSeconds = 0;
  double? inferenceMs;
  DateTime? createdAt;
  bool get active => [
    LiveRecordingState.connecting,
    LiveRecordingState.recording,
    LiveRecordingState.paused,
    LiveRecordingState.stopping,
  ].contains(state);
  bool get busy =>
      _action ||
      _cleaning > 0 ||
      state == LiveRecordingState.connecting ||
      state == LiveRecordingState.stopping;
  String get text =>
      finalText.isNotEmpty
          ? finalText
          : '${_segments.values.join()}$partial'.trim();
  String get stableText => _segments.values.join().trim();

  bool _valid(int epoch) =>
      !_disposed && _epoch == epoch && currentUserId() == userId;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start(
    TranscriptionConfig config,
    AudioSourceType selected,
    String selectedLanguage,
  ) async {
    if (active || busy || _disposed) return;
    final epoch = ++_epoch;
    if (!_valid(epoch)) return;
    _action = true;
    state = LiveRecordingState.connecting;
    source = selected;
    language = selectedLanguage;
    error = null;
    partial = '';
    finalText = '';
    _segments.clear();
    _bytes = 0;
    durationSeconds = 0;
    inferenceMs = null;
    createdAt = DateTime.now().toUtc();
    _notify();
    try {
      final connection = _connectionFactory();
      _connection = connection;
      _eventSubscription = connection.events.listen(
        (event) {
          if (_valid(epoch)) _receive(event);
        },
        onError: (Object e) {
          if (_valid(epoch)) unawaited(interrupt(_message(e)));
        },
      );
      await connection.connect(config, selectedLanguage);
      if (!_valid(epoch)) return;
      final input = _inputFactory(selected);
      _input = input;
      final audio = await input.start();
      if (!_valid(epoch)) {
        await input.stop();
        await input.dispose();
        return;
      }
      _audioDone = Completer<void>();
      state = LiveRecordingState.recording;
      _lastAudio = DateTime.now();
      _audioSubscription = audio.listen(
        (bytes) {
          if (!_valid(epoch) ||
              state == LiveRecordingState.paused ||
              bytes.isEmpty) {
            return;
          }
          try {
            connection.addAudio(bytes);
            _bytes += bytes.length;
            durationSeconds = _bytes / 32000;
            _lastAudio = DateTime.now();
          } catch (e) {
            unawaited(interrupt(_message(e)));
          }
        },
        onError: (Object e) {
          if (_valid(epoch)) unawaited(interrupt(_message(e)));
        },
        onDone: () {
          if (!(_audioDone?.isCompleted ?? true)) _audioDone!.complete();
          if (_valid(epoch) && state == LiveRecordingState.recording) {
            unawaited(
              interrupt(
                'The microphone stopped unexpectedly. Save the visible text and retry.',
              ),
            );
          }
        },
      );
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (currentUserId() != userId) {
          unawaited(accountChanged());
          return;
        }
        if (state == LiveRecordingState.recording &&
            DateTime.now().difference(_lastAudio).inSeconds > 10) {
          unawaited(
            interrupt(
              'No microphone audio arrived. Check the selected device and retry.',
            ),
          );
        }
        _notify();
      });
    } catch (e) {
      if (_valid(epoch)) await interrupt(_message(e));
    } finally {
      _action = false;
      _notify();
    }
  }

  void _receive(TranscriptEvent event) {
    switch (event['type']) {
      case 'partial':
        partial = event['text'] as String;
      case 'segment_final':
        _segments.putIfAbsent(
          (event['segment_id'] as num).toInt(),
          () => event['text'] as String,
        );
        partial = '';
      case 'completed':
        finalText = event['transcript'] as String;
        durationSeconds = (event['duration'] as num).toDouble();
        partial = '';
      case 'metrics':
        inferenceMs = (event['inference_ms'] as num).toDouble();
    }
    if (event['language'] is String) language = event['language'] as String;
    _notify();
  }

  Future<void> pause() async {
    if (state != LiveRecordingState.recording || busy) return;
    _action = true;
    state = LiveRecordingState.paused;
    _notify();
    try {
      await _input!.pause();
    } catch (e) {
      await interrupt(_message(e));
    } finally {
      _action = false;
      _notify();
    }
  }

  Future<void> resume() async {
    if (state != LiveRecordingState.paused || busy) return;
    _action = true;
    final epoch = _epoch;
    _notify();
    try {
      await _input!.resume();
      if (_valid(epoch)) {
        _lastAudio = DateTime.now();
        state = LiveRecordingState.recording;
      }
    } catch (e) {
      if (_valid(epoch)) await interrupt(_message(e));
    } finally {
      _action = false;
      _notify();
    }
  }

  Future<void> stop() async {
    if (![
          LiveRecordingState.recording,
          LiveRecordingState.paused,
        ].contains(state) ||
        busy) {
      return;
    }
    final epoch = _epoch;
    _action = true;
    state = LiveRecordingState.stopping;
    _timer?.cancel();
    _notify();
    try {
      await _input!.stop();
      await _audioDone?.future.timeout(const Duration(seconds: 3));
      await _audioSubscription?.cancel();
      if (!_valid(epoch)) return;
      await _connection!.stop();
      if (_valid(epoch)) state = LiveRecordingState.completed;
    } catch (e) {
      if (_valid(epoch)) {
        error = _message(e);
        state = LiveRecordingState.failed;
      }
    } finally {
      await _cleanup();
      _action = false;
      _notify();
    }
  }

  Future<void> interrupt(String message) async {
    if (_disposed || state == LiveRecordingState.failed) return;
    ++_epoch;
    error = message;
    state = LiveRecordingState.failed;
    // Keep the best visible hypothesis, explicitly marked as interrupted.
    finalText = text;
    partial = '';
    _notify();
    await _cleanup();
  }

  Future<void> accountChanged() async {
    ++_epoch;
    _segments.clear();
    partial = '';
    finalText = '';
    state = LiveRecordingState.idle;
    error = null;
    await _cleanup();
    _notify();
  }

  Future<void> _cleanup() async {
    _cleaning++;
    _timer?.cancel();
    _timer = null;
    final input = _input;
    _input = null;
    final connection = _connection;
    _connection = null;
    final audio = _audioSubscription;
    _audioSubscription = null;
    final events = _eventSubscription;
    _eventSubscription = null;
    try {
      await input?.stop();
    } catch (_) {
      /* Continue releasing resources. */
    }
    try {
      await audio?.cancel();
    } catch (_) {
      /* A native stream may already have closed. */
    }
    try {
      await events?.cancel();
    } catch (_) {
      /* Continue closing the underlying transport. */
    }
    try {
      await connection?.close();
    } catch (_) {
      /* Socket already closed. */
    }
    try {
      await input?.dispose();
    } catch (_) {
      /* Best effort on interruption. */
    }
    _cleaning--;
    _notify();
  }

  void discard() {
    if (active || busy) return;
    _segments.clear();
    partial = '';
    finalText = '';
    error = null;
    durationSeconds = 0;
    state = LiveRecordingState.idle;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_epoch;
    unawaited(_cleanup());
    super.dispose();
  }

  static String _message(Object e) => switch (e) {
    AudioTranscriptionException() => e.message,
    PlatformException() => e.message ?? 'Audio input unavailable.',
    FormatException() => e.message,
    _ =>
      'Recording could not continue. Check the microphone and server, then retry.',
  };
}
