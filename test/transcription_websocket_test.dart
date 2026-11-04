import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/config/transcription_config.dart';
import 'package:jm_notes/services/audio_transcription_service.dart';
import 'package:jm_notes/services/transcription_websocket_service.dart';

void main() {
  test(
    'real socket sends start/binary/stop in order and receives completed',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final received = <dynamic>[];
      server.transform(WebSocketTransformer()).listen((socket) {
        socket.listen((message) {
          received.add(message);
          if (message is String) {
            final type = jsonDecode(message)['type'];
            if (type == 'start') socket.add('{"type":"ready"}');
            if (type == 'stop') {
              socket.add(
                '{"type":"completed","transcript":"Hi","duration":0.1}',
              );
            }
          }
        });
      });
      final service = TranscriptionWebSocketService();
      final events = <TranscriptEvent>[];
      final subscription = service.events.listen(events.add);
      await service.connect(
        TranscriptionConfig(url: 'ws://127.0.0.1:${server.port}/ws/transcribe'),
        'en',
      );
      service.addAudio(Uint8List(3200));
      await service.stop();
      expect(jsonDecode(received.first)['format'], 'pcm_s16le');
      expect(received[1], hasLength(3200));
      expect(events.last['transcript'], 'Hi');
      await subscription.cancel();
      await service.close();
    },
  );

  test(
    'server error before ready is surfaced instead of opening microphone',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.transform(WebSocketTransformer()).listen((socket) {
        socket.add('{"type":"error","message":"Model unavailable"}');
        socket.close();
      });
      final service = TranscriptionWebSocketService();
      final errors = <Object>[];
      service.events.listen((_) {}, onError: errors.add);
      await expectLater(
        service.connect(
          TranscriptionConfig(
            url: 'ws://127.0.0.1:${server.port}/ws/transcribe',
          ),
          'en',
        ),
        throwsA(isA<AudioTranscriptionException>()),
      );
      expect(errors, isNotEmpty);
      await service.close();
    },
  );
}
