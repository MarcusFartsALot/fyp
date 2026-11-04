import 'package:flutter/foundation.dart';

class TranscriptionConfig {
  const TranscriptionConfig({required this.url, this.token = ''});
  final String url;
  final String token;
  static const defaultUrl = String.fromEnvironment('WHISPER_URL');

  Uri get websocketUri {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !['ws', 'wss'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path != '/ws/transcribe') {
      throw const FormatException(
        'Enter ws://COMPUTER_IP:8000/ws/transcribe (or wss://).',
      );
    }
    if (kReleaseMode && uri.scheme != 'wss') {
      throw const FormatException(
        'Release builds require a secure wss:// server.',
      );
    }
    return uri;
  }

  Uri endpoint(String path) => websocketUri.replace(
    scheme: websocketUri.scheme == 'wss' ? 'https' : 'http',
    path: path,
  );
  Map<String, String> get headers =>
      token.isEmpty ? {} : {'Authorization': 'Bearer $token'};
}
