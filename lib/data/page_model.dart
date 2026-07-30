// lib/data/page_model.dart
//
// Local + remote representation of a row in `public.pages`, plus its 1:1
// `public.page_drafts` row — the actual editable body content. A page
// always belongs to exactly one folder (or none, if created loose) and
// always has exactly one draft, created alongside it.
//
// IMPORTANT — `page_type` is a Postgres enum (`USER-DEFINED` in the schema
// dump), so its exact accepted values aren't visible from the dump alone.
// The three values in [PageType] match the labels already used in the
// Home/Folder "create new" menus. If Supabase rejects a page with something
// like `invalid input value for enum page_type`, check the real values in
// Table Editor -> pages -> page_type column and update just these strings.

import 'dart:convert';
import 'sync_status.dart';

class PageType {
  static const quicknote = 'quicknote';
  static const notebook = 'notebook';
  static const textdoc = 'textdoc';
}

/// Matches the `paper_template` column's DB default.
const String kDefaultPaperTemplate = 'blank';

class NotePage {
  final String id;
  final String? folderId;
  final String userId;
  final String pageType;
  final int? pageNumber;
  final String? pageTitle;
  final String language;
  final String? coverType;
  final String? color;
  final String? size;
  final String? defaultPaperStyle;
  final String paperTemplate;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final SyncStatus syncStatus;

  const NotePage({
    required this.id,
    this.folderId,
    required this.userId,
    required this.pageType,
    this.pageNumber,
    this.pageTitle,
    this.language = 'en',
    this.coverType,
    this.color,
    this.size,
    this.defaultPaperStyle,
    this.paperTemplate = kDefaultPaperTemplate,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.synced,
  });

  bool get isPendingSync => syncStatus != SyncStatus.synced;

  String get displayTitle => (pageTitle == null || pageTitle!.trim().isEmpty)
      ? _defaultTitleFor(pageType)
      : pageTitle!;

  static String _defaultTitleFor(String type) => switch (type) {
    PageType.quicknote => 'Untitled Quicknote',
    PageType.textdoc => 'Untitled Document',
    PageType.notebook => 'Untitled Notebook',
    _ => 'Untitled',
  };

  // ── Supabase (public.pages) ────────────────────────────────────────────

