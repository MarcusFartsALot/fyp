import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

Future<String> generateNotebookNotes(String text) async {
  if (text.trim().isEmpty || text.length > 120000) {
    throw const FormatException(
      'Choose a recording with readable transcript text',
    );
  }
  final supabase = Supabase.instance.client;
  final user = supabase.auth.currentUser?.id;
  if (user == null) {
    throw const FormatException('Sign in to create audio notes');
  }
  final session = await supabase.functions.invoke(
    'transcription-session',
    body: {'purpose': 'notes'},
  );
  final data = session.data;
  final url = data is Map ? Uri.tryParse('${data['url']}') : null;
  if (url == null ||
      url.scheme != 'https' ||
      url.path != '/bart/summarize' ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment ||
      data['token'] is! String ||
      supabase.auth.currentUser?.id != user) {
    throw const FormatException(
      'Could not connect to audio notes\nPlease try again',
    );
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.postUrl(url);
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${data['token']}',
    );
    request.add(utf8.encode(jsonEncode({'transcript': text})));
    final response = await request.close().timeout(const Duration(minutes: 10));
    if (response.statusCode == 503) {
      throw const FormatException(
        'Audio notes is busy right now\nPlease try again shortly',
      );
    }
    if (response.statusCode != 200) {
      throw const FormatException(
        'Could not create your audio notes\nPlease try again',
      );
    }
    final result = jsonDecode(
      await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(minutes: 10)),
    );
    if (supabase.auth.currentUser?.id != user ||
        result is! Map ||
        result['summary'] is! String ||
        (result['summary'] as String).trim().isEmpty) {
      throw const FormatException(
        'Could not read your audio notes\nPlease try again',
      );
    }
    return result['summary'] as String;
  } finally {
    client.close(force: true);
  }
}
