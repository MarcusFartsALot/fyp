import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support/fake_auth_client.dart';

void main() {
  test(
    'SDK saves appearance in order, recovers after failure, and binds writes to account',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstReceived = Completer<void>();
      final releaseFirst = Completer<void>();
      final patches = <Map<String, dynamic>>[];
      var failNext = false;
      server.listen((request) async {
        expect(request.method, 'PATCH');
        expect(request.uri.path, '/rest/v1/profiles');
        expect(request.uri.queryParameters['id'], 'eq.original-user');
        expect(request.uri.queryParameters['select'], 'id');
        final patch =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        patches.add(patch);
        if (patches.length == 1) {
          firstReceived.complete();
          await releaseFirst.future;
        }
        request.response.headers.contentType = ContentType.json;
        if (failNext) {
          failNext = false;
          request.response.statusCode = 400;
          request.response.write(
            jsonEncode({'code': 'synthetic', 'message': 'Save failed'}),
          );
        } else {
          request.response.write(jsonEncode({'id': 'original-user'}));
        }
        await request.response.close();
      });
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'synthetic-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(client.dispose);
      await client.auth.setInitialSession(_session('original-user'));
      final service = SupabaseService.withClient(client);
      final first = service.updateProfilePreferences({
        'theme_mode': 'dark',
        'ui_text_scale': 'large',
        'full_name': 'Must not change',
      }, userId: 'original-user');
      await firstReceived.future;
      final second = service.updateProfilePreferences({
        'theme_mode': 'system',
        'ui_text_scale': 'medium',
      }, userId: 'original-user');
      releaseFirst.complete();
      await Future.wait([first, second]);
      expect(patches.map((p) => p['theme_mode']), ['dark', 'system']);
      expect(patches.last['ui_text_scale'], 'medium');
      expect(patches.first.containsKey('full_name'), isFalse);
      expect(patches.last['updated_at'], isA<String>());

      failNext = true;
      await expectLater(
        service.updateProfilePreferences({
          'theme_mode': 'light',
        }, userId: 'original-user'),
        throwsA(isA<PostgrestException>()),
      );
      await service.updateProfilePreferences({
        'theme_mode': 'light',
      }, userId: 'original-user');
      expect(patches.length, 4);

      await client.auth.setInitialSession(_session('another-user'));
      await expectLater(
        service.updateProfilePreferences({
          'theme_mode': 'dark',
        }, userId: 'original-user'),
        throwsStateError,
      );
      expect(patches.length, 4);
    },
  );
}

String _session(String id) {
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'exp': 4102444800, 'sub': id})))
      .replaceAll('=', '');
  return jsonEncode({
    'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.test',
    'refresh_token': 'test-refresh',
    'token_type': 'bearer',
    'expires_in': 3600,
    'user': testUser(id).toJson(),
  });
}
