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

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../data/folder_model.dart';
import '../data/page_model.dart';
import '../data/annotation_model.dart';
import '../data/sync_status.dart';

class LocalDatabase {
  LocalDatabase._();
  static final LocalDatabase instance = LocalDatabase._();

  static const _dbName = 'jm_notes_local.db';
  // v1: folders only. v2: added pages, page_drafts, annotations.
  static const _dbVersion = 2;

  Database? _db;

  Future<Database> get _database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, _dbName);
    return openDatabase(
      path,
      version: _dbVersion,
      onCreate: (db, version) async {
        await _createFoldersTable(db);
        await _createPagesTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createPagesTables(db);
        }
      },
    );
  }

  Future<void> _createFoldersTable(Database db) async {
    await db.execute('''
      CREATE TABLE folders (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        folder_name TEXT NOT NULL,
        icon TEXT,
        color TEXT,
        deleted_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_folders_user_id ON folders (user_id)',
    );
  }

  Future<void> _createPagesTables(Database db) async {
    await db.execute('''
      CREATE TABLE pages (
        id TEXT PRIMARY KEY,
        folder_id TEXT,
        user_id TEXT NOT NULL,
        page_type TEXT NOT NULL,
        page_number INTEGER,
        page_title TEXT,
        language TEXT NOT NULL DEFAULT 'en',
        cover_type TEXT,
        color TEXT,
        size TEXT,
        default_paper_style TEXT,
        paper_template TEXT NOT NULL DEFAULT 'blank',
        deleted_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pendingCreate'
      )
    ''');
    await db.execute('CREATE INDEX idx_pages_folder_id ON pages (folder_id)');
    await db.execute('CREATE INDEX idx_pages_user_id ON pages (user_id)');

    // No user_id column here — matches the real page_drafts schema exactly.
    // Ownership for sync/RLS purposes is resolved via the parent pages row.
    await db.execute('''
      CREATE TABLE page_drafts (
        page_id TEXT PRIMARY KEY,
        content_text TEXT NOT NULL DEFAULT '',
        drawing_data TEXT NOT NULL DEFAULT '[]',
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

  /// Debug-only: every row in the local folders table, regardless of which
  /// user it belongs to or whether it's soft-deleted. Use this to inspect
  /// exactly what's on disk (e.g. to spot rows tagged with a stale/wrong
  /// user_id) — normal app code should always go through [getFolders].
  Future<List<Folder>> getAllFoldersDebug() async {
    final db = await _database;
    final rows = await db.query('folders', orderBy: 'updated_at DESC');
    return rows.map(Folder.fromLocalMap).toList();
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

  Future<void> deletePageRow(String id) async {
    final db = await _database;
    await db.delete('pages', where: 'id = ?', whereArgs: [id]);
  }

  /// All non-deleted pages in a folder, newest-updated first.
  Future<List<NotePage>> getPagesForFolder(String folderId) async {
    final db = await _database;
    final rows = await db.query(
      'pages',
      where: 'folder_id = ? AND deleted_at IS NULL',
      whereArgs: [folderId],
      orderBy: 'updated_at DESC',
    );
    return rows.map(NotePage.fromLocalMap).toList();
  }

  /// All non-deleted pages for a user across every folder. The
  /// per-folder repository stream is just this, filtered downstream —
  /// mirrors how folders filters everything by user_id in one query.
  Future<List<NotePage>> getPagesForUser(String userId) async {
    final db = await _database;
    final rows = await db.query(
      'pages',
      where: 'user_id = ? AND deleted_at IS NULL',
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
    final rows =
    await db.query('pages', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return NotePage.fromLocalMap(rows.first);
  }

  // ── NotePage Drafts ───────────────────────────────────────────────────────

  Future<void> upsertPageDraft(PageDraft draft) async {
    final db = await _database;
    await db.insert(
      'page_drafts',
      draft.toLocalMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deletePageDraftRow(String pageId) async {
    final db = await _database;
    await db.delete('page_drafts', where: 'page_id = ?', whereArgs: [pageId]);
  }

  Future<PageDraft?> getPageDraft(String pageId) async {
    final db = await _database;
    final rows = await db.query(
      'page_drafts',
      where: 'page_id = ?',
      whereArgs: [pageId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PageDraft.fromLocalMap(rows.first);
  }

  /// page_drafts has no user_id column of its own, so pending drafts for a
  /// user are found by joining through the owning pages row.
  Future<List<PageDraft>> getPendingPageDrafts(String userId) async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT pd.* FROM page_drafts pd
      INNER JOIN pages p ON p.id = pd.page_id
      WHERE p.user_id = ? AND pd.sync_status != ?
    ''', [userId, SyncStatus.synced.value]);
    return rows.map(PageDraft.fromLocalMap).toList();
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