import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/ai_notes_config.dart';

Future<String> generateBartNotes(String text, {HttpClient? transport}) async {
  if (text.trim().isEmpty || text.length > 120000) {
    throw const FormatException('Use readable source text for the comparison');
  }
  final result = await _requestBart('summarize', {
    'transcript': text,
  }, transport: transport);
  if (result['summary'] is! String ||
      (result['summary'] as String).trim().isEmpty) {
    throw const FormatException('Could not read the BART summary');
  }
  return result['summary'] as String;
}

Future<Map<String, dynamic>> judgeComparison(
  Map<String, Object?> payload, {
  required HttpClient transport,
}) => _requestBart('comparison-judge', payload, transport: transport);

Future<({Uri url, String token})> _teamBartRoute(
  SupabaseClient supabase,
) async {
  final FunctionResponse session;
  try {
    session = await supabase.functions
        .invoke('transcription-session', body: {'purpose': 'notes'})
        .timeout(const Duration(seconds: 15));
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

Future<Map<String, dynamic>> _requestBart(
  String operation,
  Map<String, Object?> payload, {
  HttpClient? transport,
}) async {
  final supabase = Supabase.instance.client;
  final user = supabase.auth.currentUser?.id;
  if (user == null) {
    throw const FormatException('Sign in to create audio notes');
  }
  final hosts = await AiNotesConfig.loadBartEndpoints();
  final team = hosts.isEmpty ? await _teamBartRoute(supabase) : null;
  final routes = team == null ? hosts : [team.url];
  for (final host in routes) {
    if (supabase.auth.currentUser?.id != user) {
      throw const FormatException('Your account changed. Reopen Summarize Notes.');
    }
    try {
      final result = await _postBart(
        host.replace(path: '/bart/$operation'),
        payload,
        judging: operation == 'comparison-judge',
        token: team?.token,
        transport: transport,
      );
      if (supabase.auth.currentUser?.id != user) {
        throw const FormatException(
          'Your account changed. Reopen Summarize Notes.',
        );
      }
      return result;
    } on _BartHostUnavailable catch (error) {
      if (host == routes.last) throw FormatException(error.message);
    }
  }
  throw const FormatException('No BART host is configured.');
}

class _BartHostUnavailable implements Exception {
  const _BartHostUnavailable(this.message);
  final String message;
}

Future<Map<String, dynamic>> _postBart(
  Uri url,
  Map<String, Object?> payload, {
  required bool judging,
  String? token,
  HttpClient? transport,
}) async {
  final client =
      transport ??
      (HttpClient()..connectionTimeout = const Duration(seconds: 12));
  try {
    final HttpClientRequest request;
    try {
      request = await client.postUrl(url);
    } on SocketException {
      throw const _BartHostUnavailable(
        'Could not reach BART. Check Tailscale and start the BART server.',
      );
    } on HandshakeException {
      throw const _BartHostUnavailable(
        'Could not establish HTTPS with BART. Check Tailscale Serve.',
      );
    }
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    request.add(utf8.encode(jsonEncode(payload)));
    final timeout = Duration(minutes: judging ? 3 : 10);
    try {
      return await _readBartResponse(
        request,
        judging: judging,
        personal: token == null,
      ).timeout(timeout);
    } on TimeoutException {
      request.abort();
      throw FormatException(
        judging
            ? 'Both summaries are ready. The judge did not respond within 3 minutes. Check the BART terminal on the host, then retry evaluation.'
            : 'BART did not finish the summary in time. Check its server terminal.',
      );
    }
  } on SocketException {
    throw const FormatException(
      'The connection to BART dropped. Check Tailscale and try again.',
    );
  } finally {
    if (transport == null) client.close(force: true);
  }
}

Future<Map<String, dynamic>> _readBartResponse(
  HttpClientRequest request, {
  required bool judging,
  required bool personal,
}) async {
  final response = await request.close();
  if (response.statusCode != 200) {
    unawaited(response.drain<void>().catchError((Object _) {}));
    final message = switch (response.statusCode) {
      401 || 403 when personal =>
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
        'The judge rejected this input. Try a shorter source and check the BART terminal for details.',
      _ when judging =>
        'The judge could not score the summaries. Check the judge model on the BART host.',
      _ => 'BART could not create a summary. Check the BART server terminal.',
    };
    if (personal &&
        const {401, 403, 404, 502, 503, 504}.contains(response.statusCode)) {
      throw _BartHostUnavailable(message);
    }
    throw FormatException(message);
  }
  final result = jsonDecode(await response.transform(utf8.decoder).join());
  if (result is! Map<String, dynamic>) {
    throw const FormatException(
      'Could not read your audio notes\nPlease try again',
    );
  }
  return result;
}
