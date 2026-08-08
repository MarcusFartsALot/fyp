// lib/data/sync_status.dart
//
// Generic sync-status tracking shared by pages, content rows, and annotations.
//
// Folder keeps its own FolderSyncStatus in folder_model.dart — left alone
// since it's already working and tested. This shared enum is for the new
// models added alongside pages/annotations, so we're not hand-copying the
// same four-value enum + extension three more times.

enum SyncStatus { synced, pendingCreate, pendingUpdate, pendingDelete }

extension SyncStatusX on SyncStatus {
  String get value => name;

  static SyncStatus fromString(String? v) => SyncStatus.values
      .firstWhere((e) => e.name == v, orElse: () => SyncStatus.synced);
}
