// lib/data/sync_status.dart
//
// Sync-status tracking shared by pages and their content rows.
// Folders use FolderSyncStatus in folder_model.dart.

enum SyncStatus { synced, pendingCreate, pendingUpdate, pendingDelete }

extension SyncStatusX on SyncStatus {
  String get value => name;

  static SyncStatus fromString(String? v) => SyncStatus.values.firstWhere(
    (e) => e.name == v,
    orElse: () => SyncStatus.synced,
  );
}
