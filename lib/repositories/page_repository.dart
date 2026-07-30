// lib/repositories/page_repository.dart
//
// Offline-first CRUD + sync for `public.pages` and `public.page_drafts`.
//
// Mirrors FolderRepository's pattern exactly: local SQLite first, broadcast
// immediately, push in the background when online. The one wrinkle is
// ordering — page_drafts.page_id is a foreign key into pages, so a draft
// can only be pushed after its page has actually reached the server.

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../data/page_model.dart';
import '../data/sync_status.dart';
import '../local/local_database.dart';
import '../services/connectivity_service.dart';

class PageRepository {
  static final PageRepository _instance = PageRepository._();
  factory PageRepository() => _instance;
  PageRepository._();

  final LocalDatabase _local = LocalDatabase.instance;
  final Uuid _uuid = const Uuid();
  SupabaseClient get _remote => Supabase.instance.client;

  final StreamController<List<NotePage>> _controller =
  StreamController<List<NotePage>>.broadcast();

  final StreamController<String> _errorController =
  StreamController<String>.broadcast();

  /// Broadcasts every page the current user has, across all folders.
  /// Folder-scoped screens filter this downstream by folder_id — same
  /// pattern as FolderRepository broadcasting all folders and filtering by
  /// user_id in the provider.
  Stream<List<NotePage>> watchPages() => _controller.stream;

  Stream<String> get syncErrors => _errorController.stream;

  Future<void> _emit(String userId) async {
    _controller.add(await _local.getPagesForUser(userId));
  }

  Future<void> loadInitial(String userId) async {
    await _emit(userId);
    unawaited(syncAll(userId));
  }

  // ── Create ──────────────────────────────────────────────────────────────

  /// Creates a page and its (initially empty) draft together. A page can be
  /// created in a folder or directly on the home screen.
  Future<NotePage> createPage({
    required String userId,
    String? folderId,
    required String pageType,
    String? pageTitle,
  }) async {
    final now = DateTime.now().toUtc();
    final page = NotePage(
      id: _uuid.v4(),
      folderId: folderId,
      userId: userId,
      pageType: pageType,
      pageTitle: pageTitle,
      createdAt: now,
      updatedAt: now,
      syncStatus: SyncStatus.pendingCreate,
    );
    final draft = PageDraft.empty(page.id, now);

    await _local.upsertPage(page);
    await _local.upsertPageDraft(draft);
    await _emit(userId);
    unawaited(_pushPageThenDraft(page, draft, userId: userId));
    return page;
  }

  // ── Edit (page metadata — title, color, etc.) ────────────────────────────

  Future<void> editPage(
      NotePage page, {
        String? pageTitle,
        String? color,
        String? coverType,
      }) async {
    final updated = page.copyWith(
      pageTitle: pageTitle,
      color: color,
      coverType: coverType,
      updatedAt: DateTime.now().toUtc(),
      syncStatus: page.syncStatus == SyncStatus.pendingCreate
          ? SyncStatus.pendingCreate
          : SyncStatus.pendingUpdate,
    );
    await _local.upsertPage(updated);
    await _emit(page.userId);
    unawaited(_pushPage(updated, userId: page.userId));
  }

  // ── Draft content (the actual body text) ─────────────────────────────────

  /// Loads the page's draft — should always exist since it's created
  /// alongside the page, but falls back to a fresh empty one defensively.
  Future<PageDraft> getOrCreateDraft(String pageId) async {
    final existing = await _local.getPageDraft(pageId);
    if (existing != null) return existing;
    final fresh = PageDraft.empty(pageId, DateTime.now().toUtc());
    await _local.upsertPageDraft(fresh);
    return fresh;
  }

  /// Saves edited content locally and pushes it. Call this debounced from
  /// the editor (e.g. 500ms after the user stops typing) rather than on
  /// every keystroke.
  Future<void> updateDraftContent({
    required String pageId,
    required String userId,
    required String contentText,
  }) async {
    final current = await getOrCreateDraft(pageId);
    final updated = current.copyWith(
      contentText: contentText,
      updatedAt: DateTime.now().toUtc(),
      syncStatus: current.syncStatus == SyncStatus.pendingCreate
          ? SyncStatus.pendingCreate
          : SyncStatus.pendingUpdate,
    );
    await _local.upsertPageDraft(updated);
    unawaited(_pushDraftIfPageReady(updated, userId: userId));
  }

  // ── Delete ──────────────────────────────────────────────────────────────

  Future<void> deletePage(NotePage page) async {
    if (page.syncStatus == SyncStatus.pendingCreate) {
      // Never existed on the server — just drop it (and its draft) locally.
      await _local.deletePageRow(page.id);
      await _local.deletePageDraftRow(page.id);
      await _emit(page.userId);
      return;
    }

    final now = DateTime.now().toUtc();
    final deleted = page.copyWith(
      deletedAt: now,
      updatedAt: now,
      syncStatus: SyncStatus.pendingDelete,
    );
    await _local.upsertPage(deleted);
    await _emit(page.userId);
    unawaited(_pushPage(deleted, userId: page.userId));
  }

  // ── Sync ──────────────────────────────────────────────────────────────