  factory NotePage.fromSupabaseMap(Map<String, dynamic> map) {
    return NotePage(
      id: map['id'] as String,
      folderId: map['folder_id'] as String?,
      userId: map['user_id'] as String,
      pageType: map['page_type'] as String,
      pageNumber: map['page_number'] as int?,
      pageTitle: map['page_title'] as String?,
      language: map['language'] as String? ?? 'en',
      coverType: map['cover_type'] as String?,
      color: map['color'] as String?,
      size: map['size'] as String?,
      defaultPaperStyle: map['default_paper_style'] as String?,
      paperTemplate: map['paper_template'] as String? ?? kDefaultPaperTemplate,
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String).toUtc()
          : null,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      syncStatus: SyncStatus.synced,
    );
  }

  Map<String, dynamic> toSupabaseInsertMap() => {
    'id': id,
    'folder_id': folderId,
    'user_id': userId,
    'page_type': pageType,
    'page_number': pageNumber,
    'page_title': pageTitle,
    'language': language,
    'cover_type': coverType,
    'color': color,
    'size': size,
    'default_paper_style': defaultPaperStyle,
    'paper_template': paperTemplate,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  Map<String, dynamic> toSupabaseUpdateMap() => {
    'page_title': pageTitle,
    'color': color,
    'cover_type': coverType,
    'size': size,
    'default_paper_style': defaultPaperStyle,
    'paper_template': paperTemplate,
    'updated_at': updatedAt.toIso8601String(),
  };

  // ── Local SQLite (`pages` table) ───────────────────────────────────────

  factory NotePage.fromLocalMap(Map<String, dynamic> map) {
    return NotePage(
      id: map['id'] as String,
      folderId: map['folder_id'] as String?,
      userId: map['user_id'] as String,
      pageType: map['page_type'] as String,
      pageNumber: map['page_number'] as int?,
      pageTitle: map['page_title'] as String?,
      language: map['language'] as String? ?? 'en',
      coverType: map['cover_type'] as String?,
      color: map['color'] as String?,
      size: map['size'] as String?,
      defaultPaperStyle: map['default_paper_style'] as String?,
      paperTemplate: map['paper_template'] as String? ?? kDefaultPaperTemplate,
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
    'folder_id': folderId,
    'user_id': userId,
    'page_type': pageType,
    'page_number': pageNumber,
    'page_title': pageTitle,
    'language': language,
    'cover_type': coverType,
    'color': color,
    'size': size,
    'default_paper_style': defaultPaperStyle,
    'paper_template': paperTemplate,
    'deleted_at': deletedAt?.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'sync_status': syncStatus.value,
  };

  NotePage copyWith({
    String? pageTitle,
    String? color,
    String? coverType,
    String? size,
    String? defaultPaperStyle,
    String? paperTemplate,
    DateTime? deletedAt,
    DateTime? updatedAt,
    SyncStatus? syncStatus,
  }) {
    return NotePage(
      id: id,
      folderId: folderId,
      userId: userId,
      pageType: pageType,
      pageNumber: pageNumber,
      pageTitle: pageTitle ?? this.pageTitle,
      language: language,
      coverType: coverType ?? this.coverType,
      color: color ?? this.color,
      size: size ?? this.size,
      defaultPaperStyle: defaultPaperStyle ?? this.defaultPaperStyle,
      paperTemplate: paperTemplate ?? this.paperTemplate,
      deletedAt: deletedAt ?? this.deletedAt,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }
}

// ── PageDraft (public.page_drafts) — the actual editable body content ────
//
// One draft per page (page_id is the primary key). Created empty alongside
// the page and updated as the user types.

class PageDraft {
  final String pageId;
  final String contentText;
  final List<dynamic> drawingData;
  final DateTime updatedAt;
  final SyncStatus syncStatus;

  const PageDraft({
    required this.pageId,
    this.contentText = '',
    this.drawingData = const [],
    required this.updatedAt,
    this.syncStatus = SyncStatus.synced,
  });

  bool get isPendingSync => syncStatus != SyncStatus.synced;

  factory PageDraft.empty(String pageId, DateTime now) => PageDraft(
    pageId: pageId,
    contentText: '',
    drawingData: const [],
    updatedAt: now,
    syncStatus: SyncStatus.pendingCreate,
  );

  // ── Supabase (public.page_drafts) ──────────────────────────────────────

  factory PageDraft.fromSupabaseMap(Map<String, dynamic> map) {
    return PageDraft(
      pageId: map['page_id'] as String,
      contentText: map['content_text'] as String? ?? '',
      drawingData: (map['drawing_data'] as List<dynamic>?) ?? const [],
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      syncStatus: SyncStatus.synced,
    );
  }

  /// page_drafts has no separate insert-vs-update — page_id is the primary
  /// key, so every push is an upsert keyed on it.
  Map<String, dynamic> toSupabaseUpsertMap() => {
    'page_id': pageId,
    'content_text': contentText,
    'drawing_data': drawingData,
    'updated_at': updatedAt.toIso8601String(),
  };

  // ── Local SQLite (`page_drafts` table) ─────────────────────────────────
  // drawing_data is stored as a JSON-encoded TEXT column locally (sqflite
  // has no native jsonb type).

  factory PageDraft.fromLocalMap(Map<String, dynamic> map) {
    return PageDraft(
      pageId: map['page_id'] as String,
      contentText: map['content_text'] as String? ?? '',
      drawingData:
      jsonDecode(map['drawing_data'] as String? ?? '[]') as List<dynamic>,
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: SyncStatusX.fromString(map['sync_status'] as String?),
    );
  }

  Map<String, dynamic> toLocalMap() => {
    'page_id': pageId,
    'content_text': contentText,
    'drawing_data': jsonEncode(drawingData),
    'updated_at': updatedAt.toIso8601String(),
    'sync_status': syncStatus.value,
  };

  PageDraft copyWith({
    String? contentText,
    List<dynamic>? drawingData,
    DateTime? updatedAt,
    SyncStatus? syncStatus,
  }) {
    return PageDraft(
      pageId: pageId,
      contentText: contentText ?? this.contentText,
      drawingData: drawingData ?? this.drawingData,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }
}