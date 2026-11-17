import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../data/page_model.dart';
import '../data/ai_notes.dart';
import 'capture_history_repository.dart';
import '../data/quicknote_model.dart';
import '../data/sync_status.dart';
import '../data/text_document_model.dart';
import '../local/local_database.dart';
import '../services/connectivity_service.dart';
import '../services/manual_sync_selection.dart';
import '../services/sync_preference_service.dart';
import '../services/library_file_cleanup.dart';
import '../services/remote_sync_rows.dart';

/// Offline-first repository for page metadata and its text-based subtypes.
///
/// Every mutation is committed to SQLite first. Supabase writes then happen
/// in the background, with the parent `pages` row always uploaded before its
/// `text_documents` or `quicknotes` child row.
class TextDocRepository {
  static final TextDocRepository _instance = TextDocRepository._();
  factory TextDocRepository() => _instance;
  TextDocRepository._() : _local = LocalDatabase.instance;
  @visibleForTesting
  TextDocRepository.forTesting({required LocalDatabase local}) : _local = local;

  final LocalDatabase _local;
  final Uuid _uuid = const Uuid();
  SupabaseClient get _remote => Supabase.instance.client;

  final StreamController<List<NotePage>> _controller =
      StreamController<List<NotePage>>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  final Map<String, Future<void>> _contentPushQueues = {};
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

  Stream<List<NotePage>> watchPages() => _controller.stream;
  Stream<String> get syncErrors => _errorController.stream;

  Future<void> _emit(String userId) async {
    _controller.add(await _local.getPagesForUser(userId));
  }

  /// Refresh visible metadata after a folder mutation without starting sync.
  Future<void> refreshLocal(String userId) => _emit(userId);

  Future<void> loadInitial(String userId) async {
    await _emit(userId);
  }

  Future<NotePage> createPage({
    required String userId,
    String? folderId,
    required String pageType,
    String? pageTitle,
    bool syncInBackground = true,
    bool isFavourite = false,
  }) async {
    final now = DateTime.now().toUtc();
    final page = NotePage(
      id: _uuid.v4(),
      folderId: folderId,
      userId: userId,
      pageType: pageType,
      pageTitle: pageTitle,
      isFavourite: isFavourite,
      createdAt: now,
      updatedAt: now,
      syncStatus: SyncStatus.pendingCreate,
    );

    await _local.upsertPage(page);
    switch (pageType) {
      case PageType.textdoc:
        await _local.upsertTextDocument(TextDocument.empty(page.id, now));
        break;
      case PageType.quicknote:
        await _local.upsertQuickNote(QuickNote.empty(page.id, now));
        break;
      default:
        break;
    }
    await _emit(userId);
    if (syncInBackground) unawaited(_pushPageThenContent(page));
    return page;
  }

