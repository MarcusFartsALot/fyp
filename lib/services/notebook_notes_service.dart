import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/ai_notes_config.dart';

Future<String> generateNotebookNotes(
  String text, {
  HttpClient? transport,
}) async {
  if (text.trim().isEmpty || text.length > 120000) {
    throw const FormatException(
      'Choose a recording with readable transcript text',
    );
  }
  final result = await _requestAudioNotes('summarize', {
    'transcript': text,
  }, transport: transport);
  if (result['summary'] is! String ||
      (result['summary'] as String).trim().isEmpty) {
    throw const FormatException('Could not read your audio notes');
  }
  return result['summary'] as String;
}

Future<Map<String, dynamic>> judgeComparison(
  Map<String, Object?> payload, {
  required HttpClient transport,
}) => _requestAudioNotes('comparison-judge', payload, transport: transport);

Future<({Uri url, String token})> _teamBartRoute(
  SupabaseClient supabase,
) async {
  final FunctionResponse session;
  try {
    session = await supabase.functions.invoke(
      'transcription-session',
      body: {'purpose': 'notes'},
    );
  } on FunctionException {
    throw const FormatException(
      'Could not get access to BART. Check the configured audio host.',
    );
  }
  final data = session.data;
  final url = data is Map ? Uri.tryParse('${data['url']}') : null;
  if (url == null ||
      url.scheme != 'https' ||
      url.path != '/bart/summarize' ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment ||
      data['token'] is! String) {
    throw const FormatException(
      'Could not connect to audio notes\nPlease try again',
    );
  }
  return (url: url, token: data['token'] as String);
}

Future<Map<String, dynamic>> _requestAudioNotes(
  String operation,
  Map<String, Object?> payload, {
  HttpClient? transport,
}) async {
  final judging = operation == 'comparison-judge';
  final supabase = Supabase.instance.client;
  final user = supabase.auth.currentUser?.id;
  if (user == null) {
    throw const FormatException('Sign in to create audio notes');
  }
  final localHost = await AiNotesConfig.loadBartEndpoint();
  // A configured personal host uses the identity supplied by Tailscale Serve.
  final route = localHost == null ? await _teamBartRoute(supabase) : null;
  if (supabase.auth.currentUser?.id != user) {
    throw const FormatException('Your account changed. Reopen AI summarize.');
  }
  final url = (localHost ?? route!.url).replace(path: '/bart/$operation');
  final client =
      transport ??
      (HttpClient()..connectionTimeout = const Duration(seconds: 12));
  try {
    final request = await client.postUrl(url);
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    if (route != null) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${route.token}',
      );
    }
    request.add(utf8.encode(jsonEncode(payload)));
    final response = await request.close().timeout(const Duration(minutes: 10));
    if (response.statusCode != 200) {
      await response.drain<void>().timeout(const Duration(seconds: 5));
      throw FormatException(switch (response.statusCode) {
        401 || 403 when localHost != null =>
          'Connect this phone to Tailscale with the account running your BART host.',
        401 || 403 =>
          'BART rejected the sign-in ticket. Check the audio host’s signing configuration.',
        404 when judging =>
          'Update and restart BART on the configured audio host to enable the comparison judge.',
        404 || 502 || 504 =>
          'The configured audio host could not reach BART. Start BART and check its private route.',
        503 =>
          judging
              ? 'The comparison judge is busy. Try again shortly.'
              : 'BART is busy. Try again shortly.',
        422 when judging =>
          'Use a shorter source so the judge can read both complete summaries.',
        _ when judging =>
          'The judge could not score the summaries. Check the judge model on the BART host.',
        _ => 'BART could not create a summary. Check the BART server terminal.',
      });
    }
    final result = jsonDecode(
      await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(minutes: 10)),
    );
    if (supabase.auth.currentUser?.id != user ||
        result is! Map<String, dynamic>) {
      throw const FormatException(
        'Could not read your audio notes\nPlease try again',
      );
    }
    return result;
  } on SocketException {
    throw const FormatException(
      'Could not reach the configured BART host. Check Tailscale and the BART server.',
    );
  } finally {
    if (transport == null) client.close(force: true);
  }
}
