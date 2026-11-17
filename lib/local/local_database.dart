// lib/local/local_database.dart
//
// On-device SQLite database used for offline-first storage. Each table
// mirrors its Supabase counterpart plus a `sync_status` column that queues
// local changes for upload once the device is back online.
//
// Add to pubspec.yaml:
//   sqflite: ^2.3.0
//   path: ^1.9.0
//   path_provider: ^2.1.0

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../data/folder_model.dart';
import '../data/notebook_model.dart';
import '../data/notebook_page_model.dart';
import '../data/page_model.dart';
import '../data/quicknote_model.dart';
import '../data/text_document_model.dart';
import '../data/annotation_model.dart';
import '../data/sync_status.dart';
import '../data/capture_history.dart';
import '../services/capture_archive_store.dart';

class LocalDatabase {
  LocalDatabase._()
    : _documents = getApplicationDocumentsDirectory,
      _factory = null;

  /// Opens the production schema with an isolated directory and SQLite driver.
  LocalDatabase.forTesting({
    required Future<Directory> Function() documents,
    required DatabaseFactory factory,
  }) : _documents = documents,
       _factory = factory;
  final Future<Directory> Function() _documents;
  final DatabaseFactory? _factory;

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  static final LocalDatabase instance = LocalDatabase._();

  static const _dbName = 'jm_notes_local.db';
  // v1: folders. v2: pages/page_drafts/annotations.
  // v3: page_drafts split into text_documents and quicknotes.
  // v4: notebooks and notebook_pages.
  // v5: canonical paper template values (`dotted_paper`, `squared_paper`).
  // v6: folder favourites, matching the existing page bookmark flag.
  // v7: account-scoped, rebuildable search text and thumbnail cache.
  // v8: repair missing favourite columns in databases already marked v7.
  // v9: explicitly saved, account-scoped local live transcripts (not synced).
  static const _dbVersion = 10;

  Database? _db;

  /// A consistent, account-scoped snapshot; never export the shared SQLite file.
  Future<Map<String, List<Map<String, Object?>>>> backupSnapshot(
    String userId, {
    bool includeAnnotations = true,
  }) async {
    final db = await _database;
    return db.transaction((txn) async {
      final result = <String, List<Map<String, Object?>>>{};
      for (final table in [
        'folders',
        'pages',
        if (includeAnnotations) 'annotations',
      ]) {
        result[table] = await txn.query(
          table,
          where: 'user_id = ? AND deleted_at IS NULL',
          whereArgs: [userId],
          orderBy: 'id',
        );
      }
      for (final table in ['text_documents', 'quicknotes', 'notebooks']) {
        result[table] = await txn.rawQuery(
          'SELECT child.* FROM $table child INNER JOIN pages p ON p.id = child.page_id '
          'WHERE p.user_id = ? AND p.deleted_at IS NULL ORDER BY child.page_id',
          [userId],
        );
      }
      result['notebook_pages'] = await txn.rawQuery(
        'SELECT child.* FROM notebook_pages child INNER JOIN pages p ON p.id = child.notebook_id '
        'WHERE p.user_id = ? AND p.deleted_at IS NULL AND child.deleted_at IS NULL '
        'ORDER BY child.notebook_id, child.page_number',
        [userId],
      );
      return result;
    });
  }

