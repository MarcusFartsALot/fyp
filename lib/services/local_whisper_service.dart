import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:whisper_ggml/whisper_ggml.dart';

import 'audio_transcription_service.dart';

/// Testable boundary around the native whisper.cpp runtime.
abstract interface class LocalWhisperEngine {
  Future<bool> isModelReady();

  Future<void> downloadModel();

  Future<String?> transcribe({
    required String audioPath,
    required String language,
  });

  Future<void> dispose();
}

/// Optional capability implemented by engines that support incremental PCM
/// input. Keeping this separate preserves simple file-only fakes and adapters.
abstract interface class LocalWhisperLiveEngine {
  Future<JMLiveAudioTranscriptionSession> startLive({required String language});
}

/// Native Android implementation backed by whisper.cpp.
///
/// The multilingual tiny model is downloaded once to app-private storage and
/// verified against the hash published by whisper.cpp. It is the practical
/// mobile default: substantially less disk, RAM, and inference work than Base
/// while supporting the app's English, Malay, and Chinese transcription modes.
/// No API key, account, or paid transcription endpoint is used.
class WhisperGgmlEngine implements LocalWhisperEngine, LocalWhisperLiveEngine {
  WhisperGgmlEngine({WhisperController? controller})
    : _controller = controller ?? WhisperController();

  static const WhisperModel model = WhisperModel.tiny;
  static const String modelName = 'Whisper Tiny';
  static const String approximateDownloadSize = '75 MB';
  static const String _expectedSha1 =
      'bd577a113a864445d4c299885e0cb97d4ba92b5f';

  final WhisperController _controller;

  Future<String> _modelPath() => _controller.getPath(model);

  File _verificationMarker(String modelPath) =>
      File('$modelPath.$_expectedSha1.verified');

  @override
  Future<bool> isModelReady() async {
    final modelPath = await _modelPath();
    final modelFile = File(modelPath);
    if (!await modelFile.exists() || await modelFile.length() == 0) {
      return false;
    }

    final marker = _verificationMarker(modelPath);
    if (await marker.exists()) return true;

    if (!await _matchesPublishedHash(modelFile)) {
      await modelFile.delete();
      return false;
    }
    await marker.writeAsString(_expectedSha1, flush: true);
    return true;
  }

  @override
  Future<void> downloadModel() async {
    final modelPath = await _modelPath();
    final modelFile = File(modelPath);
    await modelFile.parent.create(recursive: true);
    final partialFile = File('$modelPath.download');
    if (await partialFile.exists()) await partialFile.delete();

    final client =
        HttpClient()..connectionTimeout = const Duration(seconds: 30);
    try {
      final request = await client.getUrl(model.modelUri);
      request.followRedirects = true;
      request.maxRedirects = 8;
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Model download returned HTTP ${response.statusCode}.',
          uri: model.modelUri,
        );
      }

      final sink = partialFile.openWrite();
      try {
        await response.pipe(sink);
      } on Object {
        await sink.close();
        rethrow;
      }

      if (!await _matchesPublishedHash(partialFile)) {
        throw const FormatException(
          'The downloaded Whisper model did not pass verification.',
        );
      }

      if (await modelFile.exists()) await modelFile.delete();
      await partialFile.rename(modelPath);
      await _verificationMarker(
        modelPath,
      ).writeAsString(_expectedSha1, flush: true);
    } finally {
      client.close(force: true);
      if (await partialFile.exists()) await partialFile.delete();
    }
  }

  Future<bool> _matchesPublishedHash(File file) async {
    final digest = await sha1.bind(file.openRead()).first;
    return digest.toString() == _expectedSha1;
  }

  @override
  Future<String?> transcribe({
    required String audioPath,
    required String language,
  }) async {
    final modelPath = await _modelPath();
    final convertedAudio = File('$audioPath.wav');
    try {
      final response = await const Whisper(model: model).transcribe(
        transcribeRequest: TranscribeRequest(
          audio: audioPath,
          language: language,
          threads: 4,
          isNoTimestamps: true,
          // Loading model weights can dominate short recordings. Keep Tiny
          // resident while this Notebook audio panel is open, then release it
          // in dispose(). Decoder state is reset by whisper_ggml per request.
          keepModelLoaded: true,
        ),
        modelPath: modelPath,
      );
      return response.text;
    } finally {
      // whisper_ggml converts compressed recordings beside the source file.
      // The WAV is only an inference intermediate and must not accumulate in
      // the user's Notebook storage.
      if (await convertedAudio.exists()) await convertedAudio.delete();
    }
  }

  @override
  Future<JMLiveAudioTranscriptionSession> startLive({
    required String language,
  }) async {
    final session = await startWhisperLiveSession(
      modelPath: await _modelPath(),
      lang: language,
      threads: 4,
      keepModelLoaded: true,
    );
    return _WhisperGgmlLiveSession(session);
  }

  @override
  Future<void> dispose() async {
    await _controller.releaseModel();
  }
}

class _WhisperGgmlLiveSession implements JMLiveAudioTranscriptionSession {
  _WhisperGgmlLiveSession(this._session);

  final WhisperLiveSession _session;
  Future<String>? _stopFuture;
  bool _stopping = false;

  @override
  Stream<String> get partials => _session.partials;

  @override
  void addAudio(Uint8List pcm16Bytes) {
    if (_stopping || pcm16Bytes.isEmpty) return;
    _session.feed(pcm16Bytes);
  }

  @override
  Future<String> stop() => _stopFuture ??= _finish();

  Future<String> _finish() async {
    _stopping = true;
    return (await _session.stop()).trim();
  }
}

