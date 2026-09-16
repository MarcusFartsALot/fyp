import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/google_drive_backup.dart';
import 'google_drive_authorization_test.dart' show LinkedAuth, LinkedClient;
import 'google_drive_backup_test.dart' show DriveAdapter, jsonBody;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'folder PDFs create a matching Drive subfolder under the chosen destination',
    () async {
      final dir = await Directory.systemTemp.createTemp('drive-folder-test-');
      var createdFolder = false;
      try {
        final file = File('${dir.path}/test.pdf')
          ..writeAsStringSync('%PDF-test');
        final dio =
            Dio()
              ..httpClientAdapter = DriveAdapter((request, bytes) async {
                if (request.method == 'GET' &&
                    request.path.endsWith('/chosen-folder')) {
                  return jsonBody({
                    'mimeType': 'application/vnd.google-apps.folder',
                    'capabilities': {'canAddChildren': true},
                  });
                }
                if (request.method == 'GET') {
                  expect(
                    request.queryParameters['q'],
                    contains("value='library-folder'"),
                  );
                  return jsonBody({'files': []});
                }
                if (request.method == 'PUT') return jsonBody({'id': 'pdf-id'});
                final metadata = jsonDecode(utf8.decode(bytes));
                if (metadata['mimeType'] ==
                    'application/vnd.google-apps.folder') {
                  expect(metadata['parents'], ['chosen-folder']);
                  expect(metadata['name'], 'Lectures');
                  createdFolder = true;
                  return jsonBody({'id': 'subfolder'});
                }
                expect(createdFolder, isTrue);
                expect(metadata['parents'], ['subfolder']);
                return jsonBody(
                  {},
                  location:
                      'https://www.googleapis.com/upload/drive/v3/files?upload_id=abc',
                );
              });
        await GoogleDriveBackup(LinkedClient(LinkedAuth()), dio: dio).upload(
          'owner',
          const DriveAuthorization('token', 'linked@gmail.com'),
          file,
          automatic: false,
          folderId: 'chosen-folder',
          documentId: 'doc-1',
          libraryFolderId: 'library-folder',
          libraryFolderName: 'Lectures',
          mimeType: 'application/pdf',
          cancelToken: CancelToken(),
          progress: (_) {},
        );
        dio.close();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(
    () => messenger.setMockMethodCallHandler(GoogleDriveBackup.channel, null),
  );

  test(
    'native picker is account-bound and validates writable folder',
    () async {
      messenger.setMockMethodCallHandler(GoogleDriveBackup.channel, (
        call,
      ) async {
        expect(call.method, 'pickFolder');
        expect(call.arguments['email'], 'linked@gmail.com');
        return {'ids': 'folder-1', 'token': 'picker-token'};
      });
      final dio =
          Dio()
            ..httpClientAdapter = DriveAdapter((request, _) async {
              expect(request.headers['Authorization'], 'Bearer picker-token');
              return request.path.endsWith('/about')
                  ? jsonBody({
                    'user': {'emailAddress': 'linked@gmail.com'},
                  })
                  : jsonBody({
                    'id': 'folder-1',
                    'name': 'Studies',
                    'mimeType': 'application/vnd.google-apps.folder',
                    'trashed': false,
                    'capabilities': {'canAddChildren': true},
                  });
            });
      final picked = await GoogleDriveBackup(
        LinkedClient(LinkedAuth()),
        dio: dio,
      ).pickFolder('owner');
      expect(picked?.id, 'folder-1');
      expect(picked?.name, 'Studies');
      dio.close();
    },
  );

  test('cancelled picker returns without touching Drive data', () async {
    messenger.setMockMethodCallHandler(
      GoogleDriveBackup.channel,
      (_) async => null,
    );
    final dio =
        Dio()
          ..httpClientAdapter = DriveAdapter(
            (_, __) async => throw StateError('No request expected'),
          );
    expect(
      await GoogleDriveBackup(
        LinkedClient(LinkedAuth()),
        dio: dio,
      ).pickFolder('owner'),
      isNull,
    );
    dio.close();
  });

  test('picker rejects a different Google account', () async {
    messenger.setMockMethodCallHandler(
      GoogleDriveBackup.channel,
      (_) async => {'ids': 'folder-1', 'token': 'token'},
    );
    final dio =
        Dio()
          ..httpClientAdapter = DriveAdapter(
            (_, __) async => jsonBody({
              'user': {'emailAddress': 'other@gmail.com'},
            }),
          );
    await expectLater(
      GoogleDriveBackup(
        LinkedClient(LinkedAuth()),
        dio: dio,
      ).pickFolder('owner'),
      throwsA(isA<BackupException>()),
    );
    dio.close();
  });

  test(
    'PDF upload uses chosen parent and PDF MIME type; no default folder lookup',
    () async {
      final dir = await Directory.systemTemp.createTemp('drive-pdf-test-');
      try {
        final file = File('${dir.path}/test.pdf')
          ..writeAsStringSync('%PDF-test');
        final dio =
            Dio()
              ..httpClientAdapter = DriveAdapter((request, bytes) async {
                if (request.method == 'GET') {
                  expect(request.path, endsWith('/chosen-folder'));
                  return jsonBody({
                    'mimeType': 'application/vnd.google-apps.folder',
                    'name': 'Studies',
                    'capabilities': {'canAddChildren': true},
                  });
                }
                if (request.method == 'POST') {
                  final data = jsonDecode(utf8.decode(bytes));
                  expect(data['parents'], ['chosen-folder']);
                  expect(data['mimeType'], 'application/pdf');
                  expect(data['name'], 'Lecture.pdf');
                  expect(data['appProperties']['documentId'], 'doc-1');
                  return jsonBody(
                    {},
                    location:
                        'https://www.googleapis.com/upload/drive/v3/files?upload_id=abc',
                  );
                }
                expect(request.headers['Content-Type'], 'application/pdf');
                expect(utf8.decode(bytes), '%PDF-test');
                return jsonBody({'id': 'pdf-id'});
              });
        final id = await GoogleDriveBackup(
          LinkedClient(LinkedAuth()),
          dio: dio,
        ).upload(
          'owner',
          const DriveAuthorization('token', 'linked@gmail.com'),
          file,
          automatic: false,
          folderId: 'chosen-folder',
          documentId: 'doc-1',
          fileName: 'Lecture.pdf',
          mimeType: 'application/pdf',
          cancelToken: CancelToken(),
          progress: (_) {},
        );
        expect(id, 'pdf-id');
        dio.close();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
