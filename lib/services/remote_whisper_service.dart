import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import '../config/transcription_config.dart';
import 'audio_transcription_service.dart';
import 'transcription_websocket_service.dart';

/// Computer-hosted Whisper adapter for the existing document Audio panel.
class RemoteWhisperTranscriptionService
    implements
        JMAudioTranscriptionService,
        JMLiveAudioTranscriptionService,
        JMDisposableAudioTranscriptionService {
  RemoteWhisperTranscriptionService({
    required this.configuration,
    LiveTranscriptionConnection Function()? connectionFactory,
  }) : _factory = connectionFactory ?? TranscriptionWebSocketService.new;
  final Future<TranscriptionConfig> Function() configuration;
  final LiveTranscriptionConnection Function() _factory;
  RemoteWhisperSession? _active;
  bool _disposed = false;

  @override
  Future<void> prepareLiveTranscription() async {
    if (_disposed) {
      throw const AudioTranscriptionException('Audio panel closed.');
    }
  }

  @override
  Future<JMLiveAudioTranscriptionSession> startLiveTranscription({
    String? language,
  }) async {
    if (_disposed || _active != null) {
      throw const AudioTranscriptionException(
        'Another transcription is active.',
      );
    }
    final config = await configuration();
    if (_disposed || _active != null) {
      throw const AudioTranscriptionException('Audio panel closed.');
    }
    config.websocketUri;
    final connection = _factory();
    final session = RemoteWhisperSession(connection, () => _active = null);
    _active = session;
    try {
      await connection.connect(config, language ?? 'auto');
      if (_disposed) {
        throw const AudioTranscriptionException('Audio panel closed.');
      }
      return session;
    } catch (_) {
      await session.abort();
      rethrow;
    }
  }

  @override
  Future<String> transcribe({
    required String audioPath,
    String? language,
  }) async {
    // Document recordings are canonical 16 kHz mono PCM16 WAV files.
    final file = await File(audioPath).open();
    RemoteWhisperSession? session;
    try {
      final header = await file.read(44);
      if (header.length != 44) {
        throw const AudioTranscriptionException('Invalid WAV recording.');
      }
      final data = ByteData.sublistView(header);
      if (String.fromCharCodes(header.sublist(0, 4)) != 'RIFF' ||
          String.fromCharCodes(header.sublist(8, 12)) != 'WAVE' ||
          String.fromCharCodes(header.sublist(36, 40)) != 'data' ||
          data.getUint16(20, Endian.little) != 1 ||
          data.getUint16(22, Endian.little) != 1 ||
          data.getUint32(24, Endian.little) != 16000 ||
          data.getUint16(34, Endian.little) != 16) {
        throw const AudioTranscriptionException(
          'Computer Whisper requires a 16 kHz mono PCM16 WAV recording.',
        );
      }
      session =
          await startLiveTranscription(language: language)
              as RemoteWhisperSession;
      // Replay at capture speed to respect the bounded server receive queue.
      while (true) {
        final chunk = await file.read(3200);
        if (chunk.isEmpty) break;
        session.addAudio(chunk);
        await Future<void>.delayed(
          Duration(microseconds: chunk.length * 1000000 ~/ 32000),
        );
      }
      return await session.stop();
    } finally {
      await file.close();
      await session?.abort();
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _active?.abort();
  }
}

class RemoteWhisperSession implements JMLiveAudioTranscriptionSession {
  RemoteWhisperSession(this.connection, this.onClosed) {
    _subscription = connection.events.listen(
      _receive,
      onError: (Object error) {
        _error = error;
        if (_updates.hasListener) _updates.addError(error);
      },
    );
  }
  final LiveTranscriptionConnection connection;
  final void Function() onClosed;
  final _updates = StreamController<String>.broadcast();
  late final StreamSubscription<TranscriptEvent> _subscription;
  final _segments = <int, String>{};
  String provisional = '';
  String language = '';
  String? _completed;
  Object? _error;
  bool _closed = false;
  Future<String>? _stop;
  String get stableText => _segments.values.join();
  @override
  Stream<String> get partials => _updates.stream;
  void _receive(TranscriptEvent event) {
    switch (event['type']) {
      case 'partial':
        provisional = event['text'] as String;
      case 'segment_final':
        _segments.putIfAbsent(
          (event['segment_id'] as num).toInt(),
          () => event['text'] as String,
        );
        provisional = '';
      case 'completed':
        _completed = event['transcript'] as String;
        provisional = '';
    }
    if (event['language'] is String) language = event['language'] as String;
    if (!_closed) _updates.add(_completed ?? '$stableText$provisional');
  }

  @override
  void addAudio(Uint8List bytes) {
    if (_error != null) throw _error!;
    if (_closed) {
      throw const AudioTranscriptionException('Whisper connection closed.');
    }
    connection.addAudio(bytes);
  }

  @override
  Future<String> stop() => _stop ??= _finish();
  Future<String> _finish() async {
    try {
      if (_error != null) throw _error!;
      await connection.stop();
      return (_completed ?? '$stableText$provisional').trim();
    } finally {
      await abort();
    }
  }

  Future<void> abort() async {
    if (_closed) return;
    _closed = true;
    await _subscription.cancel();
    await connection.close();
    unawaited(_updates.close());
    onClosed();
  }
}
