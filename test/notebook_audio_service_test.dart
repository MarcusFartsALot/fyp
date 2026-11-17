import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_audio_recording.dart';
import 'package:jm_notes/services/notebook_audio_service.dart';
import 'package:jm_notes/services/notebook_audio_storage.dart';
import 'package:jm_notes/services/audio_transcription_service.dart';

void main() {
  test(
    'saved live text is reused even when the caller has stale metadata',
    () async {
      final store = _MemoryNotebookAudioStore();
      final transcriber = _FakeTranscriber('Should not be requested');
      final repository = NotebookAudioRepository(
        store: store,
        transcriptionService: transcriber,
      );
      final original = _recording();
      final saved = await repository.saveTranscript(
        original,
        'Saved live speech.',
      );
      final reused = await repository.transcribe(original);
      expect(reused.transcript, saved.transcript);
      expect(reused.transcribedAt, saved.transcribedAt);
      expect(transcriber.audioPath, isNull);
      expect(store.items.single.transcript, 'Saved live speech.');
    },
  );

  test('pause excludes idle time from the timer and saved duration', () async {
    final root = await Directory.systemTemp.createTemp('jm_pause_');
    addTearDown(() => root.delete(recursive: true));
    final store = _MemoryNotebookAudioStore(
      recordingPath: '${root.path}/clip.wav',
    );
    var now = DateTime.utc(2026, 11, 5);
    final service = NotebookAudioCaptureService(
      store: store,
      recorder: _PausableRecorder(),
      clock: () => now,
    );
    await service.start('notebook');
    now = now.add(const Duration(seconds: 3));
    await service.pause();
    now = now.add(const Duration(seconds: 20));
    expect(service.elapsed, const Duration(seconds: 3));
    await service.resume();
    now = now.add(const Duration(seconds: 2));
    final saved = await service.stop();
    expect(saved.duration, const Duration(seconds: 5));
    expect(service.isPaused, isFalse);
    await service.dispose();
  });

  test(
    'failed startup can discard a WAV before a consumer subscribes',
    () async {
      final root = await Directory.systemTemp.createTemp('jm_abort_wav_');
      addTearDown(() => root.delete(recursive: true));
      final capture = await Pcm16WavCapture.create('${root.path}/clip.wav');
      await capture.abort(deleteFile: true).timeout(const Duration(seconds: 2));
      expect(await File(capture.path).exists(), isFalse);
    },
  );
  test(
    'repository persists the transcript returned by the injected service',
    () async {
      final store = _MemoryNotebookAudioStore();
      final transcriber = _FakeTranscriber('Recorded lecture transcript.');
      final repository = NotebookAudioRepository(
        store: store,
        transcriptionService: transcriber,
        clock: () => DateTime.utc(2026, 8, 26, 10, 12),
      );
      final recording = _recording();
      await store.upsert(recording);

      final completed = await repository.transcribe(recording, language: 'en');

      expect(transcriber.audioPath, recording.localPath);
      expect(transcriber.language, 'en');
      expect(completed.transcript, 'Recorded lecture transcript.');
      expect(
        completed.transcriptionStatus,
        NotebookAudioTranscriptionStatus.completed,
      );
      expect(store.items.single.transcript, completed.transcript);
    },
  );

  test(
    'repository persists a retryable failure without exposing internals',
    () async {
      final store = _MemoryNotebookAudioStore();
      final repository = NotebookAudioRepository(
        store: store,
        transcriptionService: _ThrowingTranscriber(StateError('socket detail')),
      );
      final recording = _recording();
      await store.upsert(recording);

      await expectLater(
        repository.transcribe(recording),
        throwsA(isA<NotebookAudioTranscriptionFailure>()),
      );

      expect(
        store.items.single.transcriptionStatus,
        NotebookAudioTranscriptionStatus.failed,
      );
      expect(
        store.items.single.transcriptionError,
        'Could not transcribe this recording; please try again',
      );
    },
  );

  test(
    'repository converts an empty transcript into retryable failure',
    () async {
      final store = _MemoryNotebookAudioStore();
      final repository = NotebookAudioRepository(
        store: store,
        transcriptionService: _FakeTranscriber('   '),
      );
      final recording = _recording();
      await store.upsert(recording);

      await expectLater(
        repository.transcribe(recording),
        throwsA(isA<NotebookAudioTranscriptionFailure>()),
      );
      expect(
        store.items.single.transcriptionStatus,
        NotebookAudioTranscriptionStatus.failed,
      );
      expect(store.items.single.transcriptionError, contains('No speech'));
    },
  );

  test(
    'capture service registers the stopped file with measured duration',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jm_notebook_audio_capture_test_',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = _MemoryNotebookAudioStore(
        recordingPath:
            '${root.path}${Platform.pathSeparator}captured-lecture.m4a',
      );
      final recorder = _FakeRecorder();
      final times =
          <DateTime>[
            DateTime.utc(2026, 8, 26, 10),
            DateTime.utc(2026, 8, 26, 10, 0, 6),
          ].iterator;
      final service = NotebookAudioCaptureService(
        store: store,
        recorder: recorder,
        clock: () {
          times.moveNext();
          return times.current;
        },
      );

      await service.start('notebook-1');
      final saved = await service.stop();

      expect(recorder.startedPath, store.recordingPath);
      expect(saved.notebookId, 'notebook-1');
      expect(saved.duration, const Duration(seconds: 6));
      expect(service.isRecording, isFalse);
    },
  );

  test('PCM stream is preserved as a playable 16 kHz mono WAV', () async {
    final root = await Directory.systemTemp.createTemp(
      'jm_notebook_live_wav_test_',
    );
    addTearDown(() => root.delete(recursive: true));
    final path = '${root.path}${Platform.pathSeparator}live.wav';
    final source = StreamController<Uint8List>();
    final capture = await Pcm16WavCapture.create(path);
    final forwarded = capture.stream.expand<int>((chunk) => chunk).toList();
    capture.bind(source.stream);

    source
      ..add(Uint8List.fromList(<int>[1, 2, 3, 4]))
      ..add(Uint8List.fromList(<int>[5, 6]));
    await source.close();
    await capture.completed;

    expect(await forwarded, <int>[1, 2, 3, 4, 5, 6]);
    final bytes = await File(path).readAsBytes();
    expect(bytes.length, 50);
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
    expect(String.fromCharCodes(bytes.sublist(36, 40)), 'data');
    final header = ByteData.sublistView(bytes, 0, 44);
    expect(header.getUint16(22, Endian.little), 1);
    expect(header.getUint32(24, Endian.little), 16000);
    expect(header.getUint16(34, Endian.little), 16);
    expect(header.getUint32(40, Endian.little), 6);
    expect(bytes.sublist(44), <int>[1, 2, 3, 4, 5, 6]);
  });
}

