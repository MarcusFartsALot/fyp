import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/transcription_config.dart';
import 'audio_transcription_service.dart';

/// Fetches a fresh, short-lived ticket from the authenticated app backend.
/// Neither the computer address nor a shared server secret is stored in the UI.
class TranscriptionSessionService {
  TranscriptionSessionService({SupabaseClient? client}) : _client = client;
  final SupabaseClient? _client;

  Future<TranscriptionConfig> create() async {
    final client = _client ?? Supabase.instance.client;
    final userId = client.auth.currentUser?.id;
    if (userId == null) {
      throw const AudioTranscriptionException(
        'Sign in before recording with Whisper.',
      );
    }
    try {
      final response = await client.functions
          .invoke('transcription-session', body: {'purpose': 'transcribe'})
          .timeout(const Duration(seconds: 15));
      if (client.auth.currentUser?.id != userId) {
        throw const AudioTranscriptionException(
          'Your account changed. Open Audio again.',
        );
      }
      return parse(response.data);
    } on AudioTranscriptionException {
      rethrow;
    } on FunctionException catch (error) {
      throw AudioTranscriptionException(
        error.status == 401
            ? 'Your session expired. Sign in again before recording.'
            : 'The transcription service is unavailable. Check the computer and backend setup.',
      );
    } catch (_) {
      throw const AudioTranscriptionException(
        'Could not reach the transcription service. Check your connection and try again.',
      );
    }
  }

  static TranscriptionConfig parse(dynamic data, {DateTime? now}) {
    if (data is! Map ||
        data['url'] is! String ||
        data['token'] is! String ||
        (data['token'] as String).isEmpty ||
        data['expires_at'] is! num ||
        (data['expires_at'] as num) * 1000 <=
            (now ?? DateTime.now()).millisecondsSinceEpoch) {
      throw const AudioTranscriptionException(
        'The backend returned an invalid or expired transcription session.',
      );
    }
    final config = TranscriptionConfig(
      url: data['url'] as String,
      token: data['token'] as String,
    );
    try {
      if (config.websocketUri.scheme != 'wss') throw const FormatException();
    } on FormatException {
      throw const AudioTranscriptionException(
        'The transcription backend needs a secure WSS address.',
      );
    }
    return config;
  }
}
