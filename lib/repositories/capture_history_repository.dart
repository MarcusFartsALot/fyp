import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/ai_notes.dart';
import '../data/capture_history.dart';
import '../local/local_database.dart';
import '../services/capture_archive_store.dart';
import '../services/capture_sync_lock.dart';
import '../services/connectivity_service.dart';
import '../services/manual_sync_selection.dart';
import '../services/sync_preference_service.dart';

abstract interface class CaptureHistoryRemote {
  Future<void> save(CaptureHistory history, void Function() checkOwner);
}

class SupabaseCaptureHistoryRemote implements CaptureHistoryRemote {
  SupabaseCaptureHistoryRemote(this.client);
  final SupabaseClient client;

  @override
  Future<void> save(CaptureHistory history, void Function() checkOwner) async {
    checkOwner();
    final payload = history.payload;
    await client.from('capture_sessions').upsert({
      'id': history.id,
      'page_id': history.pageId,
      'device_type': payload['device_type'],
      'started_at': payload['started_at'],
      'ended_at': payload['ended_at'],
    });
    for (final source in history.sources) {
      checkOwner();
      final audio = source['kind'] == 'audio';
      final bucket = client.storage.from(
        audio ? 'audio-captures' : 'image-captures',
      );
      final path = source['storage_path'] as String;
      if (!path.startsWith(
            '${history.userId}/${history.pageId}/${history.id}/',
          ) ||
          path.split('/').any((s) => s == '..' || s == '.')) {
        throw StateError('Invalid capture storage path');
      }
      // A stable object key and row id make interrupted uploads retryable.
      final existing =
          await client
              .from(audio ? 'audio_captures' : 'image_captures')
              .select('storage_path,file_size_bytes')
              .eq('id', source['id'])
              .maybeSingle();
      checkOwner();
      if (existing == null ||
          existing['storage_path'] != path ||
          existing['file_size_bytes'] != source['file_size_bytes']) {
        await bucket.upload(
          path,
          File(source['local_path'] as String),
          fileOptions: FileOptions(
            upsert: true,
            contentType: source['mime_type'] as String,
          ),
        );
      }
      checkOwner();
      await client.from(audio ? 'audio_captures' : 'image_captures').upsert({
        'id': source['id'],
        'page_id': history.pageId,
        'capture_session_id': history.id,
        'storage_path': path,
        'file_size_bytes': source['file_size_bytes'],
        'mime_type': source['mime_type'],
        'sequence_order': source['sequence_order'],
        'captured_at': source['captured_at'],
        'processing_status': 'completed',
        if (audio) ...{
          'duration_seconds': source['duration_seconds'],
          'transcript_text': source['text'],
          // The legacy audio service does not return these values.
          'transcript_language': null, 'whisper_model': null,
        } else ...{
          'width_px': source['width_px'],
          'height_px': source['height_px'],
          'ocr_raw_text': source['text'],
          'source_type': source['kind'],
        },
      });
    }
    checkOwner();
    await client.rpc(
      'commit_capture_note',
      params: {
        'p_session_id': history.id,
        'p_page_id': history.pageId,
        'p_output': payload['raw_ai_output'],
        'p_content': payload['rich_text_content'],
        'p_model': payload['model_used'],
        'p_prompt': payload['prompt_version'],
      },
    );
    checkOwner();
  }
}

/// The editor commits this outbox in the same SQLite transaction as its notes.
/// Cloud retries run after parent documents sync, without blocking the editor.
class CaptureHistoryRepository {
  CaptureHistoryRepository({
    LocalDatabase? local,
    CaptureArchiveStore? store,
    CaptureHistoryRemote? remote,
    String? Function()? currentUser,
    Future<bool> Function()? online,
    bool Function(bool)? canSync,
  }) : _local = local ?? LocalDatabase.instance,
       _store = store ?? CaptureArchiveStore(),
       _remote = remote,
       _currentUser =
           currentUser ?? (() => Supabase.instance.client.auth.currentUser?.id),
       _online = online ?? ConnectivityService.instance.checkNow,
       _canSync =
           canSync ??
           ((manual) => SyncPreferenceService.instance.canSync(manual: manual));
  final LocalDatabase _local;
  final CaptureArchiveStore _store;
  final CaptureHistoryRemote? _remote;
  final String? Function() _currentUser;
  final Future<bool> Function() _online;
  final bool Function(bool) _canSync;

  Future<CaptureHistory?> stage(String userId, AiNotesResult? result) async {
    if (result == null || result.sources.isEmpty) return null;
    final id = CaptureHistory.sessionId(
      userId,
      result.documentId,
      result.jobId,
    );
    return await _local.getCaptureHistory(userId, id) ??
        await _store.stage(userId, result);
  }

  Future<void> discardUncommitted(CaptureHistory? history) async {
    if (history != null &&
        await _local.getCaptureHistory(history.userId, history.id) == null) {
      await _store.remove(history.userId, history.id);
    }
  }

  Future<bool> synchronize(
    String userId, {
    bool manual = false,
    ManualSyncSelection? selection,
  }) async {
    if (!_canSync(manual) || !await _online()) return true;
    void check() {
      if (_currentUser() != userId || !_canSync(manual)) {
        throw StateError('Capture sync paused');
      }
    }

    check();
    var success = true;
    for (final history in await _local.pendingCaptureHistory(userId)) {
      check();
      final page = await _local.getPageById(history.pageId);
      if (page == null ||
          page.userId != userId ||
          page.deletedAt != null ||
          (selection != null && !selection.includesPage(page))) {
        continue;
      }
      try {
        await CaptureSyncLock.run(history.pageId, () async {
          check();
          final current = await _local.getPageById(history.pageId);
          if (current == null ||
              current.userId != userId ||
              current.deletedAt != null) {
            return;
          }
          await (_remote ??
                  SupabaseCaptureHistoryRemote(Supabase.instance.client))
              .save(history, check);
          check();
          await _local.markCaptureHistorySynced(userId, history.id);
          await _store.remove(userId, history.id);
        });
      } catch (_) {
        // Retain the queue and source files. Reconnection/manual sync retries it.
        success = false;
      }
    }
    return success;
  }
}
