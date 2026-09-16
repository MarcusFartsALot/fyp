import 'dart:io';
import 'dart:isolate';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/library_backup_archive.dart';
import 'package:jm_notes/services/backup_controller.dart';
import 'package:jm_notes/services/backup_pdf_export.dart';
import 'package:jm_notes/services/backup_selection.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'backup_services_test.dart' show FakeDrive;

class FailingPdfExporter extends BackupPdfExporter {
  @override
  Future<List<BackupPdf>> build(LibraryBackupArchive archive) async =>
      throw StateError('private document contents must not be shown');
}

class NativeDownloadClient {
  final port = ReceivePort();
  Future<List<int>> download(String _) async {
    port.sendPort.send('used');
    return [1];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'PDF failure reports its stage without exposing document data or uploading',
    () async {
      SharedPreferences.setMockInitialValues({});
      final root = await Directory.systemTemp.createTemp('backup-error-test-');
      final drive = FakeDrive();
      final controller = BackupController(
        userId: 'owner',
        drive: drive,
        builder: LibraryBackupBuilder(
          snapshot:
              (_) async => {
                'pages': [
                  {'id': 'doc', 'user_id': 'owner'},
                ],
              },
          documents: () async => root,
          temporary: () async => root,
          download: (_) async => [],
        ),
        pdfExporter: FailingPdfExporter(),
        isCurrentUser: () => true,
        isOnline: () async => true,
      );
      try {
        await controller.initialize();
        await controller.configure(fileFormat: BackupFormat.both);
        await controller.backup(interactive: true);
        expect(controller.error, contains('creating pdfs'));
        expect(controller.error, contains('StateError'));
        expect(controller.error, isNot(contains('private document contents')));
        expect(controller.lastBackup, isNull);
        expect(drive.uploads, 0);
        expect(controller.busy, isFalse);
      } finally {
        controller.dispose();
        await root.delete(recursive: true);
      }
    },
  );

  test(
    'missing Supabase bucket is identified during attachment preparation',
    () async {
      SharedPreferences.setMockInitialValues({});
      final root = await Directory.systemTemp.createTemp(
        'backup-storage-test-',
      );
      final drive = FakeDrive();
      final controller = BackupController(
        userId: 'owner',
        drive: drive,
        builder: LibraryBackupBuilder(
          snapshot:
              (_) async => {
                'pages': [
                  {'id': 'doc', 'user_id': 'owner'},
                ],
                'notebook_pages': [
                  {
                    'notebook_id': 'doc',
                    'elements': '[{"storagePath":"owner/doc/image.png"}]',
                  },
                ],
              },
          documents: () async => root,
          temporary: () async => root,
          download:
              (_) async =>
                  throw const StorageException(
                    'Bucket not found',
                    statusCode: '404',
                  ),
        ),
        isCurrentUser: () => true,
        isOnline: () async => true,
      );
      try {
        await controller.initialize();
        await controller.backup(interactive: true);
        expect(
          controller.error,
          contains('Supabase storage bucket is missing'),
        );
        expect(controller.lastBackup, isNull);
        expect(drive.uploads, 0);
      } finally {
        controller.dispose();
        await root.delete(recursive: true);
      }
    },
  );

  test(
    'archive worker does not capture a native-backed download client',
    () async {
      final client = NativeDownloadClient();
      final root = await Directory.systemTemp.createTemp(
        'backup-isolate-test-',
      );
      try {
        final builder = LibraryBackupBuilder(
          snapshot:
              (_) async => {
                'pages': [
                  {'id': 'doc', 'user_id': 'owner'},
                ],
              },
          documents: () async => root,
          temporary: () async => root,
          download: client.download,
        );
        final archive = await builder.build('owner');
        expect(await archive.file.exists(), isTrue);
        await archive.dispose();
      } finally {
        client.port.close();
        await root.delete(recursive: true);
      }
    },
  );
}
