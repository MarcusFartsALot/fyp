import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/config/transcription_config.dart';
import 'package:jm_notes/services/audio_transcription_service.dart';
import 'package:jm_notes/services/remote_whisper_service.dart';
import 'package:jm_notes/services/transcription_websocket_service.dart';

void main() {
  test(
    'remote session replaces provisional text and saves authoritative completion',
    () async {
      final connection = _Connection();
      final service = RemoteWhisperTranscriptionService(
        configuration:
            () async => const TranscriptionConfig(
              url: 'ws://10.0.2.2:8000/ws/transcribe',
            ),
        connectionFactory: () => connection,
      );
      await service.prepareLiveTranscription();
      final session =
          await service.startLiveTranscription(language: 'ms')
              as RemoteWhisperSession;
      final updates = <String>[];
      session.partials.listen(updates.add);
      session.addAudio(Uint8List.fromList([1, 2]));
      connection.emit({'type': 'partial', 'text': 'Hello wor'});
      connection.emit({'type': 'partial', 'text': 'Hello world'});
      connection.emit({
        'type': 'segment_final',
        'segment_id': 0,
        'text': 'Hello ',
      });
      connection.emit({
        'type': 'segment_final',
        'segment_id': 0,
        'text': 'Hello ',
      });
      connection.emit({'type': 'partial', 'text': 'world.'});
      await Future<void>.delayed(Duration.zero);
      expect(updates.last, 'Hello world.');
      expect(session.stableText, 'Hello ');
      expect(session.provisional, 'world.');
      expect(connection.language, 'ms');
      expect(connection.audio, [1, 2]);
      expect(await session.stop(), 'Hello world!');
      expect(connection.closed, isTrue);
      await service.dispose();
    },
  );

  test('failed connection is closed and can be retried', () async {
    final connections = <_Connection>[];
    final service = RemoteWhisperTranscriptionService(
      configuration:
          () async => const TranscriptionConfig(
            url: 'ws://10.0.2.2:8000/ws/transcribe',
          ),
      connectionFactory: () {
        final connection = _Connection(failConnect: connections.isEmpty);
        connections.add(connection);
        return connection;
      },
    );
    await expectLater(
      service.startLiveTranscription(),
      throwsA(isA<AudioTranscriptionException>()),
    );
    expect(connections.first.closed, isTrue);
    final session = await service.startLiveTranscription();
    expect(await session.stop(), 'Hello world!');
    await service.dispose();
  });

  test(
    'transport errors propagate without accepting more microphone audio',
    () async {
      final connection = _Connection();
      final session = RemoteWhisperSession(connection, () {});
      final errors = <Object>[];
      session.partials.listen((_) {}, onError: errors.add);
      connection.controller.addError(
        const AudioTranscriptionException('Disconnected'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(1));
      expect(
        () => session.addAudio(Uint8List(2)),
        throwsA(isA<AudioTranscriptionException>()),
      );
      await expectLater(
        session.stop(),
        throwsA(isA<AudioTranscriptionException>()),
      );
      expect(connection.closed, isTrue);
    },
  );
}

class _Connection implements LiveTranscriptionConnection {
  _Connection({this.failConnect = false});
  final bool failConnect;
  final controller = StreamController<TranscriptEvent>.broadcast(sync: true);
  final audio = <int>[];
  String? language;
  bool closed = false;
  void emit(TranscriptEvent event) => controller.add(event);
  @override
  Stream<TranscriptEvent> get events => controller.stream;
  @override
  Future<void> connect(TranscriptionConfig config, String language) async {
    this.language = language;
    if (failConnect) {
      throw const AudioTranscriptionException('Computer unavailable');
    }
  }

  @override
  void addAudio(Uint8List bytes) => audio.addAll(bytes);
  @override
  Future<void> stop() async =>
      emit({'type': 'completed', 'transcript': 'Hello world!'});
  @override
  Future<void> close() async {
    closed = true;
    await controller.close();
  }
}
