import 'sync_status.dart';

/// Values used by the `public.pages.page_type` enum.
class PageType {
  static const quicknote = 'quicknote';
  static const notebook = 'notebook';
  static const textdoc = 'textdoc';
}

/// Local and remote representation of `public.pages`.
///
/// Content is intentionally not stored here. It lives in the matching
/// one-to-one subtype table (`text_documents`, `quicknotes`, or `notebooks`).
class NotePage {
  final String id;
  final String? folderId;
  final String userId;
  final String pageType;
  final String? pageTitle;
  final String language;
  final String? color;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isBookmarked;
  final SyncStatus syncStatus;

  const NotePage({
    required this.id,
    this.folderId,
    required this.userId,
    required this.pageType,
    this.pageTitle,
    this.language = 'en',
    this.color,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.isBookmarked = false,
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

  factory NotePage.fromSupabaseMap(Map<String, dynamic> map) => NotePage(
        id: map['id'] as String,
        folderId: map['folder_id'] as String?,
        userId: map['user_id'] as String,
        pageType: map['page_type'] as String,
        pageTitle: map['page_title'] as String?,
        language: map['language'] as String? ?? 'en',
        color: map['color'] as String?,
        deletedAt: _dateTimeOrNull(map['deleted_at']),
        createdAt: _dateTime(map['created_at']),
        updatedAt: _dateTime(map['updated_at']),
        isBookmarked: map['is_bookmarked'] as bool? ?? false,
      );

  Map<String, dynamic> toSupabaseInsertMap() => {
        'id': id,
        'folder_id': folderId,
        'user_id': userId,
        'page_type': pageType,
        'page_title': pageTitle,
        'language': language,
        'color': color,
        'deleted_at': deletedAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'is_bookmarked': isBookmarked,
      };

  Map<String, dynamic> toSupabaseUpdateMap() => {
        'folder_id': folderId,
        'page_title': pageTitle,
        'language': language,
        'color': color,
        'deleted_at': deletedAt?.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'is_bookmarked': isBookmarked,
      };

  factory NotePage.fromLocalMap(Map<String, dynamic> map) => NotePage(
        id: map['id'] as String,
        folderId: map['folder_id'] as String?,
        userId: map['user_id'] as String,
        pageType: map['page_type'] as String,
        pageTitle: map['page_title'] as String?,
        language: map['language'] as String? ?? 'en',
        color: map['color'] as String?,
        deletedAt: _dateTimeOrNull(map['deleted_at']),
        createdAt: _dateTime(map['created_at']),
        updatedAt: _dateTime(map['updated_at']),
        isBookmarked: (map['is_bookmarked'] as int? ?? 0) == 1,
        syncStatus: SyncStatusX.fromString(map['sync_status'] as String?),
      );

  Map<String, dynamic> toLocalMap() => {
        'id': id,
        'folder_id': folderId,
        'user_id': userId,
        'page_type': pageType,
        'page_title': pageTitle,
        'language': language,
        'color': color,
        'deleted_at': deletedAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'is_bookmarked': isBookmarked ? 1 : 0,
        'sync_status': syncStatus.value,
      };

  NotePage copyWith({
    String? folderId,
    String? pageTitle,
    String? language,
    String? color,
    DateTime? deletedAt,
    DateTime? updatedAt,
    bool? isBookmarked,
    SyncStatus? syncStatus,
  }) =>
      NotePage(
        id: id,
        folderId: folderId ?? this.folderId,
        userId: userId,
        pageType: pageType,
        pageTitle: pageTitle ?? this.pageTitle,
        language: language ?? this.language,
        color: color ?? this.color,
        deletedAt: deletedAt ?? this.deletedAt,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        isBookmarked: isBookmarked ?? this.isBookmarked,
        syncStatus: syncStatus ?? this.syncStatus,
      );
}

DateTime _dateTime(Object? value) => DateTime.parse(value as String).toUtc();

DateTime? _dateTimeOrNull(Object? value) =>
    value == null ? null : DateTime.parse(value as String).toUtc();