  Future<Database> get _database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await _documents();
    final path = p.join(dir.path, _dbName);
    return (_factory ?? databaseFactory).openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _dbVersion,
        onCreate: (db, version) async {
          await _createFoldersTable(db);
          await _createPagesTables(db);
          await _createNotebookTables(db);
          await _createSearchCache(db);
          await _createLiveTranscripts(db);
          await _createCaptureHistory(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await _createPagesTables(db);
          } else if (oldVersion < 3) {
            await _migrateV2ToV3(db);
          }
          if (oldVersion < 4) {
            await _createNotebookTables(db);
          }
          if (oldVersion >= 4 && oldVersion < 5) {
            await _migrateV4ToV5(db);
          }
          if (oldVersion < 8) {
            await _migrateFavourites(db);
            await _createSearchCache(db);
          }
          if (oldVersion < 9) await _createLiveTranscripts(db);
          if (oldVersion < 10) await _createCaptureHistory(db);
        },
      ),
    );
  }

  // Keep the v9 schema for upgrade compatibility; never delete existing user data.
  Future<void> _createCaptureHistory(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS capture_history (
      id TEXT PRIMARY KEY, user_id TEXT NOT NULL, page_id TEXT NOT NULL,
      payload TEXT NOT NULL, synced INTEGER NOT NULL DEFAULT 0
    )''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS capture_history_pending ON capture_history(user_id, synced)',
    );
  }

  Future<void> _queueCapture(
    DatabaseExecutor txn,
    CaptureHistory? history,
    String pageId,
  ) async {
    if (history == null) return;
    final owner = await txn.query(
      'pages',
      columns: ['id'],
      where: 'id = ? AND user_id = ? AND deleted_at IS NULL',
      whereArgs: [pageId, history.userId],
    );
    if (history.pageId != pageId || owner.isEmpty) {
      throw StateError('Invalid capture document');
    }
    await txn.insert('capture_history', {
      'id': history.id,
      'user_id': history.userId,
      'page_id': pageId,
      'payload': jsonEncode(history.payload),
      'synced': 0,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  CaptureHistory _captureFromRow(Map<String, Object?> row) => CaptureHistory(
    id: row['id'] as String,
    userId: row['user_id'] as String,
    pageId: row['page_id'] as String,
    payload: jsonDecode(row['payload'] as String) as Map<String, dynamic>,
  );

  Future<CaptureHistory?> getCaptureHistory(String userId, String id) async {
    final rows = await (await _database).query(
      'capture_history',
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, userId],
    );
    return rows.isEmpty ? null : _captureFromRow(rows.single);
  }

  Future<List<CaptureHistory>> pendingCaptureHistory(String userId) async =>
      (await (await _database).query(
        'capture_history',
        where: 'user_id = ? AND synced = 0',
        whereArgs: [userId],
        orderBy: 'rowid',
      )).map(_captureFromRow).toList();

  Future<void> markCaptureHistorySynced(String userId, String id) async {
    await (await _database).update(
      'capture_history',
      {'synced': 1},
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, userId],
    );
  }

  Future<void> _createLiveTranscripts(Database db) => db.execute('''
    CREATE TABLE IF NOT EXISTS live_transcripts (
      id TEXT NOT NULL, user_id TEXT NOT NULL, title TEXT NOT NULL,
      source TEXT NOT NULL, created_at TEXT NOT NULL,
      duration_seconds REAL NOT NULL, language TEXT NOT NULL,
      transcript TEXT NOT NULL, summary TEXT, note_id TEXT,
      PRIMARY KEY (user_id, id)
    )
  ''');

  Future<void> _migrateFavourites(Database db) async {
    for (final table in ['pages', 'folders']) {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      final names = columns.map((column) => column['name']).toSet();
      if (!names.contains('is_favourite')) {
        await db.execute(
          'ALTER TABLE $table ADD COLUMN is_favourite INTEGER NOT NULL DEFAULT 0',
        );
        if (names.contains('is_bookmarked')) {
          // Copy once. Legacy columns may remain locally for older SQLite
          // engines, but only is_favourite is read/written by this app.
          await db.execute(
            'UPDATE $table SET is_favourite = COALESCE(is_bookmarked, 0)',
          );
        }
      }
    }
  }

  Future<void> _createSearchCache(Database db) => db.execute('''
    CREATE TABLE IF NOT EXISTS search_cache (
      user_id TEXT NOT NULL, unit_id TEXT NOT NULL, fingerprint TEXT NOT NULL,
      content TEXT NOT NULL, preview BLOB, complete INTEGER NOT NULL DEFAULT 1,
      PRIMARY KEY(user_id, unit_id)
    )
  ''');

  Future<Uint8List?> readSearchThumbnail(
    String userId,
    String unitId,
    String fingerprint,
  ) async {
    final db = await _database;
    final rows = await db.query(
      'search_cache',
      columns: ['preview'],
      where: 'user_id = ? AND unit_id = ? AND fingerprint = ?',
      whereArgs: [userId, unitId, fingerprint],
      limit: 1,
    );
    return rows.firstOrNull?['preview'] as Uint8List?;
  }

  Future<List<Map<String, Object?>>> readSearchTexts(String userId) async {
    final db = await _database;
    return db.query(
      'search_cache',
      columns: ['unit_id', 'fingerprint', 'content'],
      where: 'user_id = ? AND complete = 1',
      whereArgs: [userId],
    );
  }

  Future<void> writeSearchCache(
    String userId,
    String unitId,
    String fingerprint,
    String content,
    Uint8List? preview, {
    bool complete = true,
  }) async {
    final db = await _database;
    await db.insert('search_cache', {
      'user_id': userId,
      'unit_id': unitId,
      'fingerprint': fingerprint,
      'content': content,
      'preview': preview,
      'complete': complete ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> pruneSearchCache(String userId, Set<String> liveUnits) async {
    final db = await _database;
    final rows = await db.query(
      'search_cache',
      columns: ['unit_id'],
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    final batch = db.batch();
    for (final row in rows) {
      if (!liveUnits.contains(row['unit_id'])) {
        batch.delete(
          'search_cache',
          where: 'user_id = ? AND unit_id = ?',
          whereArgs: [userId, row['unit_id']],
        );
      }
    }
    await batch.commit(noResult: true);
  }

  Future<void> _createFoldersTable(Database db) async {
    await db.execute('''
      CREATE TABLE folders (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        folder_name TEXT NOT NULL,
        is_favourite INTEGER NOT NULL DEFAULT 0,
        icon TEXT,
        color TEXT,
        deleted_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
      )
    ''');
    await db.execute('CREATE INDEX idx_folders_user_id ON folders (user_id)');
  }

  Future<void> _createPagesTables(Database db) async {
    await db.execute('''
      CREATE TABLE pages (
        id TEXT PRIMARY KEY,
        folder_id TEXT,
        user_id TEXT NOT NULL,
        page_type TEXT NOT NULL,
        page_title TEXT,
        language TEXT NOT NULL DEFAULT 'en',
        color TEXT,
        deleted_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        is_favourite INTEGER NOT NULL DEFAULT 0,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
      )
    ''');
    await db.execute('CREATE INDEX idx_pages_folder_id ON pages (folder_id)');
    await db.execute('CREATE INDEX idx_pages_user_id ON pages (user_id)');

    // Subtype ownership is resolved through the parent pages row, matching
    // the Supabase one-to-one tables which use page_id as their primary key.
    await db.execute('''
      CREATE TABLE text_documents (
        page_id TEXT PRIMARY KEY,
        content_delta TEXT NOT NULL DEFAULT '[{"insert":"\\n"}]',
        plain_text TEXT NOT NULL DEFAULT '',
        revision INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
      )
    ''');

    await db.execute('''
      CREATE TABLE quicknotes (
        page_id TEXT PRIMARY KEY,
        content_text TEXT NOT NULL DEFAULT '',
        background_color TEXT,
        is_pinned INTEGER NOT NULL DEFAULT 0,
        revision INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
      )
    ''');

    // deleted_at here is LOCAL-ONLY bookkeeping for offline pending-deletes —
    // the real annotations table has no such column; deletes are hard
    // DELETEs on the remote side (see AnnotationRepository).
    await db.execute('''
      CREATE TABLE annotations (
        id TEXT PRIMARY KEY,
        page_id TEXT NOT NULL,
        structured_note_id TEXT,
        user_id TEXT NOT NULL,
        annotation_type TEXT NOT NULL,
        content TEXT,
        target_range TEXT,
        color_hex TEXT NOT NULL DEFAULT '#FFEB3B',
        deleted_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_annotations_page_id ON annotations (page_id)',
    );
  }

  Future<void> _migrateV2ToV3(Database db) async {
    await db.execute(
      'ALTER TABLE pages ADD COLUMN is_favourite INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute('''
      CREATE TABLE text_documents (
        page_id TEXT PRIMARY KEY,
        content_delta TEXT NOT NULL DEFAULT '[{"insert":"\\n"}]',
        plain_text TEXT NOT NULL DEFAULT '',
        revision INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
      )
    ''');
    await db.execute('''
      CREATE TABLE quicknotes (
        page_id TEXT PRIMARY KEY,
        content_text TEXT NOT NULL DEFAULT '',
        background_color TEXT,
        is_pinned INTEGER NOT NULL DEFAULT 0,
        revision INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
      )
    ''');

    final drafts = await db.rawQuery('''
      SELECT pd.*, p.page_type, p.created_at
      FROM page_drafts pd
      INNER JOIN pages p ON p.id = pd.page_id
    ''');
    for (final row in drafts) {
      final pageId = row['page_id'] as String;
      final content = row['content_text'] as String? ?? '';
      final createdAt = row['created_at'] as String;
      final updatedAt = row['updated_at'] as String;
      final syncStatus = row['sync_status'] as String? ?? 'pendingCreate';

      if (row['page_type'] == PageType.quicknote) {
        await db.insert('quicknotes', {
          'page_id': pageId,
          'content_text': content,
          'created_at': createdAt,
          'updated_at': updatedAt,
          'sync_status': syncStatus,
        });
        continue;
      }
      if (row['page_type'] != PageType.textdoc) continue;

      final delta = _legacyDelta(content);
      await db.insert('text_documents', {
        'page_id': pageId,
        'content_delta': jsonEncode(delta),
        'plain_text': _plainTextFromDelta(delta),
        'created_at': createdAt,
        'updated_at': updatedAt,
        'sync_status': syncStatus,
      });
    }
  }

  List<dynamic> _legacyDelta(String content) {
    try {
      final decoded = jsonDecode(content);
      if (decoded is List) return List<dynamic>.from(decoded);
    } catch (_) {
      // Legacy plain text is wrapped as a valid Quill delta below.
    }
    return <dynamic>[
      <String, dynamic>{
        'insert': content.endsWith('\n') ? content : '$content\n',
      },
    ];
  }

  String _plainTextFromDelta(List<dynamic> delta) {
    final buffer = StringBuffer();
    for (final raw in delta) {
      if (raw is Map && raw['insert'] is String) {
        buffer.write(raw['insert'] as String);
      }
    }
    return buffer.toString();
  }

  Future<void> _createNotebookTables(Database db) async {
    await db.execute('''
      CREATE TABLE notebooks (
        page_id TEXT PRIMARY KEY,
        cover_type TEXT,
        size TEXT,
        default_paper_template TEXT NOT NULL DEFAULT 'blank',
        orientation TEXT NOT NULL DEFAULT 'portrait',
        imported_pdf_path TEXT,
        imported_pdf_page_count INTEGER,
        local_pdf_path TEXT,
        order_sync_pending INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate',
        CHECK (orientation IN ('portrait', 'landscape')),
        CHECK (default_paper_template IN (
          'blank', 'dotted_paper', 'squared_paper',
          'ruled_narrow', 'ruled_wide'
        )),
        CHECK (
          imported_pdf_page_count IS NULL OR imported_pdf_page_count >= 1
        )
      )
    ''');
    await db.execute('''
      CREATE TABLE notebook_pages (
        id TEXT PRIMARY KEY,
        notebook_id TEXT NOT NULL,
        page_number INTEGER NOT NULL,
        background_type TEXT NOT NULL DEFAULT 'paper',
        paper_template TEXT,
        pdf_page_number INTEGER,
        canvas_width REAL NOT NULL DEFAULT 1.0,
        canvas_height REAL NOT NULL DEFAULT 1.0,
        elements TEXT NOT NULL DEFAULT '[]',
        revision INTEGER NOT NULL DEFAULT 1,
        deleted_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate',
        UNIQUE (notebook_id, page_number),
        CHECK (page_number >= 1),
        CHECK (background_type IN ('paper', 'pdf')),
        CHECK (
          (background_type = 'paper' AND pdf_page_number IS NULL)
          OR
          (background_type = 'pdf' AND pdf_page_number IS NOT NULL)
        ),
        CHECK (canvas_width > 0),
        CHECK (canvas_height > 0),
        CHECK (revision >= 1),
        CHECK (
          paper_template IS NULL OR paper_template IN (
            'blank', 'dotted_paper', 'squared_paper',
            'ruled_narrow', 'ruled_wide'
          )
        )
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_notebook_pages_notebook_id '
      'ON notebook_pages (notebook_id)',
    );
  }

  Future<void> _migrateV4ToV5(Database db) async {
    // SQLite cannot replace a CHECK constraint in place. Rebuild both
    // notebook tables so upgraded databases enforce the same canonical
    // values as fresh installs, while normalizing rows created by v4.
    await db.execute('DROP INDEX IF EXISTS idx_notebook_pages_notebook_id');
    await db.execute('ALTER TABLE notebooks RENAME TO notebooks_v4');
    await db.execute('ALTER TABLE notebook_pages RENAME TO notebook_pages_v4');

    await _createNotebookTables(db);

    await db.execute('''
      INSERT INTO notebooks (
        page_id,
        cover_type,
        size,
        default_paper_template,
        orientation,
        imported_pdf_path,
        imported_pdf_page_count,
        local_pdf_path,
        order_sync_pending,
        created_at,
        updated_at,
        sync_status
      )
      SELECT
        page_id,
        cover_type,
        size,
        CASE default_paper_template
          WHEN 'dotted' THEN 'dotted_paper'
          WHEN 'squared' THEN 'squared_paper'
          ELSE default_paper_template
        END,
        orientation,
        imported_pdf_path,
        imported_pdf_page_count,
        local_pdf_path,
        order_sync_pending,
        created_at,
        updated_at,
        sync_status
      FROM notebooks_v4
    ''');

    await db.execute('''
      INSERT INTO notebook_pages (
        id,
        notebook_id,
        page_number,
        background_type,
        paper_template,
        pdf_page_number,
        canvas_width,
        canvas_height,
        elements,
        revision,
        deleted_at,
        created_at,
        updated_at,
        sync_status
      )
      SELECT
        id,
        notebook_id,
        page_number,
        background_type,
        CASE paper_template
          WHEN 'dotted' THEN 'dotted_paper'
          WHEN 'squared' THEN 'squared_paper'
          ELSE paper_template
        END,
        pdf_page_number,
        canvas_width,
        canvas_height,
        elements,
        revision,
        deleted_at,
        created_at,
        updated_at,
        sync_status
      FROM notebook_pages_v4
    ''');

    await db.execute('DROP TABLE notebook_pages_v4');
    await db.execute('DROP TABLE notebooks_v4');
  }

  // ── Folders ───────────────────────────────────────────────────────────

  /// Insert or fully overwrite a folder row (used for both create + edit —
  /// the local table always just reflects the latest known state).
  Future<void> upsertFolder(Folder folder) async {
    final db = await _database;
    await db.insert(
      'folders',
      folder.toLocalMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Physically removes a row. Only called once a delete has either been
  /// confirmed by Supabase, or the folder never made it to Supabase at all.
  Future<void> deleteFolderRow(String id) async {
    final db = await _database;
    await db.delete('folders', where: 'id = ?', whereArgs: [id]);
  }

  /// All non-deleted folders for a user, newest-updated first.
  Future<List<Folder>> getFolders(String userId) async {
    final db = await _database;
    final rows = await db.query(
      'folders',
      where: 'user_id = ? AND deleted_at IS NULL',
      whereArgs: [userId],
      orderBy: 'updated_at DESC',
    );
    return rows.map(Folder.fromLocalMap).toList();
  }

  /// Folders with local changes still waiting to reach Supabase.
  Future<List<Folder>> getPendingFolders(String userId) async {
    final db = await _database;
    final rows = await db.query(
      'folders',
      where: 'user_id = ? AND sync_status != ?',
      whereArgs: [userId, FolderSyncStatus.synced.value],
    );
    return rows.map(Folder.fromLocalMap).toList();
  }

  Future<Folder?> getFolderById(String id) async {
    final db = await _database;
    final rows = await db.query(
      'folders',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Folder.fromLocalMap(rows.first);
  }

  // ── Pages ─────────────────────────────────────────────────────────────

  Future<void> upsertPage(NotePage page) async {
    final db = await _database;
    await db.insert(
      'pages',
      page.toLocalMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Update only modification metadata, atomically. Local saves never wait for
  /// a network sync queue or overwrite a newer title/favourite/parent folder.
  Future<bool> touchPageContent({
    required String pageId,
    required String userId,
    required DateTime modifiedAt,
  }) async {
    final db = await _database;
    final stamp = modifiedAt.toUtc().toIso8601String();
    final count = await db.rawUpdate(
      '''
      UPDATE pages SET updated_at = ?,
        sync_status = CASE WHEN sync_status = ? THEN ? ELSE ? END
      WHERE id = ? AND user_id = ? AND deleted_at IS NULL AND updated_at < ?
    ''',
      [
        stamp,
        SyncStatus.pendingCreate.value,
        SyncStatus.pendingCreate.value,
        SyncStatus.pendingUpdate.value,
        pageId,
        userId,
        stamp,
      ],
    );
    return count > 0;
  }

  Future<void> deletePageRow(String id) async {
    final db = await _database;
    await db.delete('pages', where: 'id = ?', whereArgs: [id]);
  }

  /// Includes Trash and documents hidden by trashed folders. Reconciliation
  /// must not infer deletion from the visible library's filtered contents.
  Future<List<NotePage>> getSyncedPagesForUser(String userId) async =>
      (await (await _database).query(
        'pages',
        where: 'user_id = ? AND sync_status = ?',
        whereArgs: [userId, SyncStatus.synced.value],
      )).map(NotePage.fromLocalMap).toList();

  Future<List<Folder>> getSyncedFoldersForUser(String userId) async =>
      (await (await _database).query(
        'folders',
        where: 'user_id = ? AND sync_status = ?',
        whereArgs: [userId, FolderSyncStatus.synced.value],
      )).map(Folder.fromLocalMap).toList();

  /// Remote favourites are authoritative once the local row has no pending
  /// edits, even when the content modification timestamp has not advanced.
  Future<void> mergeRemotePage(
    NotePage remote, {
    required NotePage? expectedLocal,
    required bool Function() canApply,
  }) async {
    await (await _database).transaction((txn) async {
      final rows = await txn.query(
        'pages',
        where: 'id = ?',
        whereArgs: [remote.id],
      );
      var merged = remote;
      if (rows.isNotEmpty) {
        if (expectedLocal == null ||
            !_matchesSyncSnapshot(rows.single, expectedLocal.toLocalMap())) {
          return;
        }
        final local = NotePage.fromLocalMap(rows.single);
        if (local.userId != remote.userId || local.isPendingSync) return;
        if (!remote.updatedAt.isAfter(local.updatedAt)) {
          merged = local.copyWith(isFavourite: remote.isFavourite);
        }
      } else if (expectedLocal != null) {
        return;
      }
      if (!canApply()) return;
      await txn.insert(
        'pages',
        merged.toLocalMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<void> mergeRemoteFolder(
    Folder remote, {
    required Folder? expectedLocal,
    required bool Function() canApply,
  }) async {
    await (await _database).transaction((txn) async {
      final rows = await txn.query(
        'folders',
        where: 'id = ?',
        whereArgs: [remote.id],
      );
      var merged = remote;
      if (rows.isNotEmpty) {
        if (expectedLocal == null ||
            !_matchesSyncSnapshot(rows.single, expectedLocal.toLocalMap())) {
          return;
        }
        final local = Folder.fromLocalMap(rows.single);
        if (local.userId != remote.userId || local.isPendingSync) return;
        if (!remote.updatedAt.isAfter(local.updatedAt)) {
          merged = local.copyWith(isFavourite: remote.isFavourite);
        }
      } else if (expectedLocal != null) {
        return;
      }
      if (!canApply()) return;
      await txn.insert(
        'folders',
        merged.toLocalMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  bool _matchesSyncSnapshot(
    Map<String, Object?> row,
    Map<String, dynamic> expected,
  ) => expected.entries.every((entry) => row[entry.key] == entry.value);

  /// Called only after an owned remote lookup confirms absence. The parent
  /// snapshot and all pending child/outbox work are checked in one transaction.
  /// Keep local attachment files; reconciliation must not destroy recovery data.
  Future<void> deleteSyncedPageIfUnchanged(
    NotePage expected, {
    required bool Function() canApply,
  }) async {
    if (expected.isPendingSync) return;
    await (await _database).transaction((txn) async {
      final rows = await txn.query(
        'pages',
        where: 'id = ?',
        whereArgs: [expected.id],
      );
      if (rows.isEmpty ||
          !_matchesSyncSnapshot(rows.single, expected.toLocalMap())) {
        return;
      }
      for (final table in [
        'text_documents',
        'quicknotes',
        'notebooks',
        'notebook_pages',
        'annotations',
      ]) {
        final parentKey = table == 'notebook_pages' ? 'notebook_id' : 'page_id';
        final pending = await txn.query(
          table,
          columns: [parentKey],
          where:
              '$parentKey = ? AND (sync_status != ?${table == 'notebooks' ? ' OR order_sync_pending != 0' : ''})',
          whereArgs: [expected.id, SyncStatus.synced.value],
          limit: 1,
        );
        if (pending.isNotEmpty) return;
      }
      final captures = await txn.query(
        'capture_history',
        columns: ['id'],
        where: 'page_id = ? AND synced = 0',
        whereArgs: [expected.id],
        limit: 1,
      );
      if (captures.isNotEmpty || !canApply()) return;
      for (final table in [
        'text_documents',
        'quicknotes',
        'notebooks',
        'notebook_pages',
        'annotations',
        'capture_history',
      ]) {
        await txn.delete(
          table,
          where: '${table == 'notebook_pages' ? 'notebook_id' : 'page_id'} = ?',
          whereArgs: [expected.id],
        );
      }
      await txn.delete(
        'pages',
        where: 'id = ? AND user_id = ?',
        whereArgs: [expected.id, expected.userId],
      );
      if (!canApply()) throw StateError('Document reconciliation paused');
    });
  }

  Future<void> deleteSyncedFolderIfUnchanged(
    Folder expected, {
    required bool Function() canApply,
  }) async {
    if (expected.isPendingSync) return;
    await (await _database).transaction((txn) async {
      final rows = await txn.query(
        'folders',
        where: 'id = ?',
        whereArgs: [expected.id],
      );
      if (rows.isEmpty ||
          !_matchesSyncSnapshot(rows.single, expected.toLocalMap())) {
        return;
      }
      final children = await txn.query(
        'pages',
        columns: ['id'],
        where: 'folder_id = ?',
        whereArgs: [expected.id],
        limit: 1,
      );
      if (children.isNotEmpty || !canApply()) return;
      await txn.delete(
        'folders',
        where: 'id = ? AND user_id = ?',
        whereArgs: [expected.id, expected.userId],
      );
    });
  }

  Future<void> deleteSyncedNotebookPageIfUnchanged(
    NotebookPage expected, {
    required bool Function() canApply,
  }) async {
    if (expected.syncStatus != SyncStatus.synced) return;
    await (await _database).transaction((txn) async {
      final rows = await txn.query(
        'notebook_pages',
        where: 'id = ?',
        whereArgs: [expected.id],
      );
      if (rows.isEmpty ||
          !_matchesSyncSnapshot(rows.single, expected.toLocalMap()) ||
          !canApply()) {
        return;
      }
      await txn.delete(
        'notebook_pages',
        where: 'id = ?',
        whereArgs: [expected.id],
      );
    });
  }

  /// All non-deleted pages in a folder, newest-updated first.
  Future<List<NotePage>> getPagesForFolder(
    String folderId, {
    bool includeDeleted = false,
  }) async {
    final db = await _database;
    final rows = await db.query(
      'pages',
      where:
          includeDeleted
              ? 'folder_id = ?'
              : 'folder_id = ? AND deleted_at IS NULL',
      whereArgs: [folderId],
      orderBy: 'updated_at DESC',
    );
    return rows.map(NotePage.fromLocalMap).toList();
  }

  /// All non-deleted pages for a user across every folder. The
  /// per-folder repository stream is just this, filtered downstream —
  /// mirrors how folders filters everything by user_id in one query.
  Future<List<Folder>> getTrashedFolders(String userId) async {
    final db = await _database;
    final rows = await db.query(
      'folders',
      where: 'user_id = ? AND deleted_at IS NOT NULL',
      whereArgs: [userId],
      orderBy: 'deleted_at DESC',
    );
    return rows.map(Folder.fromLocalMap).toList();
  }

  Future<List<NotePage>> getTrashedPages(String userId) async {
    final db = await _database;
    final rows = await db.rawQuery(
      'SELECT p.* FROM pages p WHERE p.user_id = ? AND p.deleted_at IS NOT NULL '
      'AND NOT EXISTS (SELECT 1 FROM folders f WHERE f.id = p.folder_id AND f.deleted_at IS NOT NULL) ORDER BY p.deleted_at DESC',
      [userId],
    );
    return rows.map(NotePage.fromLocalMap).toList();
  }

  Future<List<NotePage>> getPagesForUser(String userId) async {
    final db = await _database;
    final rows = await db.query(
      'pages',
      where:
          'user_id = ? AND deleted_at IS NULL AND NOT EXISTS (SELECT 1 FROM folders f WHERE f.id = pages.folder_id AND f.deleted_at IS NOT NULL)',
      whereArgs: [userId],
      orderBy: 'updated_at DESC',
    );
    return rows.map(NotePage.fromLocalMap).toList();
  }

  Future<List<NotePage>> getPendingPages(String userId) async {
    final db = await _database;
    final rows = await db.query(
      'pages',
      where: 'user_id = ? AND sync_status != ?',
      whereArgs: [userId, SyncStatus.synced.value],
    );
    return rows.map(NotePage.fromLocalMap).toList();
  }

  Future<NotePage?> getPageById(String id) async {
    final db = await _database;
    final rows = await db.query(
      'pages',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return NotePage.fromLocalMap(rows.first);
  }

  // ── NotePage Drafts ───────────────────────────────────────────────────────

  Future<void> upsertTextDocument(
    TextDocument document, {
    CaptureHistory? capture,
  }) async {
    final db = await _database;
    await db.transaction((txn) async {
      await _queueCapture(txn, capture, document.pageId);
      await txn.insert(
        'text_documents',
        document.toLocalMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<TextDocument?> getTextDocument(String pageId) async {
    final db = await _database;
    final rows = await db.query(
      'text_documents',
      where: 'page_id = ?',
      whereArgs: [pageId],
      limit: 1,
    );
    return rows.isEmpty ? null : TextDocument.fromLocalMap(rows.first);
  }

  Future<List<TextDocument>> getPendingTextDocuments(String userId) async {
    final db = await _database;
    final rows = await db.rawQuery(
      '''
      SELECT td.* FROM text_documents td
      INNER JOIN pages p ON p.id = td.page_id
      WHERE p.user_id = ? AND td.sync_status != ?
    ''',
      [userId, SyncStatus.synced.value],
    );
    return rows.map(TextDocument.fromLocalMap).toList();
  }

  Future<void> upsertQuickNote(QuickNote quickNote) async {
    final db = await _database;
    await db.insert(
      'quicknotes',
      quickNote.toLocalMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<QuickNote?> getQuickNote(String pageId) async {
    final db = await _database;
    final rows = await db.query(
      'quicknotes',
      where: 'page_id = ?',
      whereArgs: [pageId],
      limit: 1,
    );
    return rows.isEmpty ? null : QuickNote.fromLocalMap(rows.first);
  }

  Future<List<QuickNote>> getPendingQuickNotes(String userId) async {
    final db = await _database;
    final rows = await db.rawQuery(
      '''
      SELECT q.* FROM quicknotes q
      INNER JOIN pages p ON p.id = q.page_id
      WHERE p.user_id = ? AND q.sync_status != ?
    ''',
      [userId, SyncStatus.synced.value],
    );
    return rows.map(QuickNote.fromLocalMap).toList();
  }

  // ── Notebooks ─────────────────────────────────────────────────────────

  /// Atomically initialize a canvas once. Existing pages, including offline
  /// deletions, must never be replaced by a second loader or legacy migration.
  Future<void> initializeNotebookCanvas(
    Notebook notebook,
    List<NotebookPage> pages,
  ) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.insert(
        'notebooks',
        notebook.toLocalMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      final existing = await txn.query(
        'notebook_pages',
        columns: ['id'],
        where: 'notebook_id = ?',
        whereArgs: [notebook.pageId],
        limit: 1,
      );
      if (existing.isNotEmpty) return;
      for (final page in pages) {
        await txn.insert('notebook_pages', page.toLocalMap());
      }
    });
  }

  Future<void> upsertNotebook(Notebook notebook) async {
    final db = await _database;
    await db.insert(
      'notebooks',
      notebook.toLocalMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Notebook?> getNotebook(String pageId) async {
    final db = await _database;
    final rows = await db.query(
      'notebooks',
      where: 'page_id = ?',
      whereArgs: [pageId],
      limit: 1,
    );
    return rows.isEmpty ? null : Notebook.fromLocalMap(rows.first);
  }

  Future<List<Notebook>> getPendingNotebooks(String userId) async {
    final db = await _database;
    final rows = await db.rawQuery(
      '''
      SELECT n.* FROM notebooks n
      INNER JOIN pages p ON p.id = n.page_id
      WHERE p.user_id = ? AND n.sync_status != ?
    ''',
      [userId, SyncStatus.synced.value],
    );
    return rows.map(Notebook.fromLocalMap).toList();
  }

  Future<void> upsertNotebookPage(NotebookPage page) async {
    final db = await _database;
    await db.insert(
      'notebook_pages',
      page.toLocalMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// All generated sheets commit together. Deterministic IDs make a save retry
  /// idempotent without overwriting a sheet the user has subsequently edited.
  Future<({List<NotebookPage> pages, bool inserted})> appendOwnedNotebookPages({
    required String notebookId,
    required String userId,
    required List<NotebookPage> pages,
    CaptureHistory? capture,
    String? targetPageId,
  }) async {
    if (pages.isEmpty ||
        pages.length > 60 ||
        pages.any((p) => p.notebookId != notebookId) ||
        pages.map((p) => p.id).toSet().length != pages.length) {
      throw StateError('Invalid generated pages');
    }
    final db = await _database;
    return db.transaction((txn) async {
      final owner = await txn.query(
        'pages',
        where: 'id = ? AND user_id = ? AND deleted_at IS NULL',
        whereArgs: [notebookId, userId],
        limit: 1,
      );
      if (owner.isEmpty) {
        throw StateError('This document is no longer available');
      }
      await _queueCapture(txn, capture, notebookId);
      if (targetPageId != null) {
        final rows = await txn.query(
          'notebook_pages',
          where: 'notebook_id = ?',
          whereArgs: [notebookId],
          orderBy: 'page_number',
        );
        final current = rows.map(NotebookPage.fromLocalMap).toList();
        final target =
            current
                .where(
                  (page) => page.id == targetPageId && page.deletedAt == null,
                )
                .firstOrNull;
        if (target == null) {
          throw StateError('The selected page is no longer available');
        }
        final ids =
            pages
                .expand((page) => page.elements)
                .map((element) => element.id)
                .toSet();
        if (ids.isEmpty) throw StateError('No notes to insert');
        final existingIds =
            current
                .expand((page) => page.elements)
                .map((element) => element.id)
                .toSet();
        if (ids.every(existingIds.contains)) {
          return (
            pages: [
              target,
              ...current.where(
                (page) =>
                    page.id != target.id &&
                    page.deletedAt == null &&
                    page.elements.any((element) => ids.contains(element.id)),
              ),
            ],
            inserted: false,
          );
        }
        if (ids.any(existingIds.contains)) {
          throw StateError('These notes were already partially added');
        }
        final now = DateTime.now().toUtc();
        final saved = <NotebookPage>[];
        final overflow = pages.length - 1;
        if (overflow > 0) {
          final rows = await txn.query(
            'notebooks',
            where: 'page_id = ?',
            whereArgs: [notebookId],
          );
          if (rows.isNotEmpty) {
            final notebook = Notebook.fromLocalMap(rows.single);
            final updated = notebook.copyWith(
              orderSyncPending: true,
              updatedAt: now,
              syncStatus:
                  notebook.syncStatus == SyncStatus.pendingCreate
                      ? SyncStatus.pendingCreate
                      : SyncStatus.pendingUpdate,
            );
            await txn.update(
              'notebooks',
              updated.toLocalMap(),
              where: 'page_id = ?',
              whereArgs: [notebookId],
            );
          }
        }
        // Move highest numbers first to preserve the notebook's unique order.
        for (final page in current.reversed.where(
          (page) => page.pageNumber > target.pageNumber,
        )) {
          if (overflow == 0) break;
          final shifted = page.copyWith(
            pageNumber: page.pageNumber + overflow,
            revision: page.revision + 1,
            updatedAt: now,
            syncStatus:
                page.syncStatus == SyncStatus.synced
                    ? SyncStatus.pendingUpdate
                    : page.syncStatus,
          );
          await txn.update(
            'notebook_pages',
            shifted.toLocalMap(),
            where: 'id = ?',
            whereArgs: [page.id],
          );
          if (shifted.deletedAt == null) saved.add(shifted);
        }
        final updated = target.copyWith(
          elements: [...target.elements, ...pages.first.elements],
          revision: target.revision + 1,
          updatedAt: now,
          syncStatus:
              target.syncStatus == SyncStatus.pendingCreate
                  ? SyncStatus.pendingCreate
                  : SyncStatus.pendingUpdate,
        );
        await txn.update(
          'notebook_pages',
          updated.toLocalMap(),
          where: 'id = ?',
          whereArgs: [target.id],
        );
        final inserted = <NotebookPage>[];
        for (var i = 1; i < pages.length; i++) {
          final page = pages[i].copyWith(pageNumber: target.pageNumber + i);
          await txn.insert('notebook_pages', page.toLocalMap());
          inserted.add(page);
        }
        return (pages: [updated, ...inserted, ...saved], inserted: true);
      }
      final existing = <NotebookPage>[];
      for (final page in pages) {
        final rows = await txn.query(
          'notebook_pages',
          where: 'id = ?',
          whereArgs: [page.id],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final saved = NotebookPage.fromLocalMap(rows.single);
          if (saved.notebookId != notebookId || saved.deletedAt != null) {
            throw StateError('The generated pages are no longer available');
          }
          existing.add(saved);
        }
      }
      if (existing.isNotEmpty) {
        if (existing.length != pages.length) {
          throw StateError('Could not verify all generated pages');
        }
        return (pages: existing, inserted: false);
      }
      final maximum = await txn.rawQuery(
        'SELECT MAX(page_number) AS last_number FROM notebook_pages WHERE notebook_id = ?',
        [notebookId],
      );
      final start = (maximum.single['last_number'] as num?)?.toInt() ?? 0;
      final saved = <NotebookPage>[];
      for (var i = 0; i < pages.length; i++) {
        final page = pages[i].copyWith(pageNumber: start + i + 1);
        await txn.insert('notebook_pages', page.toLocalMap());
        saved.add(page);
      }
      return (pages: saved, inserted: true);
    });
  }

  Future<NotebookPage?> getNotebookPage(String id) async {
    final db = await _database;
    final rows = await db.query(
      'notebook_pages',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : NotebookPage.fromLocalMap(rows.first);
  }

  Future<List<NotebookPage>> getNotebookPages(
    String notebookId, {
    bool includeDeleted = false,
  }) async {
    final db = await _database;
    final rows = await db.query(
      'notebook_pages',
      where:
          includeDeleted
              ? 'notebook_id = ?'
              : 'notebook_id = ? AND deleted_at IS NULL',
      whereArgs: [notebookId],
      orderBy: 'page_number ASC',
    );
    return rows.map(NotebookPage.fromLocalMap).toList();
  }

  Future<List<NotebookPage>> getPendingNotebookPages(String userId) async {
    final db = await _database;
    final rows = await db.rawQuery(
      '''
      SELECT np.* FROM notebook_pages np
      INNER JOIN pages p ON p.id = np.notebook_id
      WHERE p.user_id = ? AND np.sync_status != ?
      ORDER BY np.notebook_id, np.page_number
    ''',
      [userId, SyncStatus.synced.value],
    );
    return rows.map(NotebookPage.fromLocalMap).toList();
  }

  Future<void> replaceNotebookPageOrder(List<NotebookPage> pages) async {
    if (pages.isEmpty) return;
    final db = await _database;
    await db.transaction((txn) async {
      await txn.rawUpdate(
        '''
        UPDATE notebook_pages
        SET page_number = page_number + 1000000
        WHERE notebook_id = ? AND deleted_at IS NULL
      ''',
        [pages.first.notebookId],
      );
      for (final page in pages) {
        await txn.insert(
          'notebook_pages',
          page.toLocalMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> deleteNotebookPageRow(String id) async {
    final db = await _database;
    await db.delete('notebook_pages', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deletePageContentRows(String pageId) async {
    final db = await _database;
    final captures = await db.query(
      'capture_history',
      where: 'page_id = ?',
      whereArgs: [pageId],
    );
    for (final row in captures) {
      await CaptureArchiveStore().remove(
        row['user_id'] as String,
        row['id'] as String,
      );
    }
    await db.transaction((txn) async {
      await txn.delete(
        'capture_history',
        where: 'page_id = ?',
        whereArgs: [pageId],
      );
      await txn.delete(
        'text_documents',
        where: 'page_id = ?',
        whereArgs: [pageId],
      );
      await txn.delete('quicknotes', where: 'page_id = ?', whereArgs: [pageId]);
      await txn.delete(
        'notebook_pages',
        where: 'notebook_id = ?',
        whereArgs: [pageId],
      );
      await txn.delete('notebooks', where: 'page_id = ?', whereArgs: [pageId]);
      await txn.delete(
        'annotations',
        where: 'page_id = ?',
        whereArgs: [pageId],
      );
    });
  }

  // ── Annotations ───────────────────────────────────────────────────────

  Future<void> upsertAnnotation(Annotation annotation) async {
    final db = await _database;
    await db.insert(
      'annotations',
      annotation.toLocalMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteAnnotationRow(String id) async {
    final db = await _database;
    await db.delete('annotations', where: 'id = ?', whereArgs: [id]);
  }

  /// All non-deleted annotations on a page, oldest first (reading order).
  /// `deleted_at` here is the LOCAL-ONLY pending-delete flag — see the
  /// comment on the annotations table in _createPagesTables.
  Future<List<Annotation>> getAnnotationsForPage(String pageId) async {
    final db = await _database;
    final rows = await db.query(
      'annotations',
      where: 'page_id = ? AND deleted_at IS NULL',
      whereArgs: [pageId],
      orderBy: 'created_at ASC',
    );
    return rows.map(Annotation.fromLocalMap).toList();
  }

  /// All non-deleted annotations for a user across every page — the
  /// per-page repository stream is just this, filtered downstream.
  Future<List<Annotation>> getAnnotationsForUser(String userId) async {
    final db = await _database;
    final rows = await db.query(
      'annotations',
      where: 'user_id = ? AND deleted_at IS NULL',
      whereArgs: [userId],
      orderBy: 'created_at ASC',
    );
    return rows.map(Annotation.fromLocalMap).toList();
  }

  /// IDs of annotations that are fully synced (not pending anything).
  /// Used during pull to detect annotations deleted from another device:
  /// since the remote table has no deleted_at, a synced local row whose id
  /// no longer appears in a fresh remote SELECT must have been deleted
  /// remotely, and can be safely removed locally too.
  Future<Set<String>> getSyncedAnnotationIds(String userId) async {
    final db = await _database;
    final rows = await db.query(
      'annotations',
      columns: ['id'],
      where: 'user_id = ? AND sync_status = ?',
      whereArgs: [userId, SyncStatus.synced.value],
    );
    return rows.map((r) => r['id'] as String).toSet();
  }

  Future<List<Annotation>> getPendingAnnotations(String userId) async {
    final db = await _database;
    final rows = await db.query(
      'annotations',
      where: 'user_id = ? AND sync_status != ?',
      whereArgs: [userId, SyncStatus.synced.value],
    );
    return rows.map(Annotation.fromLocalMap).toList();
  }

  Future<Annotation?> getAnnotationById(String id) async {
    final db = await _database;
    final rows = await db.query(
      'annotations',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Annotation.fromLocalMap(rows.first);
  }
}
