import 'dart:convert';
import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/ai_notes_config.dart';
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
      final hosts = await AiNotesConfig.loadWhisperEndpoints();
      Uri? selectedHost;
      if (hosts.isNotEmpty) {
        final transport =
            HttpClient()..connectionTimeout = const Duration(seconds: 4);
        try {
          for (final host in hosts) {
            try {
              final request = await transport.getUrl(
                host.resolve('whisper/health'),
              );
              request.followRedirects = false;
              final response = await request.close().timeout(
                const Duration(seconds: 5),
              );
              final raw = await response
                  .transform(utf8.decoder)
                  .join()
                  .timeout(const Duration(seconds: 5));
              final health = jsonDecode(raw);
              if (response.statusCode != 200 ||
                  health is! Map ||
                  health['model_available'] != true ||
                  health['authentication_configured'] != true) {
                continue;
              }
              if (client.auth.currentUser?.id != userId) {
                throw const AudioTranscriptionException(
                  'Your account changed. Open Audio again.',
                );
              }
              selectedHost = host;
              break;
            } on AudioTranscriptionException {
              rethrow;
            } catch (_) {
              // Try the next configured Whisper host before starting audio.
            }
          }
        } finally {
          transport.close(force: true);
        }
        if (selectedHost == null) {
          throw const AudioTranscriptionException(
            'Whisper is unavailable. Start it on a configured host and connect Tailscale.',
          );
        }
      }
      final response = await client.functions
          .invoke('transcription-session', body: {'purpose': 'transcribe'})
          .timeout(const Duration(seconds: 15));
      if (client.auth.currentUser?.id != userId) {
        throw const AudioTranscriptionException(
          'Your account changed. Open Audio again.',
        );
      }
      // Every host requires a fresh ticket, including developer-configured PCs.
      // Probe first so the ticket's short admission window starts at connection.
      final session = parse(response.data);
      if (selectedHost == null) return session;
      return TranscriptionConfig(
        url:
            selectedHost
                .replace(scheme: 'wss', path: '/whisper/ws/transcribe')
                .toString(),
        token: session.token,
      );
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
