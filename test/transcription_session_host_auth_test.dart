import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/config/transcription_config.dart';
import 'package:jm_notes/services/audio_transcription_service.dart';
import 'package:jm_notes/services/transcription_session_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const primary = 'https://computer.example.ts.net/';
  const backup = 'https://backup.example.ts.net/';
  var hosts = primary;
  late _Client client;
  late List<Uri> probes;
  late Set<String> offline;
  Future<TranscriptionConfig> create() => HttpOverrides.runZoned(
    () => TranscriptionSessionService(client: client).create(),
    createHttpClient: (_) => _HealthClient(probes, offline),
  );
  setUp(() {
    client = _Client();
    probes = [];
    offline = {};
    hosts = primary;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (message) async {
          final key = utf8.decode(message!.buffer.asUint8List());
          if (key != 'config/ai-notes.json') return null;
          return ByteData.sublistView(
            Uint8List.fromList(
              utf8.encode(jsonEncode({'WHISPER_API_URLS': hosts})),
            ),
          );
        });
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', null);
    rootBundle.evict('config/ai-notes.json');
    debugDefaultTargetPlatformOverride = null;
  });
  test(
    'configured host gets a fresh ticket before WebSocket connection',
    () async {
      final config = await create();
      expect(probes, [Uri.parse('${primary}whisper/health')]);
      expect(client.functions.calls, 1);
      expect(config.url, 'wss://computer.example.ts.net/whisper/ws/transcribe');
      expect(config.headers, {'Authorization': 'Bearer ticket-1'});
    },
  );
  test(
    'each recording obtains a new ticket rather than replaying one',
    () async {
      final first = await create();
      final second = await create();
      expect(client.functions.calls, 2);
      expect(first.token, 'ticket-1');
      expect(second.token, 'ticket-2');
    },
  );
  test('host failover preserves the fresh ticket', () async {
    hosts = '$primary,$backup';
    offline.add(Uri.parse(primary).host);
    final config = await create();
    expect(probes, [
      Uri.parse('${primary}whisper/health'),
      Uri.parse('${backup}whisper/health'),
    ]);
    expect(client.functions.calls, 1);
    expect(config.url, 'wss://backup.example.ts.net/whisper/ws/transcribe');
    expect(config.headers, {'Authorization': 'Bearer ticket-1'});
  });
  test('offline hosts fail without requesting an admission ticket', () async {
    offline.add(Uri.parse(primary).host);
    await expectLater(
      create(),
      throwsA(
        isA<AudioTranscriptionException>().having(
          (e) => e.message,
          'message',
          contains('Whisper is unavailable'),
        ),
      ),
    );
    expect(client.functions.calls, 0);
  });
  test('configured host cannot bypass an expired Supabase login', () async {
    client.functions.failure = const FunctionException(status: 401);
    await expectLater(
      create(),
      throwsA(
        isA<AudioTranscriptionException>().having(
          (e) => e.message,
          'message',
          contains('Sign in again'),
        ),
      ),
    );
    expect(client.functions.calls, 1);
  });
  test(
    'configured host rejects missing or expired admission tickets',
    () async {
      final future = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60;
      for (final data in [
        {
          'url': 'wss://team.example.ts.net/ws/transcribe',
          'expires_at': future,
        },
        {
          'url': 'wss://team.example.ts.net/ws/transcribe',
          'token': '',
          'expires_at': future,
        },
        {
          'url': 'wss://team.example.ts.net/ws/transcribe',
          'token': 'expired',
          'expires_at': 1,
        },
      ]) {
        client.functions.response = data;
        await expectLater(
          create(),
          throwsA(isA<AudioTranscriptionException>()),
        );
      }
    },
  );
  test('account change while getting the ticket rejects the session', () async {
    client.functions.onInvoke = () => client.auth.currentUser = null;
    await expectLater(
      create(),
      throwsA(
        isA<AudioTranscriptionException>().having(
          (e) => e.message,
          'message',
          contains('account changed'),
        ),
      ),
    );
  });
  test(
    'no configured host uses the authenticated backend destination',
    () async {
      hosts = '';
      final config = await create();
      expect(probes, isEmpty);
      expect(client.functions.calls, 1);
      expect(config.url, 'wss://team.example.ts.net/ws/transcribe');
      expect(config.headers, {'Authorization': 'Bearer ticket-1'});
    },
  );
}

class _Auth extends Fake implements GoTrueClient {
  @override
  User? currentUser = User.fromJson({
    'id': 'verified-user',
    'aud': 'authenticated',
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'created_at': '2026-11-19T00:00:00Z',
  });
}

class _TicketFunctions extends Fake implements FunctionsClient {
  int calls = 0;
  Object? failure;
  Map<String, Object?>? response;
  void Function()? onInvoke;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #invoke) return super.noSuchMethod(invocation);
    calls++;
    expect(invocation.positionalArguments, ['transcription-session']);
    expect(invocation.namedArguments[#body], {'purpose': 'transcribe'});
    onInvoke?.call();
    if (failure != null) return Future<FunctionResponse>.error(failure!);
    return Future.value(
      FunctionResponse(
        status: 200,
        data:
            response ??
            {
              'url': 'wss://team.example.ts.net/ws/transcribe',
              'token': 'ticket-$calls',
              'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60,
            },
      ),
    );
  }
}

class _Client extends Fake implements SupabaseClient {
  @override
  final _Auth auth = _Auth();
  @override
  final _TicketFunctions functions = _TicketFunctions();
}

class _HealthClient extends Fake implements HttpClient {
  _HealthClient(this.probes, this.offline);
  final List<Uri> probes;
  final Set<String> offline;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    probes.add(url);
    if (offline.contains(url.host)) throw const SocketException('offline');
    return _HealthRequest();
  }

  @override
  void close({bool force = false}) {}
}

class _HealthRequest extends Fake implements HttpClientRequest {
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => _HealthResponse();
}

class _HealthResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(
    utf8.encode(
      jsonEncode({'model_available': true, 'authentication_configured': true}),
    ),
  ).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
