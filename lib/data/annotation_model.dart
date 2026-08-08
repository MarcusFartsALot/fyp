// lib/data/annotation_model.dart
//
// Local + remote representation of a row in `public.annotations`.
//
// annotation_type is a plain text column with a CHECK constraint (not an
// enum, unlike page_type), so these three values are given directly by the
// schema — no guessing needed: 'highlight', 'comment', 'bookmark'.
//
// IMPORTANT — unlike folders/pages, `annotations` has no `deleted_at`
// column, so deletes are real DELETEs, not soft-deletes. The local table
// adds a LOCAL-ONLY `deleted_at` column purely to support "pending delete,
// not yet confirmed" bookkeeping while offline — it is never sent to
// Supabase (see toSupabaseInsertMap/toSupabaseUpdateMap, neither of which
// reference it).

import 'dart:convert';
import 'sync_status.dart';

class AnnotationType {
  static const highlight = 'highlight';
  static const comment = 'comment';
  static const bookmark = 'bookmark';

  static const values = {highlight, comment, bookmark};
}

const String kDefaultHighlightColor = '#FFEB3B';

class Annotation {
  final String id;
  final String pageId;
  final String? structuredNoteId;
  final String userId;
  final String annotationType;
  final String? content;

  /// e.g. `{"start": 12, "end": 40}` — character offsets into the page's
  /// draft content_text. Null for whole-page annotations (comment/bookmark).
  final Map<String, dynamic>? targetRange;
  final String colorHex;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final SyncStatus syncStatus;

  const Annotation({
    required this.id,
    required this.pageId,
    this.structuredNoteId,
    required this.userId,
    required this.annotationType,
    this.content,
    this.targetRange,
    this.colorHex = kDefaultHighlightColor,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.synced,
  });

  bool get isPendingSync => syncStatus != SyncStatus.synced;

  // ── Supabase (public.annotations) ──────────────────────────────────────

  factory Annotation.fromSupabaseMap(Map<String, dynamic> map) {
    return Annotation(
      id: map['id'] as String,
      pageId: map['page_id'] as String,
      structuredNoteId: map['structured_note_id'] as String?,
      userId: map['user_id'] as String,
      annotationType: map['annotation_type'] as String,
      content: map['content'] as String?,
      targetRange: map['target_range'] == null
          ? null
          : Map<String, dynamic>.from(map['target_range'] as Map),
      colorHex: map['color_hex'] as String? ?? kDefaultHighlightColor,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      syncStatus: SyncStatus.synced,
    );
  }

  Map<String, dynamic> toSupabaseInsertMap() => {
        'id': id,
        'page_id': pageId,
        'structured_note_id': structuredNoteId,
        'user_id': userId,
        'annotation_type': annotationType,
        'content': content,
        'target_range': targetRange,
        'color_hex': colorHex,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  Map<String, dynamic> toSupabaseUpdateMap() => {
        'content': content,
        'target_range': targetRange,
        'color_hex': colorHex,
        'updated_at': updatedAt.toIso8601String(),
      };

  // ── Local SQLite (`annotations` table) ─────────────────────────────────

  factory Annotation.fromLocalMap(Map<String, dynamic> map) {
    return Annotation(
      id: map['id'] as String,
      pageId: map['page_id'] as String,
      structuredNoteId: map['structured_note_id'] as String?,
      userId: map['user_id'] as String,
      annotationType: map['annotation_type'] as String,
      content: map['content'] as String?,
      targetRange: map['target_range'] != null
          ? jsonDecode(map['target_range'] as String) as Map<String, dynamic>
          : null,
      colorHex: map['color_hex'] as String? ?? kDefaultHighlightColor,
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: SyncStatusX.fromString(map['sync_status'] as String?),
    );
  }

  Map<String, dynamic> toLocalMap() => {
        'id': id,
        'page_id': pageId,
        'structured_note_id': structuredNoteId,
        'user_id': userId,
        'annotation_type': annotationType,
        'content': content,
        'target_range': targetRange != null ? jsonEncode(targetRange) : null,
        'color_hex': colorHex,
        'deleted_at': deletedAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'sync_status': syncStatus.value,
      };

  Annotation copyWith({
    String? content,
    Map<String, dynamic>? targetRange,
    String? colorHex,
    DateTime? deletedAt,
    DateTime? updatedAt,
    SyncStatus? syncStatus,
  }) {
    return Annotation(
      id: id,
      pageId: pageId,
      structuredNoteId: structuredNoteId,
      userId: userId,
      annotationType: annotationType,
      content: content ?? this.content,
      targetRange: targetRange ?? this.targetRange,
      colorHex: colorHex ?? this.colorHex,
      deletedAt: deletedAt ?? this.deletedAt,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }
}
