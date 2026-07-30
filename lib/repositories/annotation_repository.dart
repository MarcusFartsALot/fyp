// lib/repositories/annotation_repository.dart
//
// Offline-first CRUD + sync for `public.annotations`.
//
// Differs from Folder/PageRepository in one important way: annotations has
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

  /// Broadcasts every annotation the current user has, across all pages.
  /// Page-scoped screens filter this downstream by page_id.
  Stream<List<Annotation>> watchAnnotations() => _controller.stream;

  Stream<String> get syncErrors => _errorController.stream;

  Future<void> _emit(String userId) async {
    _controller.add(await _local.getAnnotationsForUser(userId));
  }

  Future<void> loadInitial(String userId) async {
    await _emit(userId);
    unawaited(syncAll(userId));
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
    unawaited(_pushAnnotation(annotation, userId: userId));
    return annotation;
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
      syncStatus: annotation.syncStatus == SyncStatus.pendingCreate
          ? SyncStatus.pendingCreate
          : SyncStatus.pendingUpdate,
    );
    await _local.upsertAnnotation(updated);
    await _emit(annotation.userId);
    unawaited(_pushAnnotation(updated, userId: annotation.userId));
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
      updatedAt: now,
      syncStatus: SyncStatus.pendingDelete,
    );
    await _local.upsertAnnotation(deleted);
    await _emit(annotation.userId);
    unawaited(_pushAnnotation(deleted, userId: annotation.userId));
  }

  // ── Sync ──────────────────────────────────────────────────────────────

  Future<void> syncAll(String userId) async {
    if (!await ConnectivityService.instance.checkNow()) return;

    final pending = await _local.getPendingAnnotations(userId);
    for (final annotation in pending) {
      await _pushAnnotation(annotation, userId: userId, silent: true);
    }
    await _pullRemote(userId);
    await _emit(userId);
  }

  Future<void> _pushAnnotation(
      Annotation annotation, {
        required String userId,
        bool silent = false,
      }) async {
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

      if (annotation.syncStatus == SyncStatus.pendingDelete) {
        await _local.deleteAnnotationRow(annotation.id);
      } else {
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
      _errorController.add(message);
    }
  }

  Future<void> _pullRemote(String userId) async {
    final rows =
    await _remote.from('annotations').select().eq('user_id', userId)
    as List<dynamic>;

    final remoteIds = <String>{};
    for (final row in rows) {
      final remote = Annotation.fromSupabaseMap(row as Map<String, dynamic>);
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
    final syncedLocalIds = await _local.getSyncedAnnotationIds(userId);
    final goneRemotely = syncedLocalIds.difference(remoteIds);
    for (final id in goneRemotely) {
      await _local.deleteAnnotationRow(id);
    }
  }
}