/// Free local transcription for Notebook audio.
class LocalWhisperTranscriptionService
    implements
        JMAudioTranscriptionService,
        JMLiveAudioTranscriptionService,
        JMDisposableAudioTranscriptionService {
  LocalWhisperTranscriptionService({LocalWhisperEngine? engine})
    : _engine = engine ?? WhisperGgmlEngine();

  static const Set<String> supportedLanguageCodes = <String>{'en', 'ms', 'zh'};

  static const Set<String> supportedExtensions = <String>{
    '.aac',
    '.flac',
    '.m4a',
    '.mp3',
    '.mp4',
    '.mpeg',
    '.mpga',
    '.ogg',
    '.wav',
    '.webm',
  };

  final LocalWhisperEngine _engine;
  bool _isBusy = false;
  bool _disposed = false;
  _ManagedLiveTranscriptionSession? _activeLiveSession;

  @override
  Future<String> transcribe({
    required String audioPath,
    String? language,
  }) async {
    _ensureAvailable();

    final file = File(audioPath);
    if (!await file.exists()) {
      throw AudioTranscriptionFileException('Audio file not found: $audioPath');
    }
    if (await file.length() == 0) {
      throw const AudioTranscriptionFileException(
        'The audio recording is empty.',
      );
    }
    final extension = p.extension(audioPath).toLowerCase();
    if (!supportedExtensions.contains(extension)) {
      throw AudioTranscriptionFileException(
        'Unsupported audio format "$extension".',
      );
    }

    final normalizedLanguage = _normalizeLanguage(language);

    _isBusy = true;
    try {
      await _ensureModelReady();

      final transcript = await _engine.transcribe(
        audioPath: file.path,
        language: normalizedLanguage,
      );
      final normalizedTranscript = transcript?.trim() ?? '';
      if (normalizedTranscript.isEmpty) {
        throw const AudioTranscriptionException(
          'No speech was detected in this recording.',
        );
      }
      return normalizedTranscript;
    } on AudioTranscriptionException {
      rethrow;
    } on Object {
      throw const AudioTranscriptionException(
        'Could not transcribe this recording on this device. Please try again.',
      );
    } finally {
      _isBusy = false;
    }
  }

  @override
  Future<void> prepareLiveTranscription() async {
    _ensureAvailable();
    _isBusy = true;
    try {
      await _ensureModelReady();
    } finally {
      _isBusy = false;
    }
  }

  @override
  Future<JMLiveAudioTranscriptionSession> startLiveTranscription({
    String? language,
  }) async {
    _ensureAvailable();
    final liveEngine =
        _engine is LocalWhisperLiveEngine
            ? _engine as LocalWhisperLiveEngine
            : null;
    if (liveEngine == null) {
      throw const AudioTranscriptionException(
        'Live transcription is not supported on this device.',
      );
    }

    final normalizedLanguage = _normalizeLanguage(language);
    _isBusy = true;
    try {
      await _ensureModelReady();
      final engineSession = await liveEngine.startLive(
        language: normalizedLanguage,
      );
      late final _ManagedLiveTranscriptionSession managedSession;
      managedSession = _ManagedLiveTranscriptionSession(
        engineSession,
        onStopped: () {
          if (identical(_activeLiveSession, managedSession)) {
            _activeLiveSession = null;
            _isBusy = false;
          }
        },
      );
      _activeLiveSession = managedSession;
      return managedSession;
    } on AudioTranscriptionException {
      _isBusy = false;
      rethrow;
    } on Object {
      _isBusy = false;
      throw const AudioTranscriptionException(
        'Could not start live transcription on this device.',
      );
    }
  }

  void _ensureAvailable() {
    if (_disposed) {
      throw const AudioTranscriptionException(
        'The transcription service is no longer available.',
      );
    }
    if (_isBusy) {
      throw const AudioTranscriptionException(
        'Another recording is already being transcribed.',
      );
    }
  }

  String _normalizeLanguage(String? language) {
    final normalizedLanguage = language?.trim().toLowerCase();
    if (normalizedLanguage == null || normalizedLanguage.isEmpty) return 'en';
    if (!RegExp(r'^[a-z]{2}$').hasMatch(normalizedLanguage) ||
        !supportedLanguageCodes.contains(normalizedLanguage)) {
      throw const AudioTranscriptionFileException(
        'Transcription language must be English, Malay, or Chinese.',
      );
    }
    return normalizedLanguage;
  }

  Future<void> _ensureModelReady() async {
    if (await _engine.isModelReady()) return;
    try {
      await _engine.downloadModel();
    } on Object {
      throw const AudioTranscriptionModelException(
        'Could not download the free on-device Whisper model. '
        'Connect to Wi-Fi and try again.',
      );
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final activeSession = _activeLiveSession;
    if (activeSession != null) {
      try {
        await activeSession.stop();
      } on Object {
        // Disposal is best effort; the engine still needs to be released.
      }
    }
    await _engine.dispose();
  }
}

class _ManagedLiveTranscriptionSession
    implements JMLiveAudioTranscriptionSession {
  _ManagedLiveTranscriptionSession(this._delegate, {required this.onStopped});

  final JMLiveAudioTranscriptionSession _delegate;
  final void Function() onStopped;
  Future<String>? _stopFuture;

  @override
  Stream<String> get partials => _delegate.partials;

  @override
  void addAudio(Uint8List pcm16Bytes) => _delegate.addAudio(pcm16Bytes);

  @override
  Future<String> stop() => _stopFuture ??= _finish();

  Future<String> _finish() async {
    try {
      return (await _delegate.stop()).trim();
    } finally {
      onStopped();
    }
  }
}