  Future<void> syncAll(String userId) async {
    if (!await ConnectivityService.instance.checkNow()) return;

    // Pages first — drafts reference pages via foreign key, so a page has
    // to exist on the server before its draft can be pushed.
    final pendingPages = await _local.getPendingPages(userId);
    for (final page in pendingPages) {
      await _pushPage(page, userId: userId, silent: true);
    }

    final pendingDrafts = await _local.getPendingPageDrafts(userId);
    for (final draft in pendingDrafts) {
      await _pushDraftIfPageReady(draft, userId: userId, silent: true);
    }

    await _pullRemotePages(userId);
    await _emit(userId);
  }

  Future<void> _pushPageThenDraft(
      NotePage page,
      PageDraft draft, {
        required String userId,
      }) async {
    await _pushPage(page, userId: userId);
    await _pushDraftIfPageReady(draft, userId: userId);
  }

  /// Only pushes the draft once its page is confirmed synced — otherwise
  /// leaves it pending for the next syncAll() pass.
  Future<void> _pushDraftIfPageReady(
      PageDraft draft, {
        required String userId,
        bool silent = false,
      }) async {
    final owningPage = await _local.getPageById(draft.pageId);
    if (owningPage == null || owningPage.syncStatus != SyncStatus.synced) {
      return;
    }
    await _pushDraft(draft, userId: userId, silent: silent);
  }

  Future<void> _pushPage(
      NotePage page, {
        required String userId,
        bool silent = false,
      }) async {
    if (!ConnectivityService.instance.isOnlineNow &&
        !await ConnectivityService.instance.checkNow()) {
      return;
    }

    try {
      switch (page.syncStatus) {
        case SyncStatus.pendingCreate:
          await _remote.from('pages').upsert(page.toSupabaseInsertMap());
          break;
        case SyncStatus.pendingUpdate:
          await _remote
              .from('pages')
              .update(page.toSupabaseUpdateMap())
              .eq('id', page.id);
          break;
        case SyncStatus.pendingDelete:
          await _remote.from('pages').update({
            'deleted_at': page.deletedAt!.toIso8601String(),
          }).eq('id', page.id);
          break;
        case SyncStatus.synced:
          return;
      }

      if (page.syncStatus == SyncStatus.pendingDelete) {
        await _local.deletePageRow(page.id);
        await _local.deletePageDraftRow(page.id);
      } else {
        await _local.upsertPage(page.copyWith(syncStatus: SyncStatus.synced));
      }
      if (!silent) await _emit(userId);
    } on PostgrestException catch (e) {
      final message =
          'NotePage sync failed (${e.code}): ${e.message}${e.hint != null ? ' — ${e.hint}' : ''}';
      debugPrint('[PageRepository] $message');
      _errorController.add(message);
    } catch (e) {
      final message = 'NotePage sync failed: $e';
      debugPrint('[PageRepository] $message');
      _errorController.add(message);
    }
  }

  Future<void> _pushDraft(
      PageDraft draft, {
        required String userId,
        bool silent = false,
      }) async {
    if (!ConnectivityService.instance.isOnlineNow &&
        !await ConnectivityService.instance.checkNow()) {
      return;
    }

    try {
      // page_drafts has no separate insert-vs-update; page_id is the
      // primary key, so every push is just an upsert keyed on it.
      await _remote.from('page_drafts').upsert(draft.toSupabaseUpsertMap());
      await _local.upsertPageDraft(
        draft.copyWith(syncStatus: SyncStatus.synced),
      );
    } on PostgrestException catch (e) {
      final message =
          'Draft sync failed (${e.code}): ${e.message}${e.hint != null ? ' — ${e.hint}' : ''}';
      debugPrint('[PageRepository] $message');
      _errorController.add(message);
    } catch (e) {
      final message = 'Draft sync failed: $e';
      debugPrint('[PageRepository] $message');
      _errorController.add(message);
    }
  }

  Future<void> _pullRemotePages(String userId) async {
    final rows = await _remote.from('pages').select().eq('user_id', userId)
    as List<dynamic>;

    final remotePages = <NotePage>[];
    for (final row in rows) {
      final remote = NotePage.fromSupabaseMap(row as Map<String, dynamic>);
      remotePages.add(remote);
      final local = await _local.getPageById(remote.id);

      if (local == null) {
        if (remote.deletedAt == null) await _local.upsertPage(remote);
        continue;
      }
      if (local.syncStatus != SyncStatus.synced) continue;

      if (remote.deletedAt != null) {
        await _local.deletePageRow(remote.id);
        await _local.deletePageDraftRow(remote.id);
      } else if (remote.updatedAt.isAfter(local.updatedAt)) {
        await _local.upsertPage(remote);
      }
    }

    // Pull drafts for whichever pages are actually present remotely.
    if (remotePages.isEmpty) return;
    final draftRows = await _remote
        .from('page_drafts')
        .select()
        .inFilter('page_id', remotePages.map((p) => p.id).toList()) as List<dynamic>;

    for (final row in draftRows) {
      final remoteDraft =
      PageDraft.fromSupabaseMap(row as Map<String, dynamic>);
      final localDraft = await _local.getPageDraft(remoteDraft.pageId);
      if (localDraft == null) {
        await _local.upsertPageDraft(remoteDraft);
        continue;
      }
      if (localDraft.syncStatus != SyncStatus.synced) continue;
      if (remoteDraft.updatedAt.isAfter(localDraft.updatedAt)) {
        await _local.upsertPageDraft(remoteDraft);
      }
    }
  }
}
