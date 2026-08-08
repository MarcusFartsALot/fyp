import 'sync_status.dart';

/// Local and remote representation of `public.quicknotes`.
class QuickNote {
  final String pageId;
  final String contentText;
  final String? backgroundColor;
  final bool isPinned;
  final int revision;
  final DateTime createdAt;
  final DateTime updatedAt;
  final SyncStatus syncStatus;

  const QuickNote({
    required this.pageId,
    this.contentText = '',
    this.backgroundColor,
    this.isPinned = false,
    this.revision = 1,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.synced,
  });

  factory QuickNote.empty(String pageId, DateTime now) => QuickNote(
        pageId: pageId,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pendingCreate,
      );

  factory QuickNote.fromSupabaseMap(Map<String, dynamic> map) => QuickNote(
        pageId: map['page_id'] as String,
        contentText: map['content_text'] as String? ?? '',
        backgroundColor: map['background_color'] as String?,
        isPinned: map['is_pinned'] as bool? ?? false,
        revision: map['revision'] as int? ?? 1,
        createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      );

  Map<String, dynamic> toSupabaseUpsertMap() => {
        'page_id': pageId,
        'content_text': contentText,
        'background_color': backgroundColor,
        'is_pinned': isPinned,
        'revision': revision,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory QuickNote.fromLocalMap(Map<String, dynamic> map) => QuickNote(
        pageId: map['page_id'] as String,
        contentText: map['content_text'] as String? ?? '',
        backgroundColor: map['background_color'] as String?,
        isPinned: (map['is_pinned'] as int? ?? 0) == 1,
        revision: map['revision'] as int? ?? 1,
        createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
        syncStatus: SyncStatusX.fromString(map['sync_status'] as String?),
      );

  Map<String, dynamic> toLocalMap() => {
        'page_id': pageId,
        'content_text': contentText,
        'background_color': backgroundColor,
        'is_pinned': isPinned ? 1 : 0,
        'revision': revision,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'sync_status': syncStatus.value,
      };

  QuickNote copyWith({
    String? contentText,
    String? backgroundColor,
    bool? isPinned,
    int? revision,
    DateTime? updatedAt,
    SyncStatus? syncStatus,
  }) =>
      QuickNote(
        pageId: pageId,
        contentText: contentText ?? this.contentText,
        backgroundColor: backgroundColor ?? this.backgroundColor,
        isPinned: isPinned ?? this.isPinned,
        revision: revision ?? this.revision,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        syncStatus: syncStatus ?? this.syncStatus,
      );
}
