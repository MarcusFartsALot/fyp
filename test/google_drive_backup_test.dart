import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/google_drive_backup.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TestAuth extends Fake implements GoTrueClient {
  @override
  User? currentUser = User.fromJson({
    'id': 'owner',
    'aud': 'authenticated',
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'created_at': '2026-09-14T00:00:00Z',
  });
}

class TestClient extends Fake implements SupabaseClient {
  @override
  final GoTrueClient auth = TestAuth();
}

class DriveAdapter implements HttpClientAdapter {
  DriveAdapter(this.handle);
  final Future<ResponseBody> Function(RequestOptions, List<int>) handle;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
    }
    return handle(options, bytes);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonBody(Object body, {int status = 200, String? location}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json'],
        if (location != null) 'location': [location],
      },
    );

void main() {
  late Directory directory;
  late File archive;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('drive-test-');
    archive = File('${directory.path}/backup.zip');
    await archive.writeAsBytes([80, 75, 3, 4, 10]);
  });
  tearDown(() async => directory.delete(recursive: true));

  for (final automatic in [false, true]) {
    test(
      '${automatic ? 'automatic updates latest' : 'manual creates new'} Drive archive with binary payload',
      () async {
        final requests = <RequestOptions>[];
        final dio =
            Dio()
              ..httpClientAdapter = DriveAdapter((request, bytes) async {
                requests.add(request);
                expect(request.headers['Authorization'], 'Bearer fake-token');
                if (request.method == 'GET') {
                  final query = request.queryParameters['q'] as String;
                  expect(query, contains("value='owner'"));
                  return jsonBody({
                    'files': [
                      {
                        'id':
                            query.contains('backupKind')
                                ? 'latest-backup'
                                : 'folder-id',
                      },
                    ],
                  });
                }
                if (request.method == 'PUT') {
                  expect(bytes, [80, 75, 3, 4, 10]);
                  return jsonBody({'id': 'uploaded-file'});
                }
                final metadata = jsonDecode(utf8.decode(bytes));
                expect(metadata['mimeType'], 'application/zip');
                expect(metadata['appProperties']['jmNotesOwner'], 'owner');
                if (automatic) {
                  expect(request.method, 'PATCH');
                  expect(request.path, endsWith('/latest-backup'));
                  expect(metadata.containsKey('parents'), isFalse);
                } else {
                  expect(request.method, 'POST');
                  expect(metadata['parents'], ['folder-id']);
                }
                return jsonBody(
                  {},
                  location:
                      'https://www.googleapis.com/upload/drive/v3/files?upload_id=test',
                );
              });
        final drive = GoogleDriveBackup(TestClient(), dio: dio);
        final id = await drive.upload(
          'owner',
          const DriveAuthorization('fake-token', 'linked@example.com'),
          archive,
          automatic: automatic,
          cancelToken: CancelToken(),
          progress: (_) {},
        );
        expect(id, 'uploaded-file');
        expect(requests.last.method, 'PUT');
        dio.close();
      },
    );
  }

  test(
    'untrusted upload location is rejected before sending the archive',
    () async {
      var requests = 0;
      final dio =
          Dio()
            ..httpClientAdapter = DriveAdapter((request, bytes) async {
              requests++;
              if (request.method == 'GET') {
                return jsonBody({
                  'files': [
                    {'id': 'folder-id'},
                  ],
                });
              }
              return jsonBody({}, location: 'https://untrusted.example/upload');
            });
      final drive = GoogleDriveBackup(TestClient(), dio: dio);
      await expectLater(
        drive.upload(
          'owner',
          const DriveAuthorization('fake-token', 'linked@example.com'),
          archive,
          automatic: false,
          cancelToken: CancelToken(),
          progress: (_) {},
        ),
        throwsA(isA<BackupException>()),
      );
      expect(requests, 2);
      dio.close();
    },
  );

  test(
    'Drive permission failure is surfaced and never treated as success',
    () async {
      final dio =
          Dio()
            ..httpClientAdapter = DriveAdapter(
              (_, __) async => jsonBody({
                'error': {'message': 'API not enabled'},
              }, status: 403),
            );
      final drive = GoogleDriveBackup(TestClient(), dio: dio);
      await expectLater(
        drive.upload(
          'owner',
          const DriveAuthorization('fake-token', 'linked@example.com'),
          archive,
          automatic: false,
          cancelToken: CancelToken(),
          progress: (_) {},
        ),
        throwsA(
          isA<BackupException>().having(
            (e) => e.message,
            'message',
            contains('Drive API'),
          ),
        ),
      );
      dio.close();
    },
  );
}
