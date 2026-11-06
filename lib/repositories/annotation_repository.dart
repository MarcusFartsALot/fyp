// lib/repositories/annotation_repository.dart
//
// Offline-first CRUD + sync for `public.annotations`.
//
// Differs from the folder/content repositories in one important way: annotations has
// no deleted_at column, so a delete is a real DELETE, not a soft-delete
// update. That also means the pull side has to detect deletions by absence
// (a synced local row whose id no longer appears in a remote SELECT was
// deleted elsewhere) rather than by reading a deleted_at flag.

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../data/annotation_model.dart';
import '../data/sync_status.dart';
import '../local/local_database.dart';
import '../services/connectivity_service.dart';
import '../services/manual_sync_selection.dart';
import '../services/sync_preference_service.dart';

class AnnotationRepository {
  static final AnnotationRepository _instance = AnnotationRepository._();
  factory AnnotationRepository() => _instance;
  AnnotationRepository._();

  final LocalDatabase _local = LocalDatabase.instance;
  final Uuid _uuid = const Uuid();
  SupabaseClient get _remote => Supabase.instance.client;

  final StreamController<List<Annotation>> _controller =
      StreamController<List<Annotation>>.broadcast();

  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  Future<void>? _syncInFlight;
  final Map<String, Future<void>> _annotationPushQueues = {};

  /// Broadcasts every annotation the current user has, across all pages.
  /// Page-scoped screens filter this downstream by page_id.
  Stream<List<Annotation>> watchAnnotations() => _controller.stream;

  Stream<String> get syncErrors => _errorController.stream;

  Future<void> _emit(String userId) async {
    _controller.add(await _local.getAnnotationsForUser(userId));
  }

  Future<void> loadInitial(String userId) async {
    await _emit(userId);
  }

  // ── Create ──────────────────────────────────────────────────────────────

  Future<Annotation> createAnnotation({
    required String userId,
    required String pageId,
    required String annotationType,
    String? content,
    Map<String, dynamic>? targetRange,
    String colorHex = kDefaultHighlightColor,
  }) async {
    if (!AnnotationType.values.contains(annotationType)) {
      throw ArgumentError.value(
        annotationType,
        'annotationType',
        'Expected highlight, comment, or bookmark',
      );
    }
    final now = DateTime.now().toUtc();
    final annotation = Annotation(
      id: _uuid.v4(),
      pageId: pageId,
      userId: userId,
      annotationType: annotationType,
      content: content,
      targetRange: targetRange,
      colorHex: colorHex,
      createdAt: now,
      updatedAt: now,
      syncStatus: SyncStatus.pendingCreate,
    );
    await _local.upsertAnnotation(annotation);
    await _emit(userId);
    unawaited(
      _queueLatestAnnotationPush(annotationId: annotation.id, userId: userId),
    );
    return annotation;
  }

