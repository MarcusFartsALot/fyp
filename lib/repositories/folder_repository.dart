// lib/repositories/folder_repository.dart
//
// Offline-first CRUD + sync for `public.folders`.
//
// The local SQLite table is the single source of truth for the UI: every
// read, create, edit, and delete goes through it first and is broadcast on
// [watchFolders] immediately — the app works fully offline. Whenever there's
// a network connection the repository also pushes pending changes up to
// Supabase and pulls down anything changed remotely.
//
// Add to pubspec.yaml:
//   uuid: ^4.4.0

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../data/folder_model.dart';
import '../local/local_database.dart';
import '../services/connectivity_service.dart';
import '../services/manual_sync_selection.dart';
import '../services/sync_preference_service.dart';
import '../services/library_file_cleanup.dart';
import '../services/remote_sync_rows.dart';

class FolderRepository {
  static final FolderRepository _instance = FolderRepository._();
  factory FolderRepository() => _instance;
  FolderRepository._() : _local = LocalDatabase.instance;
  @visibleForTesting
  FolderRepository.forTesting({required LocalDatabase local}) : _local = local;

  final LocalDatabase _local;
  final Uuid _uuid = const Uuid();
  SupabaseClient get _remote => Supabase.instance.client;

  final StreamController<List<Folder>> _controller =
      StreamController<List<Folder>>.broadcast();

  /// Emits a human-readable message whenever a push to Supabase fails, so
  /// the UI can show it directly instead of it only existing in debug logs.
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  Future<void>? _syncInFlight;
  final Map<String, Future<void>> _metadataWrites = {};
  Future<void> _writeMetadata(String id, Future<void> Function() action) {
    final previous = _metadataWrites[id] ?? Future<void>.value();
    final next = previous.then((_) => action(), onError: (_) => action());
    _metadataWrites[id] = next;
    void done() {
      if (identical(_metadataWrites[id], next)) _metadataWrites.remove(id);
    }

    next.then((_) => done(), onError: (_) => done());
    return next;
  }

  Stream<List<Folder>> watchFolders() => _controller.stream;

  Stream<String> get syncErrors => _errorController.stream;

  Future<void> _emit(String userId) async {
    _controller.add(await _local.getFolders(userId));
  }

  /// Call once when the folder list first mounts: shows whatever is on disk
  /// immediately. App-wide sync runs independently of library navigation.
  Future<void> loadInitial(String userId) async {
    await _emit(userId);
  }

  // ── Create ──────────────────────────────────────────────────────────────

  /// Folders are always created flat — there is no parent folder parameter
  /// on purpose, matching the schema (`folders` has no `parent_id`).
  Future<Folder> createFolder({
    required String userId,
    required String folderName,
    String? icon,
    String color = '#4F8EF7',
    bool isFavourite = false,
  }) async {
    final now = DateTime.now().toUtc();
    final folder = Folder(
      id: _uuid.v4(),
      userId: userId,
      folderName: folderName.trim(),
      icon: icon,
      color: color,
      isFavourite: isFavourite,
      createdAt: now,
      updatedAt: now,
      syncStatus: FolderSyncStatus.pendingCreate,
    );

    await _local.upsertFolder(folder);
    await _emit(userId);
    unawaited(_pushFolder(folder, userId: userId));
    return folder;
  }

  // ── Edit ────────────────────────────────────────────────────────────────

  Future<void> editFolder(
    Folder folder, {
    String? folderName,
    String? icon,
    String? color,
    bool? isFavourite,
  }) async {
    final current = await _local.getFolderById(folder.id);
    if (current == null ||
        current.userId != folder.userId ||
        current.deletedAt != null) {
      throw StateError('The folder is unavailable for the current user');
    }
    final favouriteOnly =
        isFavourite != null &&
        folderName == null &&
        icon == null &&
        color == null;
    if (favouriteOnly && current.isFavourite == isFavourite) return;
    final updated = current.copyWith(
      folderName: folderName,
      isFavourite: isFavourite,
      icon: icon,
      color: color,
      updatedAt: favouriteOnly ? current.updatedAt : DateTime.now().toUtc(),
      // A folder that hasn't reached the server yet stays "pendingCreate" —
      // it only ever needs a single insert, never an insert then an update.
      syncStatus:
          current.syncStatus == FolderSyncStatus.pendingCreate
              ? FolderSyncStatus.pendingCreate
              : FolderSyncStatus.pendingUpdate,
    );

    await _local.upsertFolder(updated);
    await _emit(folder.userId);
    unawaited(_pushFolder(updated, userId: folder.userId));
  }

  // ── Delete ──────────────────────────────────────────────────────────────

