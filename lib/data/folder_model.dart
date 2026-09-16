// lib/data/folder_model.dart
//
// Local + remote representation of a row in `public.folders`.
//
// IMPORTANT: the `folders` table has no `parent_id` column — folders are a
// single flat level by design, so a folder can never contain another folder.
// Do not add nesting support to this model without a matching migration.

import 'package:flutter/material.dart';

/// Whether a locally-held folder still needs to be pushed to Supabase.
enum FolderSyncStatus { synced, pendingCreate, pendingUpdate, pendingDelete }

extension FolderSyncStatusX on FolderSyncStatus {
  String get value => name;

  static FolderSyncStatus fromString(String? v) => FolderSyncStatus.values
      .firstWhere((e) => e.name == v, orElse: () => FolderSyncStatus.synced);
}

/// Named, pickable icons for folders. The string key is what gets persisted
/// (locally + remotely) in the `icon` column; the IconData is only used for
/// rendering.
const Map<String, IconData> kFolderIcons = {
  'folder': Icons.folder_rounded,
  'apple': Icons.apple_outlined,
  'work': Icons.work_rounded,
  'school': Icons.school_rounded,
  'star': Icons.star_rounded,
  'favorite': Icons.favorite_rounded,
  'book': Icons.menu_book_rounded,
  'home': Icons.home_rounded,
  'lightbulb': Icons.lightbulb_rounded,
};

/// Default color swatch offered when creating/editing a folder.
const List<String> kFolderColors = [
  '#4F8EF7', // Blue
  '#7C4DFF', // Purple
  '#00BCD4', // Cyan
  '#00C853', // Green
  '#FFAB00', // Amber
  '#B5432E', // Red
  '#FF5722', // Orange
  '#E91E63', // Pink
  '#607D8B', // Blue Grey
];

Color hexToColor(String hex) {
  final cleaned = hex.replaceFirst('#', '').padLeft(6, '0');
  return Color(int.parse('FF$cleaned', radix: 16));
}

class Folder {
  final String id;
  final String userId;
  final String folderName;
  final String? icon;
  final String? color;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final FolderSyncStatus syncStatus;
  final bool isFavourite;

  const Folder({
    required this.id,
    required this.userId,
    required this.folderName,
    this.icon,
    this.color,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = FolderSyncStatus.synced,
    this.isFavourite = false,
  });

  bool get isPendingSync => syncStatus != FolderSyncStatus.synced;

  IconData get displayIcon => kFolderIcons[icon] ?? Icons.folder_rounded;

  Color get displayColor => hexToColor(color ?? kFolderColors.first);

  // ── Supabase (public.folders) ──────────────────────────────────────────

  factory Folder.fromSupabaseMap(Map<String, dynamic> map) {
    return Folder(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      folderName: map['folder_name'] as String,
      icon: map['icon'] as String?,
      color: map['color'] as String?,
      deletedAt:
          map['deleted_at'] != null
              ? DateTime.parse(map['deleted_at'] as String).toUtc()
              : null,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      syncStatus: FolderSyncStatus.synced,
      isFavourite: map['is_favourite'] as bool? ?? false,
    );
  }

  /// Fields sent on first upload. `id`/`created_at`/`updated_at` are set
  /// explicitly (rather than left to server defaults) so the remote row
  /// ends up identical to the local row that created it.
  Map<String, dynamic> toSupabaseInsertMap() => {
    'deleted_at': deletedAt?.toIso8601String(),
    'id': id,
    'user_id': userId,
    'folder_name': folderName,
    'icon': icon,
    'color': color,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'is_favourite': isFavourite,
  };

  Map<String, dynamic> toSupabaseUpdateMap() => {
    'deleted_at': deletedAt?.toIso8601String(),
    'is_favourite': isFavourite,
    'folder_name': folderName,
    'icon': icon,
    'color': color,
    'updated_at': updatedAt.toIso8601String(),
  };

  // ── Local SQLite (`folders` table) ─────────────────────────────────────

  factory Folder.fromLocalMap(Map<String, dynamic> map) {
    return Folder(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      folderName: map['folder_name'] as String,
      icon: map['icon'] as String?,
      color: map['color'] as String?,
      deletedAt:
          map['deleted_at'] != null
              ? DateTime.parse(map['deleted_at'] as String)
              : null,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: FolderSyncStatusX.fromString(map['sync_status'] as String?),
      isFavourite: (map['is_favourite'] as int? ?? 0) == 1,
    );
  }

  Map<String, dynamic> toLocalMap() => {
    'is_favourite': isFavourite ? 1 : 0,
    'id': id,
    'user_id': userId,
    'folder_name': folderName,
    'icon': icon,
    'color': color,
    'deleted_at': deletedAt?.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'sync_status': syncStatus.value,
  };

  Folder copyWith({
    String? folderName,
    String? icon,
    String? color,
    DateTime? deletedAt,
    bool restoreFromTrash = false,
    DateTime? updatedAt,
    FolderSyncStatus? syncStatus,
    bool? isFavourite,
  }) {
    return Folder(
      id: id,
      userId: userId,
      folderName: folderName ?? this.folderName,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      deletedAt: restoreFromTrash ? null : deletedAt ?? this.deletedAt,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      isFavourite: isFavourite ?? this.isFavourite,
    );
  }
}