  /// Creates a highlight or updates the existing highlight for the exact
  /// same document range. This keeps the Quill formatting and annotations
  /// table from accumulating duplicates when a user changes the color.
  Future<Annotation> saveHighlight({
    required String userId,
    required String pageId,
    required int start,
    required int end,
    required String content,
    required String colorHex,
  }) async {
    if (start < 0 || end <= start) {
      throw ArgumentError('A highlight requires a non-empty text range');
    }

    final annotations = await _local.getAnnotationsForPage(pageId);
    Annotation? existing;
    for (final annotation in annotations) {
      final range = annotation.targetRange;
      if (annotation.annotationType == AnnotationType.highlight &&
          range?['start'] == start &&
          range?['end'] == end) {
        existing = annotation;
        break;
      }
    }

    if (existing == null) {
      return createAnnotation(
        userId: userId,
        pageId: pageId,
        annotationType: AnnotationType.highlight,
        content: content,
        targetRange: {'start': start, 'end': end},
        colorHex: colorHex,
      );
    }

    final updated = existing.copyWith(
      content: content,
      targetRange: {'start': start, 'end': end},
      colorHex: colorHex,
      updatedAt: DateTime.now().toUtc(),
      syncStatus:
          existing.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    await _local.upsertAnnotation(updated);
    await _emit(userId);
    unawaited(
      _queueLatestAnnotationPush(annotationId: updated.id, userId: userId),
    );
    return updated;
  }

  // ── Edit ────────────────────────────────────────────────────────────────

  Future<void> editAnnotation(
    Annotation annotation, {
    String? content,
    Map<String, dynamic>? targetRange,
    String? colorHex,
  }) async {
    final updated = annotation.copyWith(
      content: content,
      targetRange: targetRange,
      colorHex: colorHex,
      updatedAt: DateTime.now().toUtc(),
      syncStatus:
          annotation.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    await _local.upsertAnnotation(updated);
    await _emit(annotation.userId);
    unawaited(
      _queueLatestAnnotationPush(
        annotationId: updated.id,
        userId: annotation.userId,
      ),
    );
  }

  // ── Delete ──────────────────────────────────────────────────────────────

  Future<void> deleteAnnotation(Annotation annotation) async {
    if (annotation.syncStatus == SyncStatus.pendingCreate) {
      await _local.deleteAnnotationRow(annotation.id);
      await _emit(annotation.userId);
      return;
    }

    // No deleted_at column remotely — this local flag just hides it from
    // getAnnotationsForPage/getAnnotationsForUser until the real DELETE
    // is confirmed, then the local row is dropped entirely.
    final now = DateTime.now().toUtc();
    final deleted = annotation.copyWith(
      deletedAt: now,
      updatedAt: now,
      syncStatus: SyncStatus.pendingDelete,
    );
    await _local.upsertAnnotation(deleted);
    await _emit(annotation.userId);
    unawaited(
      _queueLatestAnnotationPush(
        annotationId: deleted.id,
        userId: annotation.userId,
      ),
    );
  }

  // ── Sync ──────────────────────────────────────────────────────────────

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
      debugPrint('[AnnotationRepository] Background sync deferred: $error');
      if (manual || error is PostgrestException) {
        _errorController.add('Annotation sync could not complete');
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

    final pending = await _local.getPendingAnnotations(userId);
    for (final annotation in pending) {
      if (selection != null) {
        final page = await _local.getPageById(annotation.pageId);
        if (page == null || !selection.includesPage(page)) continue;
      }
      await _queueLatestAnnotationPush(
        annotationId: annotation.id,
        userId: userId,
        silent: true,
        manual: manual,
      );
    }
    await _pullRemote(userId, selection: selection);
    await _emit(userId);
  }

  Future<void> _queueLatestAnnotationPush({
    required String annotationId,
    required String userId,
    bool silent = false,
    bool manual = false,
  }) {
    final previous =
        _annotationPushQueues[annotationId] ?? Future<void>.value();

    Future<void> pushLatest() async {
      final latest = await _local.getAnnotationById(annotationId);
      if (latest == null || latest.syncStatus == SyncStatus.synced) return;
      await _pushAnnotation(
        latest,
        userId: userId,
        silent: silent,
        manual: manual,
      );
    }

    final queued = previous.then<void>(
      (_) => pushLatest(),
      onError: (_, __) => pushLatest(),
    );
    _annotationPushQueues[annotationId] = queued;
    unawaited(
      queued.then<void>(
        (_) {
          if (identical(_annotationPushQueues[annotationId], queued)) {
            _annotationPushQueues.remove(annotationId);
          }
        },
        onError: (_, __) {
          if (identical(_annotationPushQueues[annotationId], queued)) {
            _annotationPushQueues.remove(annotationId);
          }
        },
      ),
    );
    return queued;
  }

  Future<void> _pushAnnotation(
    Annotation annotation, {
    required String userId,
    bool silent = false,
    bool manual = false,
  }) async {
    if (!SyncPreferenceService.instance.canSync(manual: manual)) return;
    if (!ConnectivityService.instance.isOnlineNow &&
        !await ConnectivityService.instance.checkNow()) {
      return;
    }

    try {
      switch (annotation.syncStatus) {
        case SyncStatus.pendingCreate:
          await _remote
              .from('annotations')
              .upsert(annotation.toSupabaseInsertMap());
          break;
        case SyncStatus.pendingUpdate:
          await _remote
              .from('annotations')
              .update(annotation.toSupabaseUpdateMap())
              .eq('id', annotation.id);
          break;
        case SyncStatus.pendingDelete:
          // Real DELETE — annotations has no deleted_at to soft-delete via.
          await _remote.from('annotations').delete().eq('id', annotation.id);
          break;
        case SyncStatus.synced:
          return;
      }

      final latestLocal = await _local.getAnnotationById(annotation.id);
      if (annotation.syncStatus == SyncStatus.pendingDelete) {
        if (latestLocal != null &&
            !latestLocal.updatedAt.isAfter(annotation.updatedAt)) {
          await _local.deleteAnnotationRow(annotation.id);
        }
      } else if (latestLocal == null) {
        // A newly-created annotation can be deleted while its insert is in
        // flight. Remove the just-created remote row instead of resurrecting
        // it locally when that insert finishes.
        await _remote.from('annotations').delete().eq('id', annotation.id);
      } else if (!latestLocal.updatedAt.isAfter(annotation.updatedAt)) {
        await _local.upsertAnnotation(
          annotation.copyWith(syncStatus: SyncStatus.synced),
        );
      }
      if (!silent) await _emit(userId);
    } on PostgrestException catch (e) {
      final message =
          'Annotation sync failed (${e.code}): ${e.message}${e.hint != null ? ' — ${e.hint}' : ''}';
      debugPrint('[AnnotationRepository] $message');
      _errorController.add(message);
    } catch (e) {
      final message = 'Annotation sync failed: $e';
      debugPrint('[AnnotationRepository] $message');
      if (manual) _errorController.add('Annotation sync could not complete');
    }
  }

  Future<void> _pullRemote(
    String userId, {
    ManualSyncSelection? selection,
  }) async {
    final rows =
        await _remote.from('annotations').select().eq('user_id', userId)
            as List<dynamic>;

    final remoteIds = <String>{};
    for (final row in rows) {
      final remote = Annotation.fromSupabaseMap(row as Map<String, dynamic>);
      if (selection != null) {
        final page = await _local.getPageById(remote.pageId);
        if (page == null || !selection.includesPage(page)) continue;
      }
      remoteIds.add(remote.id);
      final local = await _local.getAnnotationById(remote.id);

      if (local == null) {
        await _local.upsertAnnotation(remote);
        continue;
      }
      if (local.syncStatus != SyncStatus.synced) continue;
      if (remote.updatedAt.isAfter(local.updatedAt)) {
        await _local.upsertAnnotation(remote);
      }
    }

    // No deleted_at to detect remote deletes with — instead, any locally
    // synced annotation whose id is missing from this fresh SELECT was
    // deleted on another device (or another session), so drop it here too.
    final syncedLocalIds =
        selection == null
            ? await _local.getSyncedAnnotationIds(userId)
            : {
              for (final annotation in await _local.getAnnotationsForUser(
                userId,
              ))
                if (annotation.syncStatus == SyncStatus.synced &&
                    await _annotationMatchesSelection(annotation, selection))
                  annotation.id,
            };
    final goneRemotely = syncedLocalIds.difference(remoteIds);
    for (final id in goneRemotely) {
      await _local.deleteAnnotationRow(id);
    }
  }

  Future<bool> _annotationMatchesSelection(
    Annotation annotation,
    ManualSyncSelection selection,
  ) async {
    final page = await _local.getPageById(annotation.pageId);
    return page != null && selection.includesPage(page);
  }
}