  Future<void> deleteFolder(Folder folder) async {
    final now = DateTime.now().toUtc();
    final deleted = folder.copyWith(
      deletedAt: now,
      updatedAt: now,
      syncStatus:
          folder.syncStatus == FolderSyncStatus.pendingCreate
              ? FolderSyncStatus.pendingCreate
              : FolderSyncStatus.pendingUpdate,
    );
    await _local.upsertFolder(deleted);
    await _emit(folder.userId);
    unawaited(_pushFolder(deleted, userId: folder.userId));
  }

  Future<void> restoreFolder(Folder folder) async {
    final restored = folder.copyWith(
      restoreFromTrash: true,
      updatedAt: DateTime.now().toUtc(),
      syncStatus:
          folder.syncStatus == FolderSyncStatus.pendingCreate
              ? FolderSyncStatus.pendingCreate
              : FolderSyncStatus.pendingUpdate,
    );
    await _local.upsertFolder(restored);
    await _emit(folder.userId);
    unawaited(_pushFolder(restored, userId: folder.userId));
  }

  Future<void> permanentlyDeleteFolder(Folder folder) =>
      _writeMetadata(folder.id, () async {
        final current = await _local.getFolderById(folder.id);
        if (current == null) return;
        if (current.userId != folder.userId || current.deletedAt == null) {
          throw StateError('Move this folder to Trash first');
        }
        if (!await ConnectivityService.instance.checkNow()) {
          throw StateError('Connect to the internet to delete permanently');
        }
        final remotePages = await readAllSyncRows(
          () => _remote
              .from('pages')
              .select('id')
              .eq('folder_id', folder.id)
              .eq('user_id', folder.userId),
          checkAccess: () {
            if (_remote.auth.currentUser?.id != folder.userId) {
              throw StateError('Account changed during folder deletion');
            }
          },
        );
        final pages = await _local.getPagesForFolder(
          folder.id,
          includeDeleted: true,
        );
        final ids = {
          ...remotePages.map((p) => p['id'] as String),
          ...pages.map((p) => p.id),
        };
        for (final id in ids) {
          await deleteDocumentUploads(_remote, folder.userId, id);
        }
        await _remote
            .from('pages')
            .delete()
            .eq('folder_id', folder.id)
            .eq('user_id', folder.userId);
        await _remote
            .from('folders')
            .delete()
            .eq('id', folder.id)
            .eq('user_id', folder.userId);
        for (final page in pages) {
          await _local.deletePageContentRows(page.id);
          await _local.deletePageRow(page.id);
        }
        await _local.deleteFolderRow(folder.id);
        await _emit(folder.userId);
      });

  // ── Sync ────────────────────────────────────────────────────────────────

  /// Pushes every pending local change, then pulls remote changes down.
  /// Safe to call repeatedly — on app start, on reconnect, or pull-to-refresh.
  Future<void> syncAll(
    String userId, {
    bool manual = false,
    ManualSyncSelection? selection,
  }) {
    final inFlight = _syncInFlight;
    if (inFlight != null) return inFlight;

    final sync = _syncAllInternal(
      userId,
      manual: manual,
      selection: selection,
    ).catchError((Object error) {
      debugPrint('[FolderRepository] Background sync deferred: $error');
      if (manual || error is PostgrestException) {
        _errorController.add('Folder sync could not complete');
      }
    });
    _syncInFlight = sync;
    sync.then(
      (_) {
        if (identical(_syncInFlight, sync)) _syncInFlight = null;
      },
      onError: (_, __) {
        if (identical(_syncInFlight, sync)) _syncInFlight = null;
      },
    );
    return sync;
  }

  Future<void> _syncAllInternal(
    String userId, {
    required bool manual,
    ManualSyncSelection? selection,
  }) async {
    if (!SyncPreferenceService.instance.canSync(manual: manual)) return;
    if (!await ConnectivityService.instance.checkNow()) return;

    final pending = (await _local.getPendingFolders(userId))
        .where(
          (folder) =>
              selection == null || selection.includesFolderId(folder.id),
        )
        .toList(growable: false);
    for (final folder in pending) {
      await _pushFolder(folder, userId: userId, silent: true, manual: manual);
    }
    await _pullRemote(userId, selection: selection, manual: manual);
    await _emit(userId);
  }

  Future<void> _pushFolder(
    Folder folder, {
    required String userId,
    bool silent = false,
    bool manual = false,
  }) => _writeMetadata(folder.id, () async {
    final current = await _local.getFolderById(folder.id);
    if (current != null && current.userId == folder.userId) {
      await _pushFolderNow(
        current,
        userId: userId,
        silent: silent,
        manual: manual,
      );
    }
  });

