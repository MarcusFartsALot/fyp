import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/capture_history.dart';
import 'package:jm_notes/repositories/capture_history_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'audio upload matches live columns and retry restores the same object',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jm-remote-capture-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = await File(
        '${directory.path}/clip.m4a',
      ).writeAsBytes([1, 2, 3]);
      final history = CaptureHistory(
        id: 'session',
        userId: 'owner',
        pageId: 'page',
        payload: {
          'raw_ai_output': 'Study notes',
          'rich_text_content': [
            {'insert': 'Study notes\n'},
          ],
          'sources': [
            {
              'id': 'audio',
              'kind': 'audio',
              'storage_path': 'owner/page/session/clip.m4a',
              'local_path': file.path,
              'mime_type': 'audio/mp4',
              'file_size_bytes': 3,
              'duration_seconds': 12,
              'text': 'Local transcript',
            },
          ],
        },
      );
      final path = history.sources.single['storage_path'];
      final requests = <String>[];
      var objectExists = false;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final route = request.uri.path;
        requests.add('${request.method} $route');
        request.response.headers.contentType = ContentType.json;
        if (route.startsWith('/storage/v1/')) {
          expect(route, '/storage/v1/object/audio-captures/$path');
          expect(request.headers.value('x-upsert'), 'true');
          await request.drain<void>();
          objectExists = true;
          request.response.write(jsonEncode({'Key': 'audio-captures/$path'}));
        } else if (request.method == 'GET') {
          expect(route, '/rest/v1/audio_captures');
          expect(request.uri.queryParameters['id'], 'eq.audio');
          request.response.write('[]');
        } else {
          final data =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          if (route.endsWith('/audio_captures')) {
            expect(objectExists, isTrue);
            expect(data['storage_path'], path);
            expect(data['duration_seconds'], 12);
            expect(data.keys, isNot(contains('transcript_text')));
            expect(data.keys, isNot(contains('whisper_model')));
          }
          if (route.endsWith('/commit_capture_note')) {
            request.response.write(jsonEncode(history.id));
          }
        }
        await request.response.close();
      });
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'synthetic-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(client.dispose);
      final uploader = SupabaseCaptureHistoryRemote(client);
      await uploader.save(history, () {});
      objectExists = false;
      await uploader.save(history, () {});
      expect(objectExists, isTrue);
      final upload = [
        'POST /rest/v1/capture_sessions',
        'GET /rest/v1/audio_captures',
        'POST /storage/v1/object/audio-captures/$path',
        'POST /rest/v1/audio_captures',
        'POST /rest/v1/rpc/commit_capture_note',
      ];
      expect(requests, [...upload, ...upload]);
    },
  );
}
