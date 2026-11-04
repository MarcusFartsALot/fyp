import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/config/transcription_config.dart';
import 'package:jm_notes/data/live_transcript.dart';
import 'package:jm_notes/local/local_database.dart';
import 'package:jm_notes/repositories/live_transcript_repository.dart';
import 'package:jm_notes/services/audio_input_service.dart';
import 'package:jm_notes/services/live_transcription_controller.dart';
import 'package:jm_notes/services/transcription_websocket_service.dart';

class FakeInput implements AudioInputService {
  final audio = StreamController<Uint8List>();
  bool started = false, paused = false, disposed = false;
  @override
  Future<Stream<Uint8List>> start() async {
    started = true;
    return audio.stream;
  }

  @override
  Future<void> pause() async {
    paused = true;
  }

  @override
  Future<void> resume() async {
    paused = false;
  }

  @override
  Future<void> stop() async {
    unawaited(audio.close());
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class FakeConnection implements LiveTranscriptionConnection {
  final messages = StreamController<TranscriptEvent>.broadcast(sync: true);
  Completer<void>? connectGate;
  bool closed = false;
  int receivedBytes = 0;
  @override
  Stream<TranscriptEvent> get events => messages.stream;
  @override
  Future<void> connect(TranscriptionConfig config, String language) async {
    await connectGate?.future;
  }

  @override
  void addAudio(Uint8List bytes) {
    receivedBytes += bytes.length;
  }

  @override
  Future<void> stop() async {
    messages.add({
      'type': 'completed',
      'transcript': 'Hello world.',
      'duration': receivedBytes / 32000,
      'language': 'en',
    });
  }

  @override
  Future<void> close() async {
    closed = true;
    await messages.close();
  }
}

class MemoryTranscripts implements LocalDatabase {
  final rows = <String, LiveTranscript>{};
  @override
  Future<void> saveLiveTranscript(LiveTranscript item) async {
    rows['${item.userId}:${item.id}'] = item;
  }

  @override
  Future<List<LiveTranscript>> getLiveTranscripts(String userId) async =>
      rows.values.where((item) => item.userId == userId).toList();
  @override
  Future<void> deleteLiveTranscript(String userId, String id) async {
    rows.remove('$userId:$id');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const config = TranscriptionConfig(
  url: 'ws://192.168.1.100:8000/ws/transcribe',
);
Future<void> tick() => Future<void>.delayed(Duration.zero);

void main() {
  test('short recording forwards PCM and flushes final text', () async {
    final input = FakeInput();
    final connection = FakeConnection();
    final controller = LiveTranscriptionController(
      userId: 'a',
      currentUserId: () => 'a',
      inputFactory: (_) => input,
      connectionFactory: () => connection,
    );
    addTearDown(controller.dispose);
    await controller.start(config, AudioSourceType.phone, 'en');
    input.audio.add(Uint8List(16000));
    await tick();
    expect(connection.receivedBytes, 16000);
    await controller.stop();
    expect(controller.state, LiveRecordingState.completed);
    expect(controller.text, 'Hello world.');
    expect(controller.durationSeconds, .5);
    expect(input.disposed, isTrue);
    expect(connection.closed, isTrue);
  });

  test(
    'partial replaces hypothesis and duplicate segment IDs stay stable',
    () async {
      final input = FakeInput();
      final connection = FakeConnection();
      final controller = LiveTranscriptionController(
        userId: 'a',
        currentUserId: () => 'a',
        inputFactory: (_) => input,
        connectionFactory: () => connection,
      );
      await controller.start(config, AudioSourceType.phone, 'auto');
      connection.messages.add({
        'type': 'partial',
        'text': 'hello',
        'language': 'en',
      });
      connection.messages.add({
        'type': 'partial',
        'text': 'Hello world',
        'language': 'en',
      });
      expect(controller.text, 'Hello world');
      connection.messages.add({
        'type': 'segment_final',
        'segment_id': 1,
        'text': 'Hello world.',
        'language': 'en',
      });
      connection.messages.add({
        'type': 'segment_final',
        'segment_id': 1,
        'text': 'duplicated',
        'language': 'en',
      });
      connection.messages.add({
        'type': 'partial',
        'text': ' Next',
        'language': 'en',
      });
      expect(controller.text, 'Hello world. Next');
      await controller.interrupt('Network lost');
      expect(controller.text, 'Hello world. Next');
      expect(controller.state, LiveRecordingState.failed);
      controller.dispose();
    },
  );

  test(
    'pause excludes audio and resume keeps the same source/session',
    () async {
      final input = FakeInput();
      final connection = FakeConnection();
      var creations = 0;
      final controller = LiveTranscriptionController(
        userId: 'a',
        currentUserId: () => 'a',
        inputFactory: (_) {
          creations++;
          return input;
        },
        connectionFactory: () => connection,
      );
      await controller.start(config, AudioSourceType.glasses, 'ms');
      await controller.pause();
      input.audio.add(Uint8List(100));
      await tick();
      expect(connection.receivedBytes, 0);
      await controller.resume();
      input.audio.add(Uint8List(100));
      await tick();
      expect(connection.receivedBytes, 100);
      expect(creations, 1);
      expect(controller.source, AudioSourceType.glasses);
      await controller.stop();
      controller.dispose();
    },
  );

  test('account change while connecting never starts microphone', () async {
    var owner = 'a';
    final input = FakeInput();
    final connection = FakeConnection();
    connection.connectGate = Completer<void>();
    final controller = LiveTranscriptionController(
      userId: 'a',
      currentUserId: () => owner,
      inputFactory: (_) => input,
      connectionFactory: () => connection,
    );
    final starting = controller.start(config, AudioSourceType.phone, 'en');
    await tick();
    owner = 'b';
    await controller.accountChanged();
    connection.connectGate!.complete();
    await starting;
    expect(input.started, isFalse);
    expect(connection.closed, isTrue);
    expect(controller.text, isEmpty);
    controller.dispose();
  });

  test(
    'saved records are owner scoped and switching accounts rejects mutations',
    () async {
      var owner = 'a';
      final database = MemoryTranscripts();
      final repository = LiveTranscriptRepository(
        currentUserId: () => owner,
        database: database,
      );
      final record = LiveTranscript(
        id: '1',
        userId: 'a',
        title: 'Lecture',
        source: AudioSourceType.phone,
        createdAt: DateTime.utc(2026),
        durationSeconds: 1,
        language: 'en',
        text: 'Private note.',
      );
      await repository.save(record);
      expect(LiveTranscript.fromMap(record.toMap()).text, record.text);
      owner = 'b';
      expect(await repository.list('b'), isEmpty);
      await expectLater(repository.save(record), throwsStateError);
      await expectLater(repository.delete('a', '1'), throwsStateError);
      expect(database.rows.length, 1);
    },
  );

  test('server URL validation and health path keep the configured host', () {
    expect(
      config.endpoint('/health').toString(),
      'http://192.168.1.100:8000/health',
    );
    expect(
      () => const TranscriptionConfig(url: 'http://host').websocketUri,
      throwsFormatException,
    );
    expect(
      () =>
          const TranscriptionConfig(
            url: 'ws://user:secret@host/ws/transcribe',
          ).websocketUri,
      throwsFormatException,
    );
  });
}