  Future<void> _pushFolderNow(
    Folder folder, {
    required String userId,
    bool silent = false,
    bool manual = false,
  }) async {
    if (!SyncPreferenceService.instance.canSync(manual: manual)) return;
    if (!ConnectivityService.instance.isOnlineNow &&
        !await ConnectivityService.instance.checkNow()) {
      return; // stays pending locally; picked up by the next syncAll()
    }

    try {
      switch (folder.syncStatus) {
        case FolderSyncStatus.pendingCreate:
          await _remote.from('folders').upsert(folder.toSupabaseInsertMap());
          break;
        case FolderSyncStatus.pendingUpdate:
          await _remote
              .from('folders')
              .update(folder.toSupabaseUpdateMap())
              .eq('id', folder.id)
              .eq('user_id', userId)
              .select('id')
              .single();
          break;
        case FolderSyncStatus.pendingDelete:
          await _remote
              .from('folders')
              .update({'deleted_at': folder.deletedAt!.toIso8601String()})
              .eq('id', folder.id)
              .eq('user_id', userId)
              .select('id')
              .single();
          break;
        case FolderSyncStatus.synced:
          return;
      }

      final latest = await _local.getFolderById(folder.id);
      if (latest != null &&
          latest.userId == folder.userId &&
          !latest.updatedAt.isAfter(folder.updatedAt) &&
          mapEquals(
            latest.toSupabaseUpdateMap(),
            folder.toSupabaseUpdateMap(),
          )) {
        await _local.upsertFolder(
          latest.copyWith(syncStatus: FolderSyncStatus.synced),
        );
      }
      if (!silent) await _emit(userId);
    } on PostgrestException catch (e) {
      // Supabase's structured error — this is almost always the useful one.
      // code 42501 / "row-level security policy" -> missing RLS policy.
      // code 23503 -> foreign key violation (e.g. no matching profiles row).
      final message =
          'Sync failed (${e.code}): ${e.message}${e.hint != null ? ' — ${e.hint}' : ''}';
      debugPrint('[FolderRepository] $message');
      _errorController.add(message);
      // Left as pending in local storage — retried on the next syncAll().
    } catch (e) {
      final message = 'Sync failed: $e';
      debugPrint('[FolderRepository] $message');
      if (manual) _errorController.add('Folder sync could not complete');
      // Left as pending in local storage — retried on the next syncAll().
    }
  }

  Future<void> _pullRemote(
    String userId, {
    ManualSyncSelection? selection,
    bool manual = false,
  }) async {
    bool canApply() =>
        _remote.auth.currentUser?.id == userId &&
        SyncPreferenceService.instance.canSync(manual: manual);
    void checkAccess() {
      if (!canApply()) throw StateError('Folder sync paused');
    }

    checkAccess();
    final candidates = await _local.getSyncedFoldersForUser(userId);
    final localById = {for (final folder in candidates) folder.id: folder};
    final rows = await readAllSyncRows(
      () => _remote.from('folders').select().eq('user_id', userId),
      checkAccess: checkAccess,
    );
    final remoteIds = rows.map((row) => row['id'] as String).toSet();

    for (final row in rows) {
      checkAccess();
      final remote = Folder.fromSupabaseMap(row);
      if (remote.userId != userId) throw StateError('Invalid folder owner');
      if (selection != null && !selection.includesFolderId(remote.id)) {
        continue;
      }
      await _local.mergeRemoteFolder(
        remote,
        expectedLocal: localById[remote.id],
        canApply: canApply,
      );
    }

    for (final folder in candidates) {
      if (remoteIds.contains(folder.id) ||
          (selection != null && !selection.includesFolderId(folder.id))) {
        continue;
      }
      checkAccess();
      // Confirm absence individually: a multi-request traversal is not a
      // database snapshot, and rows can appear while it is running.
      final existing =
          await _remote
              .from('folders')
              .select('id')
              .eq('user_id', userId)
              .eq('id', folder.id)
              .maybeSingle();
      checkAccess();
      if (existing != null) continue;
      for (final page in await _local.getPagesForFolder(
        folder.id,
        includeDeleted: true,
      )) {
        if (page.userId != userId ||
            page.isPendingSync ||
            (selection != null && !selection.includesPage(page))) {
          continue;
        }
        checkAccess();
        final existingPage =
            await _remote
                .from('pages')
                .select('id')
                .eq('user_id', userId)
                .eq('id', page.id)
                .maybeSingle();
        checkAccess();
        if (existingPage == null) {
          await _local.deleteSyncedPageIfUnchanged(page, canApply: canApply);
        }
      }
      await _local.deleteSyncedFolderIfUnchanged(folder, canApply: canApply);
    }
  }
}
