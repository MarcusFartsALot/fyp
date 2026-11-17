import 'dart:async';
import '../data/ai_notes.dart';
import 'capture_history_repository.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../data/notebook_element.dart';
import '../data/notebook_model.dart';
import '../data/notebook_page_model.dart';
import '../data/page_model.dart';
import '../data/sync_status.dart';
import '../local/local_database.dart';
import '../services/connectivity_service.dart';
import '../services/notebook_asset_uploader.dart';
import '../services/quicknote_canvas.dart';
import '../services/manual_sync_selection.dart';
import '../services/sync_preference_service.dart';
import '../services/remote_sync_rows.dart';
import 'textdoc_repository.dart';

class NotebookSnapshot {
  const NotebookSnapshot({required this.notebook, required this.pages});

  final Notebook notebook;
  final List<NotebookPage> pages;
}

/// Offline-first repository for `notebooks` and `notebook_pages`.
class NotebookRepository {
  static final NotebookRepository _instance = NotebookRepository._();
  factory NotebookRepository() => _instance;
  NotebookRepository._()
    : _local = LocalDatabase.instance,
      _pages = TextDocRepository();
  @visibleForTesting
  NotebookRepository.forTesting({
    required LocalDatabase local,
    required TextDocRepository pages,
  }) : _local = local,
       _pages = pages;

  static const _storageBucket = 'notebook-files';

  final LocalDatabase _local;
  final TextDocRepository _pages;
  final Uuid _uuid = const Uuid();
  late final _assetUploader = NotebookAssetUploader(
    upload: (storagePath, file) async {
      final owner = storagePath.split('/').first;
      if (_remote.auth.currentUser?.id != owner) {
        throw const StorageException(
          'Sign in to the document owner account to upload',
        );
      }
      await _remote.storage
          .from(_storageBucket)
          .upload(
            storagePath,
            file,
            fileOptions: const FileOptions(upsert: true),
          );
    },
  );
  SupabaseClient get _remote => Supabase.instance.client;

  final Map<String, StreamController<NotebookSnapshot>> _controllers = {};
  final Map<String, Future<void>> _pagePushQueues = {};
  final Map<String, Future<void>> _syncQueues = {};
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  Stream<String> get syncErrors => _errorController.stream;

  Stream<NotebookSnapshot> watchNotebook(String pageId) =>
      _controllers
          .putIfAbsent(
            pageId,
            () => StreamController<NotebookSnapshot>.broadcast(),
          )
          .stream;

  Future<void> loadInitial({
    required String pageId,
    required String userId,
  }) async {
    try {
      final page = await _local.getPageById(pageId);
      if (page == null || page.userId != userId || page.deletedAt != null) {
        throw StateError('This document is unavailable');
      }
      if (await _local.getNotebook(pageId) == null &&
          page.syncStatus == SyncStatus.synced) {
        if (!SyncPreferenceService.instance.canSync() ||
            !await ConnectivityService.instance.checkNow()) {
          throw StateError(
            'This document is not downloaded yet; connect to the internet and sync it first',
          );
        }
        // Do not create a blank canvas after a failed/offline download.
        await _pullRemoteNotebook(pageId, userId);
      }
      await getOrCreateNotebook(page);
      await _emit(pageId);
      unawaited(syncNotebook(pageId: pageId, userId: userId));
    } catch (error, stack) {
      _controllers[pageId]?.addError(error, stack);
    }
  }

  Future<NotePage> createQuickNote({
    required String userId,
    String? folderId,
    bool isFavourite = false,
  }) async {
    final page = await _pages.createPage(
      userId: userId,
      folderId: folderId,
      pageType: PageType.quicknote,
      isFavourite: isFavourite,
      syncInBackground: false,
    );
    await getOrCreateNotebook(page);
    await _emit(page.id);
    unawaited(_syncAfterParent(page));
    return page;
  }