  Future<NotePage> editPage(
    NotePage page, {
    String? pageTitle,
    String? color,
    bool? isFavourite,
  }) async {
    final current = await _requireOwnedPage(
      pageId: page.id,
      userId: page.userId,
    );
    final favouriteOnly =
        isFavourite != null && pageTitle == null && color == null;
    if (favouriteOnly && current.isFavourite == isFavourite) return current;
    final updated = current.copyWith(
      pageTitle: pageTitle,
      color: color,
      isFavourite: isFavourite,
      updatedAt: favouriteOnly ? current.updatedAt : DateTime.now().toUtc(),
      syncStatus:
          current.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    await _local.upsertPage(updated);
    await _emit(page.userId);
    unawaited(_pushPage(updated));
    return updated;
  }

  Future<TextDocument> getOrCreateTextDocument(String pageId) async {
    final existing = await _local.getTextDocument(pageId);
    if (existing != null) return existing;
    final remote = await _downloadMissingContent(pageId, 'text_documents');
    if (remote != null) {
      final downloaded = TextDocument.fromSupabaseMap(remote);
      await _local.upsertTextDocument(downloaded);
      return downloaded;
    }
    final document = TextDocument.empty(pageId, DateTime.now().toUtc());
    await _local.upsertTextDocument(document);
    final page = await _local.getPageById(pageId);
    if (page != null) unawaited(_queueLatestContentPush(page));
    return document;
  }

  Future<QuickNote> getOrCreateQuickNote(String pageId) async {
    final existing = await _local.getQuickNote(pageId);
    if (existing != null) return existing;
    final remote = await _downloadMissingContent(pageId, 'quicknotes');
    if (remote != null) {
      final downloaded = QuickNote.fromSupabaseMap(remote);
      await _local.upsertQuickNote(downloaded);
      return downloaded;
    }
    final quickNote = QuickNote.empty(pageId, DateTime.now().toUtc());
    await _local.upsertQuickNote(quickNote);
    final page = await _local.getPageById(pageId);
    if (page != null) unawaited(_queueLatestContentPush(page));
    return quickNote;
  }

  Future<Map<String, dynamic>?> _downloadMissingContent(
    String pageId,
    String table,
  ) async {
    final page = await _local.getPageById(pageId);
    if (page == null || page.syncStatus != SyncStatus.synced) return null;
    if (!SyncPreferenceService.instance.canSync() ||
        !await ConnectivityService.instance.checkNow()) {
      throw StateError(
        'This document is not downloaded yet; connect to the internet and sync it first',
      );
    }
    // A missing local row is not evidence of an empty remote document. Only
    // create a legacy empty child after the server confirms it is absent.
    return await _remote
        .from(table)
        .select()
        .eq('page_id', pageId)
        .maybeSingle();
  }

  Future<void> updateTextDocument({
    required String pageId,
    required String userId,
    required List<dynamic> contentDelta,
    required String plainText,
    AiNotesResult? aiResult,
  }) async {
    await _requireOwnedPage(pageId: pageId, userId: userId);
    final current = await getOrCreateTextDocument(pageId);
    final unchanged =
        jsonEncode(current.contentDelta) == jsonEncode(contentDelta) &&
        current.plainText == plainText;
    final historyRepository = CaptureHistoryRepository(local: _local);
    final capture = await historyRepository.stage(userId, aiResult);
    if (unchanged && capture == null) {
      if (current.syncStatus != SyncStatus.synced) {
        final page = await _local.getPageById(pageId);
        if (page != null) unawaited(_queueLatestContentPush(page));
      }
      return;
    }

    final updated = current.copyWith(
      contentDelta: List<dynamic>.from(contentDelta),
      plainText: plainText,
      revision: current.revision + 1,
      updatedAt: DateTime.now().toUtc(),
      syncStatus:
          current.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    try {
      await _local.upsertTextDocument(updated, capture: capture);
    } catch (_) {
      await historyRepository.discardUncommitted(capture);
      rethrow;
    }
    await recordContentEdit(
      pageId: pageId,
      userId: userId,
      modifiedAt: updated.updatedAt,
    );
    final page = await _local.getPageById(pageId);
    if (page != null) unawaited(_queueLatestContentPush(page));
  }

  Future<void> updateQuickNote({
    required String pageId,
    required String userId,
    required String contentText,
    String? backgroundColor,
    bool? isPinned,
  }) async {
    await _requireOwnedPage(pageId: pageId, userId: userId);
    final current = await getOrCreateQuickNote(pageId);
    final nextBackground = backgroundColor ?? current.backgroundColor;
    final nextPinned = isPinned ?? current.isPinned;
    final unchanged =
        current.contentText == contentText &&
        current.backgroundColor == nextBackground &&
        current.isPinned == nextPinned;
    if (unchanged) {
      if (current.syncStatus != SyncStatus.synced) {
        final page = await _local.getPageById(pageId);
        if (page != null) unawaited(_queueLatestContentPush(page));
      }
      return;
    }

    final updated = current.copyWith(
      contentText: contentText,
      backgroundColor: nextBackground,
      isPinned: nextPinned,
      revision: current.revision + 1,
      updatedAt: DateTime.now().toUtc(),
      syncStatus:
          current.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    await _local.upsertQuickNote(updated);
    await recordContentEdit(
      pageId: pageId,
      userId: userId,
      modifiedAt: updated.updatedAt,
    );
    final page = await _local.getPageById(pageId);
    if (page != null) unawaited(_queueLatestContentPush(page));
  }

  /// Advance parent metadata after an actual content write so every library
  /// view and device sees the same newest-first order. Older queued writes
  /// cannot move its timestamp backwards or overwrite newer titles/favourites.
  Future<void> recordContentEdit({
    required String pageId,
    required String userId,
    required DateTime modifiedAt,
  }) async {
    await _requireOwnedPage(pageId: pageId, userId: userId);
    if (await _local.touchPageContent(
      pageId: pageId,
      userId: userId,
      modifiedAt: modifiedAt,
    )) {
      await _emit(userId);
      final latest = await _local.getPageById(pageId);
      if (latest != null) unawaited(_pushPage(latest));
    }
  }

  Future<void> deletePage(NotePage page) async {
    final now = DateTime.now().toUtc();
    final deleted = page.copyWith(
      deletedAt: now,
      updatedAt: now,
      syncStatus:
          page.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    await _local.upsertPage(deleted);
    await _emit(page.userId);
    unawaited(_pushPage(deleted));
  }

  Future<void> restorePage(NotePage page) async {
    final restored = page.copyWith(
      restoreFromTrash: true,
      updatedAt: DateTime.now().toUtc(),
      syncStatus:
          page.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    await _local.upsertPage(restored);
    await _emit(page.userId);
    unawaited(_pushPage(restored));
  }

  Future<void> permanentlyDeletePage(NotePage page) =>
      _writeMetadata(page.id, () async {
        final current = await _local.getPageById(page.id);
        if (current == null) return;
        if (current.userId != page.userId || current.deletedAt == null) {
          throw StateError('Move this document to Trash first');
        }
        if (!await ConnectivityService.instance.checkNow()) {
          throw StateError('Connect to the internet to delete permanently');
        }
        await deleteDocumentUploads(_remote, current.userId, current.id);
        await _remote
            .from('pages')
            .delete()
            .eq('id', current.id)
            .eq('user_id', current.userId);
        await _local.deletePageContentRows(current.id);
        await _local.deletePageRow(current.id);
        await _emit(current.userId);
      });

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
      debugPrint('[TextDocRepository] Background sync deferred: $error');
      if (manual || error is PostgrestException) {
        _reportError('Document sync could not complete');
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

    for (final page in (await _local.getPendingPages(
      userId,
    )).where((page) => selection == null || selection.includesPage(page))) {
      await _pushPage(page, silent: true, manual: manual);
    }
    for (final document in await _local.getPendingTextDocuments(userId)) {
      final page = await _local.getPageById(document.pageId);
      if (page != null && (selection == null || selection.includesPage(page))) {
        await _queueLatestContentPush(page, silent: true, manual: manual);
      }
    }
    for (final quickNote in await _local.getPendingQuickNotes(userId)) {
      final page = await _local.getPageById(quickNote.pageId);
      if (page != null && (selection == null || selection.includesPage(page))) {
        await _queueLatestContentPush(page, silent: true, manual: manual);
      }
    }

    await _pullRemotePages(userId, selection: selection, manual: manual);
    await _emit(userId);
  }

  Future<void> _pushPageThenContent(NotePage page) async {
    await _pushPage(page);
  }

  Future<void> _pushPage(
    NotePage page, {
    bool silent = false,
    bool manual = false,
  }) => _writeMetadata(page.id, () async {
    final current = await _local.getPageById(page.id);
    if (current != null && current.userId == page.userId) {
      await _pushPageNow(current, silent: silent, manual: manual);
    }
  });

  Future<void> _pushPageNow(
    NotePage page, {
    bool silent = false,
    bool manual = false,
  }) async {
    if (!SyncPreferenceService.instance.canSync(manual: manual)) return;
    if (!ConnectivityService.instance.isOnlineNow &&
        !await ConnectivityService.instance.checkNow()) {
      return;
    }

    try {
      switch (page.syncStatus) {
        case SyncStatus.pendingCreate:
          await _remote
              .from('pages')
              .upsert(page.toSupabaseInsertMap(), onConflict: 'id');
          break;
        case SyncStatus.pendingUpdate:
          await _remote
              .from('pages')
              .update(page.toSupabaseUpdateMap())
              .eq('id', page.id)
              .eq('user_id', page.userId)
              .select('id')
              .single();
          break;
        case SyncStatus.pendingDelete:
          await _remote
              .from('pages')
              .update({
                'deleted_at': page.deletedAt!.toIso8601String(),
                'updated_at': page.updatedAt.toIso8601String(),
              })
              .eq('id', page.id)
              .eq('user_id', page.userId)
              .select('id')
              .single();
          break;
        case SyncStatus.synced:
          return;
      }

      NotePage? syncedPage;
      final latest = await _local.getPageById(page.id);
      if (latest != null &&
          latest.userId == page.userId &&
          !latest.updatedAt.isAfter(page.updatedAt) &&
          mapEquals(latest.toSupabaseUpdateMap(), page.toSupabaseUpdateMap())) {
        syncedPage = latest.copyWith(syncStatus: SyncStatus.synced);
        await _local.upsertPage(syncedPage);
      }
      if (!silent) await _emit(page.userId);
      if (syncedPage != null) {
        unawaited(
          _queueLatestContentPush(syncedPage, silent: silent, manual: manual),
        );
      }
    } on PostgrestException catch (error) {
      _reportError(
        'Page sync failed (${error.code}): ${error.message}'
        '${error.hint == null ? '' : ' — ${error.hint}'}',
      );
    } catch (error) {
      debugPrint('[TextDocRepository] Page sync deferred: $error');
      if (manual) _reportError('Document sync could not complete');
    }
  }

  Future<void> _queueLatestContentPush(
    NotePage page, {
    bool silent = false,
    bool manual = false,
  }) {
    final previous = _contentPushQueues[page.id] ?? Future<void>.value();
    final queued = previous.then<void>(
      (_) => _pushLatestContent(page.id, silent: silent, manual: manual),
      onError:
          (_, __) =>
              _pushLatestContent(page.id, silent: silent, manual: manual),
    );
    _contentPushQueues[page.id] = queued;
    unawaited(
      queued.then<void>(
        (_) {
          if (identical(_contentPushQueues[page.id], queued)) {
            _contentPushQueues.remove(page.id);
          }
        },
        onError: (_, __) {
          if (identical(_contentPushQueues[page.id], queued)) {
            _contentPushQueues.remove(page.id);
          }
        },
      ),
    );
    return queued;
  }

  Future<void> _pushLatestContent(
    String pageId, {
    required bool silent,
    bool manual = false,
  }) async {
    if (!SyncPreferenceService.instance.canSync(manual: manual)) return;
    final page = await _local.getPageById(pageId);
    if (page == null || page.syncStatus != SyncStatus.synced) return;

    switch (page.pageType) {
      case PageType.textdoc:
        final document = await _local.getTextDocument(pageId);
        if (document != null && document.syncStatus != SyncStatus.synced) {
          await _pushTextDocument(document, manual: manual);
        }
        break;
      case PageType.quicknote:
        final quickNote = await _local.getQuickNote(pageId);
        if (quickNote != null && quickNote.syncStatus != SyncStatus.synced) {
          await _pushQuickNote(quickNote, manual: manual);
        }
        break;
      default:
        break;
    }
  }

  Future<void> _pushTextDocument(
    TextDocument document, {
    bool manual = false,
  }) async {
    try {
      await _remote
          .from('text_documents')
          .upsert(document.toSupabaseUpsertMap(), onConflict: 'page_id');
      final latest = await _local.getTextDocument(document.pageId);
      if (latest != null &&
          latest.revision == document.revision &&
          !latest.updatedAt.isAfter(document.updatedAt)) {
        await _local.upsertTextDocument(
          document.copyWith(syncStatus: SyncStatus.synced),
        );
      }
    } on PostgrestException catch (error) {
      _reportError(
        'Text document sync failed (${error.code}): ${error.message}'
        '${error.hint == null ? '' : ' — ${error.hint}'}',
      );
    } catch (error) {
      debugPrint('[TextDocRepository] Text sync deferred: $error');
      if (manual) _reportError('Document sync could not complete');
    }
  }

  Future<void> _pushQuickNote(
    QuickNote quickNote, {
    bool manual = false,
  }) async {
    try {
      await _remote
          .from('quicknotes')
          .upsert(quickNote.toSupabaseUpsertMap(), onConflict: 'page_id');
      final latest = await _local.getQuickNote(quickNote.pageId);
      if (latest != null &&
          latest.revision == quickNote.revision &&
          !latest.updatedAt.isAfter(quickNote.updatedAt)) {
        await _local.upsertQuickNote(
          quickNote.copyWith(syncStatus: SyncStatus.synced),
        );
      }
    } on PostgrestException catch (error) {
      _reportError(
        'Quicknote sync failed (${error.code}): ${error.message}'
        '${error.hint == null ? '' : ' — ${error.hint}'}',
      );
    } catch (error) {
      debugPrint('[TextDocRepository] Quick Note sync deferred: $error');
      if (manual) _reportError('Quick Note sync could not complete');
    }
  }

  Future<void> _pullRemotePages(
    String userId, {
    ManualSyncSelection? selection,
    bool manual = false,
  }) async {
    bool canApply() =>
        _remote.auth.currentUser?.id == userId &&
        SyncPreferenceService.instance.canSync(manual: manual);
    void checkAccess() {
      if (!canApply()) throw StateError('Document sync paused');
    }

    checkAccess();
    final candidates = await _local.getSyncedPagesForUser(userId);
    final localById = {for (final page in candidates) page.id: page};
    final rows = await readAllSyncRows(
      () => _remote.from('pages').select().eq('user_id', userId),
      checkAccess: checkAccess,
    );
    final remoteIds = rows.map((row) => row['id'] as String).toSet();
    final remotePages = <NotePage>[];

    for (final raw in rows) {
      checkAccess();
      final remote = NotePage.fromSupabaseMap(raw);
      if (remote.userId != userId) throw StateError('Invalid document owner');
      if (selection != null && !selection.includesPage(remote)) continue;
      remotePages.add(remote);
      await _local.mergeRemotePage(
        remote,
        expectedLocal: localById[remote.id],
        canApply: canApply,
      );
    }

    final activePages = remotePages.where((page) => page.deletedAt == null);
    final textDocIds =
        activePages
            .where((page) => page.pageType == PageType.textdoc)
            .map((page) => page.id)
            .toList();
    final quickNoteIds =
        activePages
            .where((page) => page.pageType == PageType.quicknote)
            .map((page) => page.id)
            .toList();

    for (var start = 0; start < textDocIds.length; start += 100) {
      final ids = textDocIds.sublist(
        start,
        (start + 100).clamp(0, textDocIds.length),
      );
      final documentRows = await readAllSyncRows(
        () => _remote.from('text_documents').select().inFilter('page_id', ids),
        key: 'page_id',
        checkAccess: checkAccess,
      );
      for (final raw in documentRows) {
        checkAccess();
        final remote = TextDocument.fromSupabaseMap(raw);
        final local = await _local.getTextDocument(remote.pageId);
        if (_shouldAcceptRemoteContent(
          localRevision: local?.revision,
          localUpdatedAt: local?.updatedAt,
          localStatus: local?.syncStatus,
          remoteRevision: remote.revision,
          remoteUpdatedAt: remote.updatedAt,
        )) {
          checkAccess();
          await _local.upsertTextDocument(remote);
        }
      }
    }

    for (var start = 0; start < quickNoteIds.length; start += 100) {
      final ids = quickNoteIds.sublist(
        start,
        (start + 100).clamp(0, quickNoteIds.length),
      );
      final quickNoteRows = await readAllSyncRows(
        () => _remote.from('quicknotes').select().inFilter('page_id', ids),
        key: 'page_id',
        checkAccess: checkAccess,
      );
      for (final raw in quickNoteRows) {
        checkAccess();
        final remote = QuickNote.fromSupabaseMap(raw);
        final local = await _local.getQuickNote(remote.pageId);
        if (_shouldAcceptRemoteContent(
          localRevision: local?.revision,
          localUpdatedAt: local?.updatedAt,
          localStatus: local?.syncStatus,
          remoteRevision: remote.revision,
          remoteUpdatedAt: remote.updatedAt,
        )) {
          checkAccess();
          await _local.upsertQuickNote(remote);
        }
      }
    }

    for (final page in candidates) {
      if (remoteIds.contains(page.id) ||
          (selection != null && !selection.includesPage(page))) {
        continue;
      }
      checkAccess();
      final existing =
          await _remote
              .from('pages')
              .select('id')
              .eq('user_id', userId)
              .eq('id', page.id)
              .maybeSingle();
      checkAccess();
      if (existing == null) {
        await _local.deleteSyncedPageIfUnchanged(page, canApply: canApply);
      }
    }
  }

  bool _shouldAcceptRemoteContent({
    required int? localRevision,
    required DateTime? localUpdatedAt,
    required SyncStatus? localStatus,
    required int remoteRevision,
    required DateTime remoteUpdatedAt,
  }) {
    if (localRevision == null) return true;
    if (localStatus != SyncStatus.synced) return false;
    return remoteRevision > localRevision ||
        (remoteRevision == localRevision &&
            remoteUpdatedAt.isAfter(localUpdatedAt!));
  }

  void _reportError(String message) {
    debugPrint('[TextDocRepository] $message');
    _errorController.add(message);
  }

  Future<NotePage> _requireOwnedPage({
    required String pageId,
    required String userId,
  }) async {
    final page = await _local.getPageById(pageId);
    if (page == null || page.deletedAt != null || page.userId != userId) {
      throw StateError('The page is unavailable for the current user');
    }
    return page;
  }
}
