import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:record/record.dart';

import '../config/app_config.dart';
import '../data/notebook_audio_recording.dart';
import 'audio_transcription_service.dart';
import 'notebook_audio_storage.dart';

class NotebookAudioRepository {
  NotebookAudioRepository({
    required NotebookAudioStore store,
    required JMAudioTranscriptionService transcriptionService,
    NotebookAudioClock? clock,
  }) : _store = store,
       _transcriptionService = transcriptionService,
       _clock = clock ?? DateTime.now;

  final NotebookAudioStore _store;
  final JMAudioTranscriptionService _transcriptionService;
  final NotebookAudioClock _clock;

  Future<List<NotebookAudioRecording>> list(String notebookId) =>
      _store.load(notebookId);

  Future<NotebookAudioRecording?> find({
    required String notebookId,
    required String recordingId,
  }) async {
    final recordings = await list(notebookId);
    for (final recording in recordings) {
      if (recording.id == recordingId) return recording;
    }
    return null;
  }

  Future<NotebookAudioRecording> registerRecording({
    required String notebookId,
    required String localPath,
    required Duration duration,
    String? title,
  }) => _store.registerRecording(
    notebookId: notebookId,
    localPath: localPath,
    duration: duration,
    title: title,
  );

  Future<NotebookAudioRecording> transcribe(
    NotebookAudioRecording recording, {
    String? language,
  }) async {
    final transcribing = recording.copyWith(
      updatedAt: _clock().toUtc(),
      transcriptionStatus: NotebookAudioTranscriptionStatus.transcribing,
      clearTranscriptionError: true,
    );
    await _store.upsert(transcribing);

    try {
      final transcript = await _transcriptionService.transcribe(
        audioPath: recording.localPath,
        language: language,
      );
      return await saveTranscript(transcribing, transcript);
    } catch (error) {
      final failed = transcribing.copyWith(
        updatedAt: _clock().toUtc(),
        transcriptionStatus: NotebookAudioTranscriptionStatus.failed,
        transcriptionError: _safeTranscriptionError(error),
      );
      await _store.upsert(failed);
      throw NotebookAudioTranscriptionFailure(recording: failed, cause: error);
    }
  }

  /// Persists the final text produced by a live transcription session.
  Future<NotebookAudioRecording> saveTranscript(
    NotebookAudioRecording recording,
    String transcript,
  ) async {
    final normalizedTranscript = transcript.trim();
    if (normalizedTranscript.isEmpty) {
      throw const AudioTranscriptionException(
        'No speech was detected in this recording.',
      );
    }
    final now = _clock().toUtc();
    final completed = recording.copyWith(
      transcript: normalizedTranscript,
      transcribedAt: now,
      updatedAt: now,
      transcriptionStatus: NotebookAudioTranscriptionStatus.completed,
      clearTranscriptionError: true,
    );
    await _store.upsert(completed);
    return completed;
  }

  Future<NotebookAudioRecording> rename(
    NotebookAudioRecording recording,
    String title,
  ) async {
    final normalized = title.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Title cannot be empty.');
    }
    final updated = recording.copyWith(
      title: normalized,
      updatedAt: _clock().toUtc(),
    );
    await _store.upsert(updated);
    return updated;
  }

  Future<void> delete(NotebookAudioRecording recording) => _store.remove(
    notebookId: recording.notebookId,
    recordingId: recording.id,
  );
}

String _safeTranscriptionError(Object error) {
  if (error is AudioTranscriptionException) {
    return error.toString();
  }
  return 'Could not transcribe this recording. Please try again.';
}

class NotebookAudioTranscriptionFailure implements Exception {
  const NotebookAudioTranscriptionFailure({
    required this.recording,
    required this.cause,
  });

  final NotebookAudioRecording recording;
  final Object cause;

  @override
  String toString() =>
      recording.transcriptionError ??
      'Could not transcribe this recording. Please try again.';
}

abstract interface class NotebookAudioRecorderDriver {
  Future<bool> hasPermission();

  Future<void> start({required String path});

  Future<String?> stop();

  Future<void> cancel();

  Future<void> dispose();
}

/// Optional recorder capability used for simultaneous live transcription and
/// durable WAV persistence. The returned stream is 16 kHz mono PCM16.
abstract interface class NotebookAudioStreamingRecorderDriver {
  Future<Stream<Uint8List>> startPcm16Stream({required String path});
}

