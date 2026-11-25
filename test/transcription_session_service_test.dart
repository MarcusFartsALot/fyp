import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/audio_transcription_service.dart';
import 'package:jm_notes/services/transcription_session_service.dart';
import 'package:jm_notes/config/transcription_config.dart';

void main() {
  final now = DateTime.fromMillisecondsSinceEpoch(1000000);
  final valid = {
    'url': 'wss://computer.example.ts.net/ws/transcribe',
    'token': 'ticket',
    'expires_at': 1060,
  };
  test('accepts a secure backend destination and fresh ticket', () {
    final config = TranscriptionSessionService.parse(valid, now: now);
    expect(config.websocketUri.host, 'computer.example.ts.net');
    expect(config.headers, {'Authorization': 'Bearer ticket'});
  });
  test('configured Whisper route forwards its admission ticket', () {
    const config = TranscriptionConfig(
      url: 'wss://computer.example.ts.net/whisper/ws/transcribe',
      token: 'ticket',
    );
    expect(config.websocketUri.path, '/whisper/ws/transcribe');
    expect(config.headers, {'Authorization': 'Bearer ticket'});
  });
  test('rejects expired, missing, malformed and insecure backend sessions', () {
    for (final data in [
      null,
      {},
      {...valid, 'expires_at': 999},
      {...valid, 'token': ''},
      {...valid, 'url': 'ws://192.168.1.10:8000/ws/transcribe'},
      {...valid, 'url': 'wss://user:secret@host/ws/transcribe'},
      {...valid, 'url': 'wss://host/ws/transcribe?token=leak'},
    ]) {
      expect(
        () => TranscriptionSessionService.parse(data, now: now),
        throwsA(isA<AudioTranscriptionException>()),
      );
    }
  });
}
