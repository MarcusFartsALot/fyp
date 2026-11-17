import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/sync_status.dart';
import 'package:jm_notes/local/local_database.dart';
import 'package:jm_notes/services/backup_pdf_export.dart';
import 'package:jm_notes/services/library_backup_archive.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Frozen legacy DDL: production code must no longer create this table.
const _legacyAnnotations = '''CREATE TABLE annotations (
  id TEXT PRIMARY KEY, page_id TEXT NOT NULL, structured_note_id TEXT,
  user_id TEXT NOT NULL, annotation_type TEXT NOT NULL, content TEXT,
  target_range TEXT, color_hex TEXT NOT NULL DEFAULT '#FFEB3B', deleted_at TEXT,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
)''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const owner = 'owner';
  final stamp = DateTime.utc(2026, 1, 1);
  late Directory root;
  late LocalDatabase local;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('jm-migration-');
    local = LocalDatabase.forTesting(
      documents: () async => root,
      factory: databaseFactoryFfi,
    );
  });
  tearDown(() async {
    await local.close();
    await root.delete(recursive: true);
  });

  Future<T> raw<T>(Future<T> Function(Database db) body) async {
    await local.close();
    final db = await databaseFactoryFfi.openDatabase(
      p.join(root.path, 'jm_notes_local.db'),
    );
    try {
      return await body(db);
    } finally {
      await db.close();
    }
  }

  final legacyRows = <Map<String, Object?>>[
    for (var i = 0; i < 3; i++)
      {
        'id': 'legacy-$i',
        'page_id': 'book',
        'structured_note_id': i == 0 ? 'structured-note' : null,
        'user_id': i == 2 ? 'another-account' : owner,
        'annotation_type': ['highlight', 'comment', 'bookmark'][i],
        'content': i == 2 ? null : 'Historical note $i — 中文',
        'target_range': i == 0 ? '{"start":1,"end":5}' : null,
        'color_hex': '#FFEB3B',
        'deleted_at': i == 1 ? stamp.toIso8601String() : null,
        'created_at': stamp.toIso8601String(),
        'updated_at': stamp.toIso8601String(),
        'sync_status': ['pendingCreate', 'pendingDelete', 'synced'][i],
      },
  ];

  Future<void> installLegacyTable(
    Database db,
    List<Map<String, Object?>> rows,
  ) async {
    await db.execute(_legacyAnnotations);
    await db.execute(
      'CREATE INDEX idx_annotations_page_id ON annotations (page_id)',
    );
    for (final row in rows) {
      await db.insert('annotations', row);
    }
  }

  Future<void> seedV10({bool tableExists = true, bool populated = true}) async {
    // v10 shares all active tables with v11; only this legacy table differs.
    await local.getFolders(owner);
    await raw((db) async {
      if (tableExists) {
        await installLegacyTable(db, populated ? legacyRows : []);
      }
      await db.setVersion(10);
    });
  }

  Future<List<File>> recoveryFiles() async {
    final dir = Directory(p.join(root.path, 'jm_notes', 'legacy_data'));
    if (!await dir.exists()) return [];
    return (await dir.list().toList())
        .whereType<File>()
        .where((file) => file.path.endsWith('.json'))
        .toList();
  }

  Future<void> expectRetired() async {
    await local.getFolders(owner);
    await raw((db) async {
      expect(await db.getVersion(), 11);
      expect(
        await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE name IN ('annotations', 'idx_annotations_page_id')",
        ),
        isEmpty,
      );
    });
  }

  Future<NotebookPage> seedCanvas() async {
    await local.upsertFolder(
      Folder(
        id: 'folder',
        userId: owner,
        folderName: 'Study',
        createdAt: stamp,
        updatedAt: stamp,
      ),
    );
    await local.upsertPage(
      NotePage(
        id: 'book',
        userId: owner,
        folderId: 'folder',
        pageType: PageType.notebook,
        createdAt: stamp,
        updatedAt: stamp,
      ),
    );
    await local.upsertNotebook(
      Notebook(pageId: 'book', createdAt: stamp, updatedAt: stamp),
    );
    final sheet = NotebookPage.paper(
      id: 'sheet',
      notebookId: 'book',
      pageNumber: 1,
      paperTemplate: PaperTemplate.blank,
      now: stamp,
    ).copyWith(
      syncStatus: SyncStatus.synced,
      elements: const [
        StrokeElement(
          id: 'highlight',
          tool: NotebookTool.highlighter,
          color: '#FFEB3B',
          width: 12,
          opacity: .4,
          zIndex: 0,
          points: [NotebookPoint(x: .1, y: .2), NotebookPoint(x: .8, y: .2)],
        ),
        TextElement(
          id: 'text',
          x: .1,
          y: .3,
          width: .5,
          height: .1,
          zIndex: 1,
          text: 'Saved ink',
        ),
      ],
    );
    await local.upsertNotebookPage(sheet);
    return sheet;
  }

  test(
    'fresh database saves, reopens, backs up and deletes canvas content without annotations',
    () async {
      final sheet = await seedCanvas();
      await expectRetired();
      expect(
        (await local.getNotebookPage('sheet'))!.toLocalMap(),
        sheet.toLocalMap(),
      );
      final builder = LibraryBackupBuilder(
        snapshot: local.backupSnapshot,
        documents: () async => root,
        temporary: () async => root,
        download: (_) async => throw StateError('No assets expected'),
      );
      final backup = await builder.build(owner);
      final zip = ZipDecoder().decodeBytes(await backup.file.readAsBytes());
      final manifest =
          jsonDecode(utf8.decode(zip.findFile('manifest.json')!.content))
              as Map;
      expect(manifest['tables'], isNot(contains('annotations')));
      expect(
        manifest['tables']['notebook_pages'][0]['elements'],
        sheet.toLocalMap()['elements'],
      );
      final pdfs = await BackupPdfExporter().build(backup);
      expect(pdfs, hasLength(1));
      expect(pdfs.single.documentId, 'book');
      expect(
        utf8.decode((await pdfs.single.file.readAsBytes()).take(4).toList()),
        '%PDF',
      );
      await backup.dispose();
      await local.deletePageContentRows('book');
      await local.deletePageRow('book');
      await local.deleteFolderRow('folder');
      expect(await local.getNotebookPage('sheet'), isNull);
      expect(await local.getNotebook('book'), isNull);
      expect(await local.getPageById('book'), isNull);
      expect(await local.getFolders(owner), isEmpty);
      expect(await recoveryFiles(), isEmpty);
    },
  );

  test(
    'v10 upgrade preserves every historical field and leaves current elements unchanged',
    () async {
      final sheet = await seedCanvas();
      await seedV10();
      await expectRetired();
      final file = (await recoveryFiles()).single;
      final archive = jsonDecode(await file.readAsString()) as Map;
      expect(archive['format'], 'jm-notes-legacy-annotations');
      expect(archive['sourceDatabaseVersion'], 10);
      expect(archive['rows'], legacyRows);
      expect(
        (await local.getNotebookPage('sheet'))!.toLocalMap(),
        sheet.toLocalMap(),
      );
      final backup = await LibraryBackupBuilder(
        snapshot: local.backupSnapshot,
        documents: () async => root,
        temporary: () async => root,
        download: (_) async => throw StateError('No assets expected'),
      ).build(owner);
      final zip = ZipDecoder().decodeBytes(await backup.file.readAsBytes());
      expect(
        zip.files.any((file) => file.name.contains('legacy_data')),
        isFalse,
      );
      expect(backup.tables, isNot(contains('annotations')));
      expect(jsonEncode(backup.tables), isNot(contains('another-account')));
      await backup.dispose();
      // The old pending annotations cannot block current document reconciliation.
      await local.deleteSyncedPageIfUnchanged(
        (await local.getPageById('book'))!,
        canApply: () => true,
      );
      expect(await local.getPageById('book'), isNull);
      expect(await local.getNotebookPage('sheet'), isNull);
      expect(await file.exists(), isTrue);
    },
  );

  for (final exists in [true, false]) {
    test(
      'v10 upgrade handles ${exists ? 'empty' : 'already absent'} annotations without an archive',
      () async {
        await seedV10(tableExists: exists, populated: false);
        await expectRetired();
        expect(await recoveryFiles(), isEmpty);
      },
    );
  }

  test(
    'archive failure rolls back the schema and all rows; reopening retries safely',
    () async {
      await seedV10();
      final blocker = File(p.join(root.path, 'jm_notes', 'legacy_data'));
      await blocker.parent.create(recursive: true);
      await blocker.writeAsString('occupied path');
      await expectLater(
        local.getFolders(owner),
        throwsA(isA<FileSystemException>()),
      );
      await raw((db) async {
        expect(await db.getVersion(), 10);
        expect(await db.query('annotations', orderBy: 'id'), legacyRows);
      });
      await blocker.delete();
      await expectRetired();
      expect(
        jsonDecode(await (await recoveryFiles()).single.readAsString())['rows'],
        legacyRows,
      );
    },
  );

  test(
    'a completed recovery file is reused after an interrupted upgrade',
    () async {
      await seedV10();
      await expectRetired();
      final file = (await recoveryFiles()).single;
      final bytes = await file.readAsBytes();
      // Reproduce a rollback after the archive was written but before commit.
      await seedV10();
      await expectRetired();
      expect(await recoveryFiles(), hasLength(1));
      expect(await file.readAsBytes(), bytes);
    },
  );

  test(
    'a mismatched existing recovery file is never overwritten and blocks removal',
    () async {
      await seedV10();
      await expectRetired();
      final file = (await recoveryFiles()).single;
      await seedV10();
      await file.writeAsString('existing recovery data');
      await expectLater(local.getFolders(owner), throwsA(isA<StateError>()));
      expect(await file.readAsString(), 'existing recovery data');
      await raw((db) async {
        expect(await db.getVersion(), 10);
        expect(await db.query('annotations', orderBy: 'id'), legacyRows);
      });
    },
  );

  test(
    'v2 upgrade still migrates old drafts before retiring historical annotations',
    () async {
      await raw((db) async {
        await db.execute('''CREATE TABLE folders (
        id TEXT PRIMARY KEY, user_id TEXT NOT NULL, folder_name TEXT NOT NULL,
        icon TEXT, color TEXT, deleted_at TEXT, created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL, sync_status TEXT NOT NULL DEFAULT 'synced'
      )''');
        await db.execute('''CREATE TABLE pages (
        id TEXT PRIMARY KEY, folder_id TEXT, user_id TEXT NOT NULL,
        page_type TEXT NOT NULL, page_title TEXT, language TEXT NOT NULL DEFAULT 'en',
        color TEXT, deleted_at TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'synced'
      )''');
        await db.execute('''CREATE TABLE page_drafts (
        page_id TEXT PRIMARY KEY, content_text TEXT, updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL
      )''');
        for (final type in [PageType.textdoc, PageType.quicknote]) {
          final page = NotePage(
            id: type,
            userId: owner,
            pageType: type,
            createdAt: stamp,
            updatedAt: stamp,
          );
          await db.insert('pages', page.toLocalMap()..remove('is_favourite'));
          await db.insert('page_drafts', {
            'page_id': type,
            'content_text': 'Legacy $type',
            'updated_at': stamp.toIso8601String(),
            'sync_status': 'pendingUpdate',
          });
        }
        await installLegacyTable(db, legacyRows);
        await db.setVersion(2);
      });
      await expectRetired();
      expect(
        (await local.getTextDocument(PageType.textdoc))!.plainText,
        'Legacy textdoc\n',
      );
      expect(
        (await local.getQuickNote(PageType.quicknote))!.contentText,
        'Legacy quicknote',
      );
      final archive =
          jsonDecode(await (await recoveryFiles()).single.readAsString())
              as Map;
      expect(archive['sourceDatabaseVersion'], 2);
      expect(archive['rows'], legacyRows);
    },
  );
}