class RecordNotebookAudioRecorder
    implements
        NotebookAudioRecorderDriver,
        NotebookAudioStreamingRecorderDriver {
  RecordNotebookAudioRecorder({AudioRecorder? recorder})
    : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;
  Pcm16WavCapture? _streamCapture;

  @override
  Future<bool> hasPermission() => _recorder.hasPermission();

  @override
  Future<void> start({required String path}) {
    if (_streamCapture != null) {
      throw StateError('An audio stream is already being recorded.');
    }
    return _recorder.start(
      const RecordConfig(
        // Whisper consumes 16 kHz mono PCM. Recording it directly avoids an
        // FFmpeg AAC-to-WAV conversion before every new transcription.
        encoder: AudioEncoder.wav,
        sampleRate: AppConfig.audioSampleRate,
        numChannels: 1,
      ),
      path: path,
    );
  }

  @override
  Future<Stream<Uint8List>> startPcm16Stream({required String path}) async {
    if (_streamCapture != null) {
      throw StateError('An audio stream is already being recorded.');
    }

    final capture = await Pcm16WavCapture.create(path);
    _streamCapture = capture;
    try {
      final source = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: AppConfig.audioSampleRate,
          numChannels: 1,
        ),
      );
      capture.bind(source);
      return capture.stream;
    } catch (_) {
      await capture.abort(deleteFile: true);
      _streamCapture = null;
      rethrow;
    }
  }

  @override
  Future<String?> stop() async {
    final capture = _streamCapture;
    if (capture == null) return _recorder.stop();

    try {
      await _recorder.stop();
      await capture.completed.timeout(
        const Duration(seconds: 5),
        onTimeout: capture.forceFinish,
      );
      return capture.path;
    } catch (_) {
      await capture.abort(deleteFile: false);
      rethrow;
    } finally {
      _streamCapture = null;
    }
  }

  @override
  Future<void> cancel() async {
    final capture = _streamCapture;
    if (capture == null) return _recorder.cancel();

    try {
      await _recorder.cancel();
    } finally {
      await capture.abort(deleteFile: true);
      _streamCapture = null;
    }
  }

  @override
  Future<void> dispose() async {
    if (_streamCapture != null) await cancel();
    await _recorder.dispose();
  }
}

/// Tees microphone PCM into Whisper and a standard playable WAV file.
class Pcm16WavCapture {
  Pcm16WavCapture._({required this.path, required RandomAccessFile file})
    : _file = file;

  static const int _headerLength = 44;

  final String path;
  final RandomAccessFile _file;
  final StreamController<Uint8List> _output = StreamController<Uint8List>();
  final Completer<void> _completed = Completer<void>();
  StreamSubscription<Uint8List>? _sourceSubscription;
  Future<void> _pendingWrites = Future<void>.value();
  Future<void>? _finishFuture;
  Object? _writeError;
  StackTrace? _writeStackTrace;
  int _dataLength = 0;
  bool _finishing = false;

  static Future<Pcm16WavCapture> create(String path) async {
    final file = File(path);
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }
    final output = await file.open(mode: FileMode.write);
    await output.writeFrom(_pcm16WavHeader(dataLength: 0));
    return Pcm16WavCapture._(path: file.path, file: output);
  }

  Stream<Uint8List> get stream => _output.stream;

  Future<void> get completed => _completed.future;

  void bind(Stream<Uint8List> source) {
    if (_sourceSubscription != null) {
      throw StateError('The PCM capture source is already connected.');
    }
    _sourceSubscription = source.listen(
      (chunk) {
        if (_finishing || chunk.isEmpty) return;
        // The recorder may reuse a native buffer. Keep one stable copy for
        // both the asynchronous file sink and Whisper worker isolate.
        final stableChunk = Uint8List.fromList(chunk);
        _dataLength += stableChunk.length;
        _pendingWrites = _pendingWrites
            .then((_) async {
              await _file.writeFrom(stableChunk);
            })
            .catchError((Object error, StackTrace stackTrace) {
              _writeError ??= error;
              _writeStackTrace ??= stackTrace;
            });
        if (!_output.isClosed) _output.add(stableChunk);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!_output.isClosed) _output.addError(error, stackTrace);
        unawaited(forceFinish());
      },
      onDone: () => unawaited(_finish()),
      cancelOnError: true,
    );
  }

  Future<void> forceFinish() async {
    await _sourceSubscription?.cancel();
    await _finish();
  }

  Future<void> abort({required bool deleteFile}) async {
    try {
      await forceFinish();
    } on Object {
      // Preserve the original recorder error while still cleaning up below.
    }
    if (deleteFile) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _finish() => _finishFuture ??= _finalizeFile();

  Future<void> _finalizeFile() async {
    _finishing = true;
    try {
      await _pendingWrites;
      final writeError = _writeError;
      if (writeError != null) {
        Error.throwWithStackTrace(
          writeError,
          _writeStackTrace ?? StackTrace.current,
        );
      }
      await _file.setPosition(0);
      await _file.writeFrom(_pcm16WavHeader(dataLength: _dataLength));
      await _file.flush();
      await _file.close();
      if (!_output.isClosed) await _output.close();
      if (!_completed.isCompleted) _completed.complete();
    } catch (error, stackTrace) {
      try {
        await _file.close();
      } on Object {
        // Preserve the first file error.
      }
      if (!_output.isClosed) {
        _output.addError(error, stackTrace);
        await _output.close();
      }
      if (!_completed.isCompleted) {
        _completed.completeError(error, stackTrace);
      }
      rethrow;
    }
  }
}

