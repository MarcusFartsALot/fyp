import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/backup_selection.dart';
import 'package:jm_notes/services/backup_controller.dart';
import 'package:jm_notes/services/library_backup_archive.dart';
import 'package:jm_notes/services/backup_pdf_export.dart';
import 'package:jm_notes/services/google_drive_backup.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'backup_services_test.dart' show FakeDrive;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tables = <String, List<Map<String, Object?>>>{
    'folders': [
      {'id': 'f1', 'user_id': 'owner', 'folder_name': 'Study'},
      {'id': 'trash', 'user_id': 'owner', 'deleted_at': 'yesterday'},
      {'id': 'other', 'user_id': 'someone'},
    ],
    'pages': [
      {
        'id': 'p1',
        'user_id': 'owner',
        'folder_id': 'f1',
        'page_type': 'textdoc',
        'page_title': 'Lecture',
      },
      {
        'id': 'p2',
        'user_id': 'owner',
        'page_type': 'textdoc',
        'page_title': 'Personal',
      },
      {'id': 'p3', 'user_id': 'owner', 'folder_id': 'trash'},
      {'id': 'p4', 'user_id': 'someone'},
      {'id': 'p5', 'user_id': 'owner', 'deleted_at': 'yesterday'},
    ],
    'text_documents': [
      {
        'page_id': 'p1',
        'content_delta': jsonEncode([
          {'insert': 'Lecture content\n'},
        ]),
      },
      {
        'page_id': 'p2',
        'content_delta': jsonEncode([
          {'insert': 'Personal content\n'},
        ]),
      },
      {'page_id': 'p3', 'content_delta': '[]'},
    ],
    'notebook_pages': [
      {'id': 'sheet-2', 'notebook_id': 'p2'},
      {'id': 'sheet-4', 'notebook_id': 'p4'},
    ],
  };
  test(
    'selection keeps parent metadata and excludes unselected content, Trash and other accounts',
    () {
      final one = const BackupSelection(
        all: false,
        pageIds: {'p1'},
      ).filter(tables, 'owner');
      expect(one['pages']!.map((r) => r['id']), ['p1']);
      expect(one['folders']!.map((r) => r['id']), ['f1']);
      expect(one['text_documents']!.map((r) => r['page_id']), ['p1']);
      expect(one['notebook_pages'], isEmpty);
      expect(one, isNot(contains('annotations')));
      final all = const BackupSelection().filter(tables, 'owner');
      expect(all['pages']!.map((r) => r['id']), ['p1', 'p2']);
      expect(all['folders'], hasLength(1));
      expect(all['notebook_pages']!.map((r) => r['id']), ['sheet-2']);
      const folder = BackupSelection(all: false, folderIds: {'f1'});
      expect(BackupSelection.decode(folder.encode()).folderIds, {'f1'});
      expect(folder.filter(tables, 'owner')['pages'], hasLength(1));
    },
  );

  late Directory temp;
  late LibraryBackupBuilder builder;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('selected-drive-test-');
    builder = LibraryBackupBuilder(
      snapshot: (_) async => tables,
      temporary: () async => temp,
      documents: () async => temp,
      download: (_) async => [],
    );
  });
  tearDown(() async => temp.delete(recursive: true));

  test('empty or removed selection never produces an archive', () async {
    await expectLater(
      builder.build('owner', selection: const BackupSelection(all: false)),
      throwsA(isA<BackupException>()),
    );
    await expectLater(
      builder.build(
        'owner',
        selection: const BackupSelection(all: false, pageIds: {'missing'}),
      ),
      throwsA(isA<BackupException>()),
    );
  });

  test('selected TextDoc renders a real PDF from the staged backup', () async {
    final archive = await builder.build(
      'owner',
      selection: const BackupSelection(all: false, pageIds: {'p1'}),
    );
    final pdfs = await BackupPdfExporter().build(archive);
    expect(pdfs, hasLength(1));
    expect(pdfs.single.name, 'Lecture.pdf');
    expect(
      utf8.decode((await pdfs.single.file.readAsBytes()).take(4).toList()),
      '%PDF',
    );
    expect(archive.documentCount, 1);
    await archive.dispose();
  });

  for (final format in BackupFormat.values) {
    test(
      'controller uploads $format to chosen folder and persists account configuration',
      () async {
        final drive = FakeDrive();
        final c = BackupController(
          userId: 'owner',
          drive: drive,
          builder: builder,
          isCurrentUser: () => true,
          isOnline: () async => true,
        );
        await c.initialize();
        await c.configure(
          items: const BackupSelection(all: false, pageIds: {'p1'}),
          fileFormat: format,
        );
        await c.chooseDestination();
        await c.backup(interactive: true);
        expect(c.error, isNull);
        expect(drive.uploaded.map((r) => r.mime), switch (format) {
          BackupFormat.archive => ['application/zip'],
          BackupFormat.pdf => ['application/pdf'],
          BackupFormat.both => ['application/zip', 'application/pdf'],
        });
        expect(
          drive.uploaded.every((r) => r.folder == 'chosen-folder'),
          isTrue,
        );
        final restored = BackupController(
          userId: 'owner',
          drive: drive,
          builder: builder,
          isCurrentUser: () => true,
          isOnline: () async => true,
        );
        await restored.initialize();
        expect(restored.selection.pageIds, {'p1'});
        expect(restored.format, format);
        expect(restored.destination?.id, 'chosen-folder');
        final other = BackupController(
          userId: 'other',
          drive: drive,
          builder: builder,
          isCurrentUser: () => true,
          isOnline: () async => true,
        );
        await other.initialize();
        expect(other.destination, isNull);
        expect(other.selection.all, isTrue);
        c.dispose();
        restored.dispose();
        other.dispose();
      },
    );
  }
}
