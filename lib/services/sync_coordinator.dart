import 'dart:async';

import '../repositories/annotation_repository.dart';
import '../repositories/folder_repository.dart';
import '../repositories/notebook_repository.dart';
import '../repositories/textdoc_repository.dart';
import 'connectivity_service.dart';
import 'manual_sync_selection.dart';

enum ManualSyncResult { completed, offline, alreadyRunning, failed }

/// Runs one user-requested synchronization pass across all local-first data.
class SyncCoordinator {
  bool _isRunning = false;

  Future<ManualSyncResult> synchronizeNow(
    String userId, {
    ManualSyncSelection? selection,
  }) async {
    if (_isRunning) return ManualSyncResult.alreadyRunning;
    if (!await ConnectivityService.instance.checkNow()) {
      return ManualSyncResult.offline;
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
      await folderRepository.syncAll(
        userId,
        manual: true,
        selection: selection,
      );
      // NotebookRepository also synchronizes the parent page/text content
      // repository before processing notebook-specific data and assets.
      await notebookRepository.syncAll(
        userId,
        manual: true,
        selection: selection,
      );
      await annotationRepository.syncAll(
        userId,
        manual: true,
        selection: selection,
      );
      if (failures.isNotEmpty) result = ManualSyncResult.failed;
    } catch (_) {
      result = ManualSyncResult.failed;
    } finally {
      await Future.wait(
          subscriptions.map((subscription) => subscription.cancel()));
      _isRunning = false;
    }
    return result;
  }
}
