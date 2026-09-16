import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/backup_controller.dart';
import 'package:jm_notes/services/google_drive_backup.dart';
import 'package:jm_notes/services/library_backup_archive.dart';
import 'package:jm_notes/services/notebook_asset_uploader.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FakeDrive implements BackupDrive {
  int uploads = 0;
  final List<({String? folder, String mime, String? document})> uploaded = [];
  @override
  Future<DriveDestination?> pickFolder(String userId) async =>
      const DriveDestination(
        'chosen-folder',
        'Study backups',
        'linked@example.com',
      );
  @override
  Future<void> openDrive({
    String? id,
    String? email,
    bool folder = true,
  }) async {}
  Object? failure;
  Completer<DriveAuthorization>? gate;
  @override
  Future<DriveAuthorization> authorize(
    String userId, {
    required bool interactive,
  }) async =>
      gate == null
          ? const DriveAuthorization('token', 'linked@example.com')
          : await gate!.future;
  @override
  Future<String> upload(
    String userId,
    DriveAuthorization authorization,
    File archive, {
    required bool automatic,
    String? folderId,
    String? documentId,
    String? fileName,
    String mimeType = 'application/zip',
    String? libraryFolderId,
    String? libraryFolderName,
    required CancelToken cancelToken,
    required void Function(double) progress,
  }) async {
    uploads++;
    uploaded.add((folder: folderId, mime: mimeType, document: documentId));
    if (failure != null) throw failure!;
    expect(await archive.exists(), isTrue);
    return 'confirmed-file-id';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late LibraryBackupBuilder builder;
  late BackupTables tables;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('jm-backup-test-');
    tables = {
      'pages': [
        {'id': 'doc-1', 'user_id': 'owner', 'page_title': 'My document'},
      ],
      'folders': [],
      'annotations': [],
      'text_documents': [],
      'quicknotes': [],
      'notebooks': [],
      'notebook_pages': [],
    };
    builder = LibraryBackupBuilder(
      snapshot: (userId) async {
        expect(userId, 'owner');
        return tables;
      },
      documents: () async => root,
      temporary: () async => root,
      download: (path) async => utf8.encode('remote image'),
    );
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });

  test(
    'image upload receipts skip unchanged content across app restarts',
    () async {
      final file = File('${root.path}/image.png')
        ..writeAsStringSync('first image');
      var calls = 0;
      Future<void> upload(String path, File file) async {
        calls++;
      }

      await NotebookAssetUploader(
        upload: upload,
      ).ensureUploaded('owner/doc/image.png', file);
      await NotebookAssetUploader(
        upload: upload,
      ).ensureUploaded('owner/doc/image.png', file);
      expect(calls, 1);
      await file.writeAsString('changed image');
      await NotebookAssetUploader(
        upload: upload,
      ).ensureUploaded('owner/doc/image.png', file);
      expect(calls, 2);
    },
  );

  test('failed uploads have no success receipt and retry', () async {
    final file = File('${root.path}/image.png')..writeAsStringSync('image');
    var fail = true, calls = 0;
    final uploader = NotebookAssetUploader(
      upload: (_, __) async {
        calls++;
        if (fail) throw const StorageException('Bucket not found');
      },
    );
    await expectLater(
      uploader.ensureUploaded('owner/doc/image.png', file),
      throwsA(isA<StorageException>()),
    );
    fail = false;
    await uploader.ensureUploaded('owner/doc/image.png', file);
    await uploader.ensureUploaded('owner/doc/image.png', file);
    expect(calls, 2);
  });

  test('concurrent uploads of the same image are coalesced', () async {
    final file = File('${root.path}/image.png')..writeAsStringSync('image');
    var calls = 0;
    final uploader = NotebookAssetUploader(
      upload: (_, __) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      },
    );
    await Future.wait(
      List.generate(
        4,
        (_) => uploader.ensureUploaded('owner/doc/image.png', file),
      ),
    );
    expect(calls, 1);
  });

  test(
    'archive contains own document and assets, excludes another account directory',
    () async {
      final owned = File('${root.path}/jm_notes/notebooks/doc-1/photo.png');
      await owned.parent.create(recursive: true);
      await owned.writeAsString('my image');
      final other = File(
        '${root.path}/jm_notes/notebooks/other-document/private.png',
      );
      await other.parent.create(recursive: true);
      await other.writeAsString('another account');
      tables['notebook_pages'] = [
        {
          'id': 'sheet-1',
          'notebook_id': 'doc-1',
          'elements': jsonEncode([
            {
              'storagePath': 'owner/doc-1/images/photo.png',
              'localPath': owned.path,
            },
          ]),
        },
      ];
      final backup = await builder.build('owner');
      final archive = ZipDecoder().decodeBytes(await backup.file.readAsBytes());
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content),
      );
      expect(manifest['tables']['pages'][0]['page_title'], 'My document');
      expect(
        manifest['assetPaths']['owner/doc-1/images/photo.png'],
        contains('photo.png'),
      );
      expect(
        archive.files.any((f) => f.name.contains('other-document')),
        isFalse,
      );
      expect(archive.files.any((f) => f.name.endsWith('photo.png')), isTrue);
      final again = await builder.build('owner');
      expect(again.fingerprint, backup.fingerprint);
      await again.dispose();
      await backup.dispose();
    },
  );

  test(
    'archive downloads cloud-only images and rejects other owner paths',
    () async {
      tables['notebook_pages'] = [
        {
          'notebook_id': 'doc-1',
          'elements': jsonEncode([
            {'storagePath': 'owner/doc-1/images/remote.png'},
          ]),
        },
      ];
      final backup = await builder.build('owner');
      final archive = ZipDecoder().decodeBytes(await backup.file.readAsBytes());
      expect(archive.files.where((f) => f.name.endsWith('.png')), hasLength(1));
      await backup.dispose();
      tables['notebook_pages'] = [
        {
          'notebook_id': 'doc-1',
          'elements': jsonEncode([
            {'storagePath': 'someone-else/doc-1/images/remote.png'},
          ]),
        },
      ];
      await expectLater(
        builder.build('owner'),
        throwsA(isA<BackupException>()),
      );
    },
  );

  test(
    'backup marks success only after upload and automatically skips unchanged archive',
    () async {
      final drive = FakeDrive();
      final controller = BackupController(
        userId: 'owner',
        drive: drive,
        builder: builder,
        isCurrentUser: () => true,
        isOnline: () async => true,
      );
      await controller.initialize();
      await controller.backup(interactive: true);
      expect(controller.lastFileId, 'confirmed-file-id');
      expect(controller.lastBackup, isNotNull);
      controller.automatic = true;
      await controller.backup(interactive: false);
      expect(
        drive.uploads,
        2,
      ); // Automatic backup creates its own managed copy.
      await controller.backup(interactive: false);
      expect(drive.uploads, 2);
      tables['pages']![0]['page_title'] = 'Changed';
      await controller.backup(interactive: false);
      expect(drive.uploads, 3);
      controller.dispose();
    },
  );

  test(
    'failed Drive upload preserves previous successful backup timestamp',
    () async {
      final drive = FakeDrive();
      final controller = BackupController(
        userId: 'owner',
        drive: drive,
        builder: builder,
        isCurrentUser: () => true,
        isOnline: () async => true,
      );
      await controller.initialize();
      await controller.backup(interactive: true);
      final previous = controller.lastBackup;
      drive.failure = const BackupException('Upload failed');
      await controller.backup(interactive: true);
      expect(controller.lastBackup, previous);
      expect(controller.error, 'Upload failed');
      controller.dispose();
    },
  );

  test('account switch during authorization stops the upload', () async {
    final drive = FakeDrive()..gate = Completer<DriveAuthorization>();
    var current = true;
    final controller = BackupController(
      userId: 'owner',
      drive: drive,
      builder: builder,
      isCurrentUser: () => current,
      isOnline: () async => true,
    );
    await controller.initialize();
    final work = controller.backup(interactive: true);
    await Future<void>.delayed(Duration.zero);
    current = false;
    drive.gate!.complete(
      const DriveAuthorization('token', 'linked@example.com'),
    );
    await work;
    expect(drive.uploads, 0);
    expect(controller.lastBackup, isNull);
    controller.dispose();
  });

  test('offline backup does not upload or mark success', () async {
    final drive = FakeDrive();
    final controller = BackupController(
      userId: 'owner',
      drive: drive,
      builder: builder,
      isCurrentUser: () => true,
      isOnline: () async => false,
    );
    await controller.initialize();
    await controller.backup(interactive: true);
    expect(drive.uploads, 0);
    expect(controller.lastBackup, isNull);
    expect(controller.error, contains('offline'));
    controller.dispose();
  });

  test('automatic backup preference belongs only to its app account', () async {
    final controller = BackupController(
      userId: 'owner',
      drive: FakeDrive(),
      builder: builder,
      isCurrentUser: () => true,
      isOnline: () async => false,
    );
    await controller.initialize();
    await controller.setAutomatic(true);
    while (controller.busy) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(controller.automatic, isTrue);
    controller.dispose();
    final restored = BackupController(
      userId: 'owner',
      drive: FakeDrive(),
      builder: builder,
      isCurrentUser: () => true,
      isOnline: () async => false,
    );
    await restored.initialize();
    expect(restored.automatic, isTrue);
    restored.dispose();
    final other = BackupController(
      userId: 'other',
      drive: FakeDrive(),
      builder: builder,
      isCurrentUser: () => true,
      isOnline: () async => false,
    );
    await other.initialize();
    expect(other.automatic, isFalse);
    expect(other.email, isNull);
    other.dispose();
  });

  test(
    'missing TextDoc media fails instead of producing an incomplete backup',
    () async {
      tables['text_documents'] = [
        {
          'page_id': 'doc-1',
          'content_delta': jsonEncode([
            {
              'insert': {'image': '${root.path}/missing.png'},
            },
          ]),
        },
      ];
      await expectLater(
        builder.build('owner'),
        throwsA(isA<BackupException>()),
      );
    },
  );

  test('unchanged automatic snapshot skips ZIP compression', () async {
    final first = await builder.build('owner');
    final second = await builder.build(
      'owner',
      unchangedFingerprint: first.fingerprint,
    );
    expect(await second.file.exists(), isFalse);
    await first.dispose();
    await second.dispose();
  });

  test(
    'Drive identity matching uses the linked Google subject, not app email',
    () {
      final user =
          User.fromJson({
            'id': 'owner',
            'aud': 'authenticated',
            'email': 'app@example.com',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'created_at': '2026-09-14T00:00:00Z',
            'identities': [
              {
                'id': 'google-sub',
                'identity_id': 'identity-id',
                'user_id': 'owner',
                'provider': 'google',
                'created_at': '2026-09-14T00:00:00Z',
                'identity_data': {
                  'sub': 'google-sub',
                  'email': 'linked@example.com',
                },
              },
            ],
          })!;
      expect(GoogleDriveBackup.identityMatches(user, 'google-sub'), isTrue);
      expect(GoogleDriveBackup.identityMatches(user, 'different-sub'), isFalse);
    },
  );
}
