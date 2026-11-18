import 'package:flutter/foundation.dart';

class TranscriptionConfig {
  const TranscriptionConfig({required this.url, this.token = ''});
  final String url;
  final String token;

  Uri get websocketUri {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !['ws', 'wss'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !const [
          '/ws/transcribe',
          '/whisper/ws/transcribe',
        ].contains(uri.path)) {
      throw const FormatException(
        'The transcription backend returned an invalid server address.',
      );
    }
    if (kReleaseMode && uri.scheme != 'wss') {
      throw const FormatException(
        'Release builds require a secure wss:// server.',
      );
    }
    return uri;
  }

  Map<String, String> get headers =>
      token.isEmpty ? {} : {'Authorization': 'Bearer $token'};
}