  Future<NotePage> createNotebook({
    required String userId,
    String? folderId,
    bool isFavourite = false,
    String? title,
    String? coverType,
    String? size,
    PaperTemplate defaultPaperTemplate = PaperTemplate.blank,
    NotebookOrientation orientation = NotebookOrientation.portrait,
  }) async {
    final page = await _pages.createPage(
      userId: userId,
      folderId: folderId,
      pageType: PageType.notebook,
      isFavourite: isFavourite,
      pageTitle: title,
      syncInBackground: false,
    );
    final notebook = Notebook.empty(
      page.id,
      page.createdAt,
      coverType: coverType,
      size: size,
      defaultPaperTemplate: defaultPaperTemplate,
      orientation: orientation,
    );
    final firstPage = NotebookPage.paper(
      id: _uuid.v4(),
      notebookId: page.id,
      pageNumber: 1,
      paperTemplate: defaultPaperTemplate,
      now: page.createdAt,
    );

    await _local.upsertNotebook(notebook);
    await _local.upsertNotebookPage(firstPage);
    await _emit(page.id);
    unawaited(_syncAfterParent(page));
    return page;
  }

  Future<NotebookSnapshot> getOrCreateNotebook(NotePage page) async {
    final quick = page.pageType == PageType.quicknote;
    final notebook =
        await _local.getNotebook(page.id) ??
        Notebook.empty(
          page.id,
          DateTime.now().toUtc(),
          defaultPaperTemplate:
              quick ? PaperTemplate.ruledNarrow : PaperTemplate.blank,
        );
    final existing = await _local.getNotebookPages(page.id);
    if (existing.isNotEmpty) {
      return NotebookSnapshot(notebook: notebook, pages: existing);
    }
    final initial =
        quick
            ? initialQuickNotePages(
              pageId: page.id,
              text: (await _local.getQuickNote(page.id))?.contentText ?? '',
              now: page.createdAt,
              newId: _uuid.v4,
            )
            : [
              NotebookPage.paper(
                id: _uuid.v4(),
                notebookId: page.id,
                pageNumber: 1,
                paperTemplate: notebook.defaultPaperTemplate,
                now: page.createdAt,
              ),
            ];
    await _local.initializeNotebookCanvas(notebook, initial);
    return NotebookSnapshot(
      notebook: (await _local.getNotebook(page.id))!,
      pages: await _local.getNotebookPages(page.id),
    );
  }

