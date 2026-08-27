import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/audio_transcription_service.dart';
import 'package:jm_notes/services/local_whisper_service.dart';

void main() {
  late Directory root;
  late File audio;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('jm_local_whisper_test_');
    audio = File('${root.path}${Platform.pathSeparator}lecture.m4a');
    await audio.writeAsBytes(<int>[1, 2, 3, 4]);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test(
    'downloads the model once and defaults to English without an API key',
    () async {
      final engine = _FakeLocalWhisperEngine(
        modelReady: false,
        transcript: '  Hello class.  ',
      );
      final service = LocalWhisperTranscriptionService(engine: engine);

      final transcript = await service.transcribe(audioPath: audio.path);

      expect(transcript, 'Hello class.');
      expect(engine.downloadCalls, 1);
      expect(engine.transcribeCalls, 1);
      expect(engine.audioPath, audio.path);
      expect(engine.language, 'en');
    },
  );

  test('reuses a downloaded model and normalizes the language code', () async {
    final engine = _FakeLocalWhisperEngine(
      modelReady: true,
      transcript: 'Lecture notes',
    );
    final service = LocalWhisperTranscriptionService(engine: engine);

    await service.transcribe(audioPath: audio.path, language: ' EN ');

    expect(engine.downloadCalls, 0);
    expect(engine.language, 'en');
  });

  test('rejects a missing audio file before starting the engine', () async {
    final engine = _FakeLocalWhisperEngine(
      modelReady: true,
      transcript: 'unused',
    );
    final service = LocalWhisperTranscriptionService(engine: engine);

    await expectLater(
      service.transcribe(audioPath: '${root.path}/missing.m4a'),
      throwsA(isA<AudioTranscriptionFileException>()),
    );
    expect(engine.transcribeCalls, 0);
  });

  test('rejects transcription languages outside English Malay Chinese', () {
    final engine = _FakeLocalWhisperEngine(
      modelReady: true,
      transcript: 'unused',
    );
    final service = LocalWhisperTranscriptionService(engine: engine);

    expect(
      () => service.transcribe(audioPath: audio.path, language: 'fr'),
      throwsA(
        isA<AudioTranscriptionFileException>().having(
          (error) => error.message,
          'message',
          contains('English, Malay, or Chinese'),
        ),
      ),
    );
  });

  test(
    'turns a model download failure into an actionable free-model error',
    () async {
      final engine = _FakeLocalWhisperEngine(
        modelReady: false,
        transcript: 'unused',
        downloadError: const SocketException('offline'),
      );
      final service = LocalWhisperTranscriptionService(engine: engine);

      await expectLater(
        service.transcribe(audioPath: audio.path),
        throwsA(
          isA<AudioTranscriptionModelException>().having(
            (error) => error.message,
            'message',
            contains('Connect to Wi-Fi'),
          ),
        ),
      );
      expect(engine.transcribeCalls, 0);
    },
  );

  test(
    'does not persist a successful result when no speech is detected',
    () async {
      final engine = _FakeLocalWhisperEngine(
        modelReady: true,
        transcript: '   ',
      );
      final service = LocalWhisperTranscriptionService(engine: engine);

      await expectLater(
        service.transcribe(audioPath: audio.path),
        throwsA(
          isA<AudioTranscriptionException>().having(
            (error) => error.message,
            'message',
            contains('No speech was detected'),
          ),
        ),
      );
    },
  );

  test('disposes its local engine', () async {
    final engine = _FakeLocalWhisperEngine(
      modelReady: true,
      transcript: 'unused',
    );
    final service = LocalWhisperTranscriptionService(engine: engine);

    await service.dispose();

    expect(engine.disposeCalls, 1);
    await expectLater(
      service.transcribe(audioPath: audio.path),
      throwsA(isA<AudioTranscriptionException>()),
    );
  });

  test('streams partial text and returns a final live transcript', () async {
    final engine = _FakeLocalWhisperEngine(
      modelReady: false,
      transcript: 'File fallback',
    );
    final service = LocalWhisperTranscriptionService(engine: engine);

    await service.prepareLiveTranscription();
    final session = await service.startLiveTranscription(language: ' EN ');
    final partial = session.partials.first;
    engine.liveSession.emit('Lecture in progress');
    session.addAudio(Uint8List.fromList(<int>[1, 2, 3, 4]));

    expect(await partial, 'Lecture in progress');
    expect(engine.downloadCalls, 1);
    expect(engine.liveStarts, 1);
    expect(engine.liveLanguage, 'en');
    expect(engine.liveSession.audio, <int>[1, 2, 3, 4]);
    await expectLater(
      service.transcribe(audioPath: audio.path),
      throwsA(isA<AudioTranscriptionException>()),
    );

    engine.liveSession.finalText = '  Completed lecture.  ';
    expect(await session.stop(), 'Completed lecture.');
    expect(await service.transcribe(audioPath: audio.path), 'File fallback');
  });
}

class _FakeLocalWhisperEngine
    implements LocalWhisperEngine, LocalWhisperLiveEngine {
  _FakeLocalWhisperEngine({
    required this.modelReady,
    required this.transcript,
    this.downloadError,
  });

  bool modelReady;
  final String? transcript;
  final Object? downloadError;
  int downloadCalls = 0;
  int transcribeCalls = 0;
  int disposeCalls = 0;
  int liveStarts = 0;
  String? audioPath;
  String? language;
  String? liveLanguage;
  final _FakeLiveSession liveSession = _FakeLiveSession();

  @override
  Future<bool> isModelReady() async => modelReady;

  @override
  Future<void> downloadModel() async {
    downloadCalls += 1;
    if (downloadError case final error?) throw error;
    modelReady = true;
  }

  @override
  Future<String?> transcribe({
    required String audioPath,
    required String language,
  }) async {
    transcribeCalls += 1;
    this.audioPath = audioPath;
    this.language = language;
    return transcript;
  }

  @override
  Future<void> dispose() async {
    disposeCalls += 1;
  }

  @override
  Future<JMLiveAudioTranscriptionSession> startLive({
    required String language,
  }) async {
    liveStarts += 1;
    liveLanguage = language;
    return liveSession;
  }
}

class _FakeLiveSession implements JMLiveAudioTranscriptionSession {
  final StreamController<String> _partials = StreamController<String>();
  final List<int> audio = <int>[];
  String finalText = '';
  Future<String>? _stopFuture;

  @override
  Stream<String> get partials => _partials.stream;

  void emit(String text) => _partials.add(text);

  @override
  void addAudio(Uint8List pcm16Bytes) => audio.addAll(pcm16Bytes);

  @override
  Future<String> stop() => _stopFuture ??= _finish();

  Future<String> _finish() async {
    await _partials.close();
    return finalText;
  }
}