Uint8List _pcm16WavHeader({required int dataLength}) {
  final safeDataLength = dataLength.clamp(0, 0xffffffff - 36).toInt();
  final header = ByteData(Pcm16WavCapture._headerLength);
  header
    ..setUint32(0, 0x52494646, Endian.big) // RIFF
    ..setUint32(4, 36 + safeDataLength, Endian.little)
    ..setUint32(8, 0x57415645, Endian.big) // WAVE
    ..setUint32(12, 0x666d7420, Endian.big) // fmt[space]
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little) // PCM
    ..setUint16(22, 1, Endian.little) // mono
    ..setUint32(24, AppConfig.audioSampleRate, Endian.little)
    ..setUint32(28, AppConfig.audioSampleRate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(36, 0x64617461, Endian.big) // data
    ..setUint32(40, safeDataLength, Endian.little);
  return header.buffer.asUint8List();
}

/// Owns the microphone lifecycle and turns a completed capture into durable
/// Notebook audio metadata.
class NotebookAudioCaptureService {
  NotebookAudioCaptureService({
    required NotebookAudioStore store,
    required NotebookAudioRecorderDriver recorder,
    NotebookAudioClock? clock,
  }) : _store = store,
       _recorder = recorder,
       _clock = clock ?? DateTime.now;

  final NotebookAudioStore _store;
  final NotebookAudioRecorderDriver _recorder;
  final NotebookAudioClock _clock;

  String? _activeNotebookId;
  String? _activePath;
  DateTime? _startedAt;

  bool get isRecording => _activeNotebookId != null;

  bool get supportsLiveStreaming =>
      _recorder is NotebookAudioStreamingRecorderDriver;

  Future<String> start(String notebookId) async {
    if (isRecording) {
      throw StateError('An audio recording is already in progress.');
    }
    if (!await _recorder.hasPermission()) {
      throw const NotebookAudioPermissionException();
    }

    final path = await _store.createRecordingPath(notebookId);
    _activeNotebookId = notebookId;
    _activePath = path;
    _startedAt = _clock().toUtc();
    try {
      await _recorder.start(path: path);
      return path;
    } catch (_) {
      final partial = File(path);
      if (await partial.exists()) await partial.delete();
      _clearActiveCapture();
      rethrow;
    }
  }

  Future<Stream<Uint8List>> startLive(String notebookId) async {
    final streamingRecorder =
        _recorder is NotebookAudioStreamingRecorderDriver
            ? _recorder as NotebookAudioStreamingRecorderDriver
            : null;
    if (streamingRecorder == null) {
      throw UnsupportedError('This recorder does not support PCM streaming.');
    }
    if (isRecording) {
      throw StateError('An audio recording is already in progress.');
    }
    if (!await _recorder.hasPermission()) {
      throw const NotebookAudioPermissionException();
    }

    final path = await _store.createRecordingPath(notebookId);
    _activeNotebookId = notebookId;
    _activePath = path;
    _startedAt = _clock().toUtc();
    try {
      return await streamingRecorder.startPcm16Stream(path: path);
    } catch (_) {
      final partial = File(path);
      if (await partial.exists()) await partial.delete();
      _clearActiveCapture();
      rethrow;
    }
  }

  Future<NotebookAudioRecording> stop({String? title}) async {
    final notebookId = _activeNotebookId;
    final expectedPath = _activePath;
    final startedAt = _startedAt;
    if (notebookId == null || expectedPath == null || startedAt == null) {
      throw StateError('No audio recording is in progress.');
    }

    try {
      final actualPath = await _recorder.stop() ?? expectedPath;
      final duration = _clock().toUtc().difference(startedAt);
      return await _store.registerRecording(
        notebookId: notebookId,
        localPath: actualPath,
        duration: duration.isNegative ? Duration.zero : duration,
        title: title,
      );
    } catch (_) {
      final partial = File(expectedPath);
      if (await partial.exists()) await partial.delete();
      rethrow;
    } finally {
      _clearActiveCapture();
    }
  }

  Future<void> cancel() async {
    final path = _activePath;
    if (!isRecording) return;
    try {
      await _recorder.cancel();
    } finally {
      _clearActiveCapture();
      if (path != null) {
        final partial = File(path);
        if (await partial.exists()) await partial.delete();
      }
    }
  }

  Future<void> dispose() async {
    if (isRecording) await cancel();
    await _recorder.dispose();
  }

  void _clearActiveCapture() {
    _activeNotebookId = null;
    _activePath = null;
    _startedAt = null;
  }
}

class NotebookAudioPermissionException implements Exception {
  const NotebookAudioPermissionException();

  @override
  String toString() => 'Microphone permission is required to record audio.';
}
