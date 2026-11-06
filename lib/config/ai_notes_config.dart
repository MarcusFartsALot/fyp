import 'package:flutter/foundation.dart';

/// Build-time developer routing. Addresses are not authentication secrets.
class AiNotesConfig {
  static const maxImages = 20;
  static const maxImageBytes = 25 * 1024 * 1024;
  static const maxBatchBytes = 200 * 1024 * 1024;
  static const _urls = String.fromEnvironment('AI_NOTES_API_URLS');
  // Retains compatibility with existing developer build commands.
  static const defaultUrl = String.fromEnvironment('AI_NOTES_API_URL');
  static List<Uri> get endpoints =>
      parseEndpoints(_urls.isEmpty ? defaultUrl : _urls);

  static List<Uri> parseEndpoints(String value) {
    final values = value
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    final urls = values.map(parseUrl).toSet().toList(growable: false);
    if (urls.length > 3) {
      throw const FormatException('Configure up to three AI hosts');
    }
    return List.unmodifiable(urls);
  }

  static Uri parseUrl(String input) {
    final uri = Uri.tryParse(input.trim());
    final local =
        uri != null &&
        kDebugMode &&
        const ['127.0.0.1', 'localhost', '10.0.2.2'].contains(uri.host);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !(uri.scheme == 'https' && uri.host.endsWith('.ts.net') ||
            local && uri.scheme == 'http') ||
        uri.path != '' && uri.path != '/') {
      throw const FormatException(
        'Enter a valid private HTTPS service address',
      );
    }
    return uri.replace(path: '/');
  }
}
