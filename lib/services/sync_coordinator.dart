import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../repositories/annotation_repository.dart';
import '../repositories/folder_repository.dart';
import '../repositories/notebook_repository.dart';
import '../repositories/textdoc_repository.dart';
import '../repositories/capture_history_repository.dart';
import 'connectivity_service.dart';
import 'manual_sync_selection.dart';
import 'sync_preference_service.dart';

enum ManualSyncResult { completed, offline, alreadyRunning, failed }

/// Serializes automatic and manual synchronization across local-first data.
class SyncCoordinator {
  bool _isRunning = false;
  String? _pendingAutomaticUserId;

  Future<ManualSyncResult> synchronizeNow(
    String userId, {
    ManualSyncSelection? selection,
    bool manual = true,
  }) async {
    if (_isRunning) {
      if (!manual) _pendingAutomaticUserId = userId;
      return ManualSyncResult.alreadyRunning;
    }
    _isRunning = true;
    final folderRepository = FolderRepository();
    final textRepository = TextDocRepository();
    final notebookRepository = NotebookRepository();
    final annotationRepository = AnnotationRepository();
    final failures = <String>[];
    final subscriptions = <StreamSubscription<String>>[
      folderRepository.syncErrors.listen(failures.add),
      textRepository.syncErrors.listen(failures.add),
      notebookRepository.syncErrors.listen(failures.add),
      annotationRepository.syncErrors.listen(failures.add),
    ];
    var result = ManualSyncResult.completed;
    try {
      if (!SyncPreferenceService.instance.canSync(manual: manual)) {
        return ManualSyncResult.completed;
      }
      if (!await ConnectivityService.instance.checkNow()) {
        return ManualSyncResult.offline;
      }
      final auth = Supabase.instance.client.auth;
      if (auth.currentUser?.id != userId) return ManualSyncResult.failed;
      // A saved session permits local work offline, but cloud requests require
      // a current token. Failure here leaves SQLite and its pending flags intact.
      if (auth.currentSession?.isExpired == true) await auth.refreshSession();
      if (auth.currentUser?.id != userId) return ManualSyncResult.failed;
      await folderRepository.syncAll(
        userId,
        manual: manual,
        selection: selection,
      );
      if (auth.currentUser?.id != userId) return ManualSyncResult.failed;
      // NotebookRepository also synchronizes the parent page/text content
      // repository before processing notebook-specific data and assets.
      await notebookRepository.syncAll(
        userId,
        manual: manual,
        selection: selection,
      );
      if (auth.currentUser?.id != userId) return ManualSyncResult.failed;
      await annotationRepository.syncAll(
        userId,
        manual: manual,
        selection: selection,
      );
      if (!await CaptureHistoryRepository().synchronize(
        userId,
        manual: manual,
        selection: selection,
      )) {
        result = ManualSyncResult.failed;
      }
      if (failures.isNotEmpty) result = ManualSyncResult.failed;
    } catch (_) {
      result = ManualSyncResult.failed;
    } finally {
      await Future.wait(
        subscriptions.map((subscription) => subscription.cancel()),
      );
      _isRunning = false;
      final pendingUser = _pendingAutomaticUserId;
      _pendingAutomaticUserId = null;
      if (pendingUser != null) {
        unawaited(synchronizeNow(pendingUser, manual: false));
      }
    }
    return result;
  }
}