NotebookAudioRecording _recording() => NotebookAudioRecording(
  id: 'audio-1',
  notebookId: 'notebook-1',
  title: 'Audio Clip 1',
  localPath: '/lecture.m4a',
  durationMilliseconds: 6000,
  sizeBytes: 10,
  createdAt: DateTime.utc(2026, 8, 26, 10),
  updatedAt: DateTime.utc(2026, 8, 26, 10),
);

class _FakeTranscriber implements JMAudioTranscriptionService {
  _FakeTranscriber(this.result);

  final String result;
  String? audioPath;
  String? language;

  @override
  Future<String> transcribe({
    required String audioPath,
    String? language,
  }) async {
    this.audioPath = audioPath;
    this.language = language;
    return result;
  }
}

class _ThrowingTranscriber implements JMAudioTranscriptionService {
  _ThrowingTranscriber(this.error);

  final Object error;

  @override
  Future<String> transcribe({
    required String audioPath,
    String? language,
  }) async {
    throw error;
  }
}

class _MemoryNotebookAudioStore implements NotebookAudioStore {
  _MemoryNotebookAudioStore({this.recordingPath = '/recording.m4a'});

  final String recordingPath;
  final List<NotebookAudioRecording> items = <NotebookAudioRecording>[];

  @override
  Future<String> createRecordingPath(String notebookId) async => recordingPath;

  @override
  Future<List<NotebookAudioRecording>> load(String notebookId) async => items
      .where((recording) => recording.notebookId == notebookId)
      .toList(growable: false);

  @override
  Future<void> upsert(NotebookAudioRecording recording) async {
    final index = items.indexWhere((item) => item.id == recording.id);
    if (index == -1) {
      items.add(recording);
    } else {
      items[index] = recording;
    }
  }

  @override
  Future<NotebookAudioRecording> registerRecording({
    required String notebookId,
    required String localPath,
    required Duration duration,
    String? title,
  }) async {
    final file = File(localPath);
    final now = DateTime.utc(2026, 8, 26, 10);
    final recording = NotebookAudioRecording(
      id: 'captured',
      notebookId: notebookId,
      title: title ?? 'Audio Clip 1',
      localPath: localPath,
      durationMilliseconds: duration.inMilliseconds,
      sizeBytes: await file.length(),
      createdAt: now,
      updatedAt: now,
    );
    await upsert(recording);
    return recording;
  }

  @override
  Future<void> remove({
    required String notebookId,
    required String recordingId,
  }) async {
    items.removeWhere(
      (recording) =>
          recording.notebookId == notebookId && recording.id == recordingId,
    );
  }
}

class _PausableRecorder extends _FakeRecorder
    implements NotebookAudioPausableRecorderDriver {
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
}

class _FakeRecorder implements NotebookAudioRecorderDriver {
  String? startedPath;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<void> start({required String path}) async {
    startedPath = path;
    await File(path).writeAsBytes(<int>[1, 2, 3]);
  }

  @override
  Future<String?> stop() async => startedPath;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}