  Future<void> updateNotebookSettings({
    required NotePage page,
    String? coverType,
    String? size,
    PaperTemplate? defaultPaperTemplate,
    NotebookOrientation? orientation,
  }) async {
    final current = (await getOrCreateNotebook(page)).notebook;
    final updated = current.copyWith(
      coverType: coverType,
      size: size,
      defaultPaperTemplate: defaultPaperTemplate,
      orientation: orientation,
      updatedAt: DateTime.now().toUtc(),
      syncStatus:
          current.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    await _local.upsertNotebook(updated);
    await _emit(page.id, contentChanged: true);
    unawaited(syncNotebook(pageId: page.id, userId: page.userId));
  }

  Future<NotebookPage> createNotebookPage({
    required NotePage page,
    PaperTemplate? paperTemplate,
  }) async {
    final snapshot = await getOrCreateNotebook(page);
    final now = DateTime.now().toUtc();
    final notebookPage = NotebookPage.paper(
      id: _uuid.v4(),
      notebookId: page.id,
      pageNumber: snapshot.pages.length + 1,
      paperTemplate: paperTemplate ?? snapshot.notebook.defaultPaperTemplate,
      now: now,
    );
    await _local.upsertNotebookPage(notebookPage);
    await _emit(page.id, contentChanged: true);
    unawaited(_queueLatestPagePush(notebookPage.id, page.userId));
    return notebookPage;
  }

  Future<List<NotebookPage>> appendAiPages({
    required NotePage page,
    required List<NotebookPage> generated,
    AiNotesResult? aiResult,
    String? targetPageId,
  }) async {
    if (page.pageType != PageType.notebook &&
        page.pageType != PageType.quicknote) {
      throw StateError('This document is not a canvas notebook');
    }
    final historyRepository = CaptureHistoryRepository(local: _local);
    final capture = await historyRepository.stage(page.userId, aiResult);
    final ({List<NotebookPage> pages, bool inserted}) saved;
    try {
      saved = await _local.appendOwnedNotebookPages(
        notebookId: page.id,
        userId: page.userId,
        pages: generated,
        capture: capture,
        targetPageId: targetPageId,
      );
    } catch (_) {
      await historyRepository.discardUncommitted(capture);
      rethrow;
    }
    await _emit(page.id, contentChanged: saved.inserted);
    unawaited(syncNotebook(pageId: page.id, userId: page.userId));
    return saved.pages;
  }

  Future<NotebookPage> copyNotebookPage({
    required NotePage page,
    required NotebookPage source,
  }) async {
    final snapshot = await getOrCreateNotebook(page);
    final now = DateTime.now().toUtc();
    final copied = NotebookPage(
      id: _uuid.v4(),
      notebookId: page.id,
      pageNumber: snapshot.pages.length + 1,
      backgroundType: source.backgroundType,
      paperTemplate: source.paperTemplate,
      pdfPageNumber: source.pdfPageNumber,
      canvasWidth: source.canvasWidth,
      canvasHeight: source.canvasHeight,
      elements:
          source.elements
              .map(
                (element) => NotebookElement.fromJson(
                  element.toJson()..['id'] = _uuid.v4(),
                ),
              )
              .toList(),
      createdAt: now,
      updatedAt: now,
      syncStatus: SyncStatus.pendingCreate,
    );
    await _local.upsertNotebookPage(copied);
    final order = snapshot.pages.map((p) => p.id).toList();
    final index = order.indexOf(source.id);
    order.insert(index < 0 ? order.length : index + 1, copied.id);
    await reorderNotebookPages(page: page, orderedPageIds: order);
    return (await _local.getNotebookPage(copied.id))!;
  }

  Future<void> updatePageTemplate({
    required NotePage page,
    required NotebookPage notebookPage,
    required PaperTemplate paperTemplate,
  }) async {
    if (notebookPage.backgroundType != NotebookBackgroundType.paper) return;
    // The dialog may have opened before the editor flushed newer ink.
    final current = await _local.getNotebookPage(notebookPage.id);
    if (current == null || current.deletedAt != null) return;
    final updated = current.copyWith(
      paperTemplate: paperTemplate,
      revision: current.revision + 1,
      updatedAt: DateTime.now().toUtc(),
      syncStatus:
          current.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    await _local.upsertNotebookPage(updated);
    await _emit(page.id, contentChanged: true);
    unawaited(_queueLatestPagePush(updated.id, page.userId));
  }

  Future<void> updateElements({
    required NotePage page,
    required String notebookPageId,
    required List<NotebookElement> elements,
  }) async {
    final current = await _local.getNotebookPage(notebookPageId);
    if (current == null) return;
    final oldJson = jsonEncode(
      current.elements.map((element) => element.toJson()).toList(),
    );
    final newJson = jsonEncode(
      elements.map((element) => element.toJson()).toList(),
    );
    if (oldJson == newJson) {
      if (current.syncStatus != SyncStatus.synced) {
        unawaited(_queueLatestPagePush(current.id, page.userId));
      }
      return;
    }

    final updated = current.copyWith(
      elements: List<NotebookElement>.from(elements),
      revision: current.revision + 1,
      updatedAt: DateTime.now().toUtc(),
      syncStatus:
          current.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    await _local.upsertNotebookPage(updated);
    await _emit(page.id, contentChanged: true);
    unawaited(_queueLatestPagePush(updated.id, page.userId));
  }

  Future<void> deleteNotebookPage({
    required NotePage page,
    required NotebookPage notebookPage,
  }) async {
    final activePages = await _local.getNotebookPages(page.id);
    if (activePages.length <= 1) {
      throw StateError('A notebook must contain at least one page');
    }

    if (notebookPage.syncStatus == SyncStatus.pendingCreate) {
      await _local.deleteNotebookPageRow(notebookPage.id);
    } else {
      final allPages = await _local.getNotebookPages(
        page.id,
        includeDeleted: true,
      );
      final tombstoneNumber =
          allPages.fold<int>(
            2000000,
            (highest, value) => math.max(highest, value.pageNumber),
          ) +
          1;
      await _local.upsertNotebookPage(
        notebookPage.copyWith(
          pageNumber: tombstoneNumber,
          deletedAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
          syncStatus: SyncStatus.pendingDelete,
        ),
      );
    }
    final remaining =
        (await _local.getNotebookPages(page.id))
            .asMap()
            .entries
            .map(
              (entry) => entry.value.copyWith(
                pageNumber: entry.key + 1,
                revision: entry.value.revision + 1,
                updatedAt: DateTime.now().toUtc(),
                syncStatus:
                    entry.value.syncStatus == SyncStatus.pendingCreate
                        ? SyncStatus.pendingCreate
                        : SyncStatus.pendingUpdate,
              ),
            )
            .toList();
    await _local.replaceNotebookPageOrder(remaining);
    await _markOrderSyncPending(page.id);
    await _emit(page.id, contentChanged: true);
    unawaited(syncNotebook(pageId: page.id, userId: page.userId));
  }

  Future<void> reorderNotebookPages({
    required NotePage page,
    required List<String> orderedPageIds,
  }) async {
    final current = await _local.getNotebookPages(page.id);
    if (current.length != orderedPageIds.length) return;
    final byId = {
      for (final notebookPage in current) notebookPage.id: notebookPage,
    };
    final now = DateTime.now().toUtc();
    final reordered = <NotebookPage>[];
    for (var index = 0; index < orderedPageIds.length; index++) {
      final notebookPage = byId[orderedPageIds[index]];
      if (notebookPage == null) return;
      reordered.add(
        notebookPage.copyWith(
          pageNumber: index + 1,
          revision: notebookPage.revision + 1,
          updatedAt: now,
          syncStatus:
              notebookPage.syncStatus == SyncStatus.pendingCreate
                  ? SyncStatus.pendingCreate
                  : SyncStatus.pendingUpdate,
        ),
      );
    }
    await _local.replaceNotebookPageOrder(reordered);
    await _markOrderSyncPending(page.id);
    await _emit(page.id, contentChanged: true);
    unawaited(syncNotebook(pageId: page.id, userId: page.userId));
  }

  Future<void> importPdf({
    required NotePage page,
    required String sourcePath,
  }) async {
    final snapshot = await getOrCreateNotebook(page);
    if (snapshot.notebook.importedPdfPath != null) {
      throw StateError('This notebook already has an imported PDF');
    }

    // Initialize PDF support only when importing or rendering a PDF.
    await pdfrxFlutterInitialize();
    final document = await PdfDocument.openFile(sourcePath);
    try {
      final pageCount = document.pages.length;
      if (pageCount < 1) throw StateError('The selected PDF has no pages');

      final notebookDirectory = await _notebookDirectory(page.id);
      final localPath = path.join(notebookDirectory.path, 'original.pdf');
      await File(sourcePath).copy(localPath);
      final storagePath = '${page.userId}/${page.id}/original.pdf';
      final now = DateTime.now().toUtc();
      final updatedNotebook = snapshot.notebook.copyWith(
        importedPdfPath: storagePath,
        importedPdfPageCount: pageCount,
        localPdfPath: localPath,
        updatedAt: now,
        syncStatus:
            snapshot.notebook.syncStatus == SyncStatus.pendingCreate
                ? SyncStatus.pendingCreate
                : SyncStatus.pendingUpdate,
      );
      await _local.upsertNotebook(updatedNotebook);

      for (var index = 0; index < pageCount; index++) {
        final pdfPage = document.pages[index];
        await _local.upsertNotebookPage(
          NotebookPage.pdf(
            id: _uuid.v4(),
            notebookId: page.id,
            pageNumber: snapshot.pages.length + index + 1,
            pdfPageNumber: index + 1,
            canvasWidth: pdfPage.width,
            canvasHeight: pdfPage.height,
            now: now,
          ),
        );
      }
      await _emit(page.id, contentChanged: true);
      unawaited(syncNotebook(pageId: page.id, userId: page.userId));
    } finally {
      await document.dispose();
    }
  }

  Future<String> cacheImage({
    required NotePage page,
    required String notebookPageId,
    required String sourcePath,
    required String assetId,
  }) async {
    final extension = path.extension(sourcePath).toLowerCase();
    final notebookDirectory = await _notebookDirectory(page.id);
    final imagesDirectory = Directory(
      path.join(notebookDirectory.path, 'images'),
    );
    await imagesDirectory.create(recursive: true);
    final destination = path.join(imagesDirectory.path, '$assetId$extension');
    await File(sourcePath).copy(destination);
    return destination;
  }

  String imageStoragePath({
    required NotePage page,
    required String notebookPageId,
    required String assetId,
    required String localPath,
  }) =>
      '${page.userId}/${page.id}/images/$assetId${path.extension(localPath).toLowerCase()}';

  Future<void> syncNotebook({
    required String pageId,
    required String userId,
    bool manual = false,
    ManualSyncSelection? selection,
  }) {
    final previous = _syncQueues[pageId] ?? Future<void>.value();
    final queued = previous
        .then<void>(
          (_) => _syncNotebookInternal(
            pageId: pageId,
            userId: userId,
            manual: manual,
            selection: selection,
          ),
          onError:
              (_, __) => _syncNotebookInternal(
                pageId: pageId,
                userId: userId,
                manual: manual,
                selection: selection,
              ),
        )
        .catchError((Object error) {
          debugPrint('[NotebookRepository] Canvas sync deferred: $error');
          if (manual ||
              error is PostgrestException ||
              error is StorageException) {
            _reportError('Notebook sync could not complete');
          }
        });
    _syncQueues[pageId] = queued;
    unawaited(
      queued.then<void>(
        (_) => _removeSyncQueue(pageId, queued),
        onError: (_, __) => _removeSyncQueue(pageId, queued),
      ),
    );
    return queued;
  }

  Future<void> syncAll(
    String userId, {
    bool manual = false,
    ManualSyncSelection? selection,
  }) async {
    if (!SyncPreferenceService.instance.canSync(manual: manual)) return;
    await _pages.syncAll(userId, manual: manual, selection: selection);
    final notebookPages = (await _local.getPagesForUser(userId))
        .where(
          (page) =>
              page.pageType == PageType.notebook ||
              page.pageType == PageType.quicknote,
        )
        .where((page) => selection == null || selection.includesPage(page));
    for (final page in notebookPages) {
      await syncNotebook(
        pageId: page.id,
        userId: userId,
        manual: manual,
        selection: selection,
      );
    }
  }

  Future<void> _syncAfterParent(NotePage page) async {
    await _pages.syncAll(page.userId);
    await syncNotebook(pageId: page.id, userId: page.userId);
  }

  Future<void> _syncNotebookInternal({
    required String pageId,
    required String userId,
    required bool manual,
    ManualSyncSelection? selection,
  }) async {
    if (!SyncPreferenceService.instance.canSync(manual: manual)) return;
    if (!await ConnectivityService.instance.checkNow()) return;
    await _pages.syncAll(userId, manual: manual, selection: selection);
    final parent = await _local.getPageById(pageId);
    if (parent == null || parent.syncStatus != SyncStatus.synced) return;

    final notebook = await _local.getNotebook(pageId);
    if (notebook == null) {
      await _pullRemoteNotebook(pageId, userId, manual: manual);
      await _emit(pageId);
      return;
    }
    if (notebook.syncStatus != SyncStatus.synced) {
      await _pushNotebook(notebook, manual: manual);
    }
    final latestNotebook = await _local.getNotebook(pageId);
    if (latestNotebook?.syncStatus != SyncStatus.synced) return;

    await _pushPendingPages(pageId, userId, manual: manual);
    await _pullRemoteNotebook(pageId, userId, manual: manual);
    await _emit(pageId);
  }

  Future<void> _pushNotebook(Notebook notebook, {bool manual = false}) async {
    try {
      if (notebook.localPdfPath != null && notebook.importedPdfPath != null) {
        final pdf = File(notebook.localPdfPath!);
        if (await pdf.exists()) {
          await _assetUploader.ensureUploaded(notebook.importedPdfPath!, pdf);
        }
      }
      await _remote
          .from('notebooks')
          .upsert(notebook.toSupabaseUpsertMap(), onConflict: 'page_id');
      final latest = await _local.getNotebook(notebook.pageId);
      if (latest != null && !latest.updatedAt.isAfter(notebook.updatedAt)) {
        await _local.upsertNotebook(
          notebook.copyWith(syncStatus: SyncStatus.synced),
        );
      }
    } on StorageException catch (error) {
      _reportError('Notebook PDF upload failed: ${error.message}');
    } on PostgrestException catch (error) {
      _reportPostgrest('Notebook sync failed', error);
    } catch (error) {
      debugPrint('[NotebookRepository] Notebook sync deferred: $error');
      if (manual) _reportError('Notebook sync could not complete');
    }
  }

  Future<void> _pushPendingPages(
    String notebookId,
    String userId, {
    bool manual = false,
  }) async {
    final pending =
        (await _local.getPendingNotebookPages(
          userId,
        )).where((page) => page.notebookId == notebookId).toList();
    for (final page in pending.where(
      (page) => page.syncStatus == SyncStatus.pendingDelete,
    )) {
      await _pushNotebookPage(page, manual: manual);
    }
    final updates =
        pending
            .where((page) => page.syncStatus == SyncStatus.pendingUpdate)
            .toList();
    final notebook = await _local.getNotebook(notebookId);
    if (notebook?.orderSyncPending == true) {
      for (var index = 0; index < updates.length; index++) {
        try {
          await _remote
              .from('notebook_pages')
              .update({'page_number': 1000000 + index})
              .eq('id', updates[index].id);
        } on PostgrestException catch (error) {
          _reportPostgrest('Notebook reorder staging failed', error);
          return;
        }
      }
    }
    for (final page in pending.where(
      (page) => page.syncStatus == SyncStatus.pendingCreate,
    )) {
      await _pushNotebookPage(page, manual: manual);
    }
    for (final page in updates) {
      await _pushNotebookPage(page, manual: manual);
    }

    final remaining = (await _local.getPendingNotebookPages(
      userId,
    )).where((page) => page.notebookId == notebookId);
    if (notebook?.orderSyncPending == true && remaining.isEmpty) {
      await _local.upsertNotebook(notebook!.copyWith(orderSyncPending: false));
    }
  }

  Future<void> _queueLatestPagePush(String pageId, String userId) {
    final previous = _pagePushQueues[pageId] ?? Future<void>.value();
    final queued = previous.then<void>(
      (_) => _pushLatestPage(pageId, userId),
      onError: (_, __) => _pushLatestPage(pageId, userId),
    );
    _pagePushQueues[pageId] = queued;
    unawaited(
      queued.then<void>(
        (_) => _removePageQueue(pageId, queued),
        onError: (_, __) => _removePageQueue(pageId, queued),
      ),
    );
    return queued;
  }

  Future<void> _pushLatestPage(String pageId, String userId) async {
    if (!SyncPreferenceService.instance.canSync()) return;
    if (!await ConnectivityService.instance.checkNow()) return;
    final page = await _local.getNotebookPage(pageId);
    if (page == null || page.syncStatus == SyncStatus.synced) return;
    final notebook = await _local.getNotebook(page.notebookId);
    if (notebook?.syncStatus != SyncStatus.synced) {
      await syncNotebook(pageId: page.notebookId, userId: userId);
      return;
    }
    await _pushNotebookPage(page);
  }

  Future<void> _pushNotebookPage(
    NotebookPage page, {
    bool manual = false,
  }) async {
    try {
      if (page.syncStatus == SyncStatus.pendingDelete) {
        await _remote.from('notebook_pages').delete().eq('id', page.id);
        await _local.deleteNotebookPageRow(page.id);
        return;
      }

      var pageToPush = page;
      final remoteRevisionRow =
          await _remote
              .from('notebook_pages')
              .select('revision')
              .eq('id', page.id)
              .maybeSingle();
      final remoteRevision = remoteRevisionRow?['revision'] as int?;
      if (remoteRevision != null && remoteRevision >= page.revision) {
        pageToPush = page.copyWith(
          revision: remoteRevision + 1,
          updatedAt: DateTime.now().toUtc(),
        );
        await _local.upsertNotebookPage(pageToPush);
      }

      await _uploadPendingImages(pageToPush);
      await _remote
          .from('notebook_pages')
          .upsert(pageToPush.toSupabaseUpsertMap(), onConflict: 'id');
      final latest = await _local.getNotebookPage(pageToPush.id);
      if (latest != null &&
          latest.revision == pageToPush.revision &&
          !latest.updatedAt.isAfter(pageToPush.updatedAt)) {
        await _local.upsertNotebookPage(
          pageToPush.copyWith(syncStatus: SyncStatus.synced),
        );
      }
    } on StorageException catch (error) {
      _reportError('Notebook image upload failed: ${error.message}');
    } on PostgrestException catch (error) {
      _reportPostgrest('Notebook page sync failed', error);
    } catch (error) {
      debugPrint('[NotebookRepository] Page sync deferred: $error');
      if (manual) _reportError('Notebook page sync could not complete');
    }
  }

  Future<void> _uploadPendingImages(NotebookPage page) async {
    for (final element in page.elements.whereType<ImageElement>()) {
      if (element.storagePath == null || element.localPath == null) continue;
      final file = File(element.localPath!);
      await _assetUploader.ensureUploaded(element.storagePath!, file);
    }
  }

  Future<void> _pullRemoteNotebook(
    String pageId,
    String userId, {
    bool manual = false,
  }) async {
    bool canApply() =>
        _remote.auth.currentUser?.id == userId &&
        SyncPreferenceService.instance.canSync(manual: manual);
    void checkAccess() {
      if (!canApply()) throw StateError('Notebook sync paused');
    }

    checkAccess();
    final candidates = await _local.getNotebookPages(
      pageId,
      includeDeleted: true,
    );
    final notebookRow =
        await _remote
            .from('notebooks')
            .select()
            .eq('page_id', pageId)
            .maybeSingle();
    checkAccess();
    if (notebookRow == null) return;

    var remoteNotebook = Notebook.fromSupabaseMap(notebookRow);
    final localNotebook = await _local.getNotebook(pageId);
    if (remoteNotebook.importedPdfPath != null) {
      final localPdfPath = await _ensureFileCached(
        notebookId: pageId,
        storagePath: remoteNotebook.importedPdfPath!,
        filename: 'original.pdf',
      );
      remoteNotebook = remoteNotebook.copyWith(localPdfPath: localPdfPath);
    }
    if (localNotebook == null ||
        (localNotebook.syncStatus == SyncStatus.synced &&
            remoteNotebook.updatedAt.isAfter(localNotebook.updatedAt))) {
      checkAccess();
      await _local.upsertNotebook(remoteNotebook);
    }

    final rows = await readAllSyncRows(
      () => _remote.from('notebook_pages').select().eq('notebook_id', pageId),
      checkAccess: checkAccess,
    );
    final remoteIds = <String>{};
    for (final row in rows) {
      var remotePage = NotebookPage.fromSupabaseMap(row);
      remoteIds.add(remotePage.id);
      remotePage = await _cacheRemoteImages(remotePage);
      checkAccess();
      final localPage = await _local.getNotebookPage(remotePage.id);
      if (localPage == null ||
          (localPage.syncStatus == SyncStatus.synced &&
              (remotePage.revision > localPage.revision ||
                  (remotePage.revision == localPage.revision &&
                      remotePage.updatedAt.isAfter(localPage.updatedAt))))) {
        await _local.upsertNotebookPage(remotePage);
      }
    }

    for (final localPage in candidates) {
      if (localPage.syncStatus == SyncStatus.synced &&
          !remoteIds.contains(localPage.id)) {
        checkAccess();
        final existing =
            await _remote
                .from('notebook_pages')
                .select('id')
                .eq('notebook_id', pageId)
                .eq('id', localPage.id)
                .maybeSingle();
        checkAccess();
        if (existing == null) {
          await _local.deleteSyncedNotebookPageIfUnchanged(
            localPage,
            canApply: canApply,
          );
        }
      }
    }
  }

  Future<NotebookPage> _cacheRemoteImages(NotebookPage page) async {
    final cached = <NotebookElement>[];
    for (final element in page.elements) {
      if (element is ImageElement && element.storagePath != null) {
        final filename =
            '${element.assetId}${path.extension(element.storagePath!)}';
        final localPath = await _ensureFileCached(
          notebookId: page.notebookId,
          storagePath: element.storagePath!,
          filename: path.join('images', filename),
        );
        cached.add(element.copyWith(localPath: localPath));
      } else {
        cached.add(element);
      }
    }
    return page.copyWith(elements: cached);
  }

  Future<String?> _ensureFileCached({
    required String notebookId,
    required String storagePath,
    required String filename,
  }) async {
    try {
      final directory = await _notebookDirectory(notebookId);
      final file = File(path.join(directory.path, filename));
      if (await file.exists()) return file.path;
      await file.parent.create(recursive: true);
      final bytes = await _remote.storage
          .from(_storageBucket)
          .download(storagePath);
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (error) {
      debugPrint('[NotebookRepository] Cache download failed: $error');
      return null;
    }
  }

  Future<Directory> _notebookDirectory(String notebookId) async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(
      path.join(documents.path, 'jm_notes', 'notebooks', notebookId),
    );
    await directory.create(recursive: true);
    return directory;
  }

  Future<void> _markOrderSyncPending(String notebookId) async {
    final notebook = await _local.getNotebook(notebookId);
    if (notebook == null) return;
    await _local.upsertNotebook(
      notebook.copyWith(
        orderSyncPending: true,
        updatedAt: DateTime.now().toUtc(),
        syncStatus:
            notebook.syncStatus == SyncStatus.pendingCreate
                ? SyncStatus.pendingCreate
                : SyncStatus.pendingUpdate,
      ),
    );
  }

  Future<void> _emit(String pageId, {bool contentChanged = false}) async {
    final notebook = await _local.getNotebook(pageId);
    if (notebook == null) return;
    final pages = await _local.getNotebookPages(pageId);
    if (contentChanged) {
      final owner = await _local.getPageById(pageId);
      if (owner != null && owner.deletedAt == null) {
        await _pages.recordContentEdit(
          pageId: pageId,
          userId: owner.userId,
          modifiedAt: DateTime.now().toUtc(),
        );
      }
    }
    _controllers[pageId]?.add(
      NotebookSnapshot(notebook: notebook, pages: pages),
    );
  }

  void _removePageQueue(String pageId, Future<void> queued) {
    if (identical(_pagePushQueues[pageId], queued)) {
      _pagePushQueues.remove(pageId);
    }
  }

  void _removeSyncQueue(String pageId, Future<void> queued) {
    if (identical(_syncQueues[pageId], queued)) {
      _syncQueues.remove(pageId);
    }
  }

  void _reportPostgrest(String prefix, PostgrestException error) {
    _reportError(
      '$prefix (${error.code}): ${error.message}'
      '${error.hint == null ? '' : ' — ${error.hint}'}',
    );
  }

  void _reportError(String message) {
    debugPrint('[NotebookRepository] $message');
    _errorController.add(message);
  }
}
