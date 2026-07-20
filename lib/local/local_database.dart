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

class LocalDatabase {
  LocalDatabase._();
  static final LocalDatabase instance = LocalDatabase._();

  static const _dbName = 'jm_notes_local.db';
  static const _dbVersion = 1;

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
      },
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
}