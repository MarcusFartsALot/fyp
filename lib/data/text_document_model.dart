import 'dart:convert';

import 'sync_status.dart';

/// Local and remote representation of `public.text_documents`.
class TextDocument {
  final String pageId;
  final List<dynamic> contentDelta;
  final String plainText;
  final int revision;
  final DateTime createdAt;
  final DateTime updatedAt;
  final SyncStatus syncStatus;

  const TextDocument({
    required this.pageId,
    required this.contentDelta,
    this.plainText = '',
    this.revision = 1,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.synced,
  });

  factory TextDocument.empty(String pageId, DateTime now) => TextDocument(
        pageId: pageId,
        contentDelta: const [
          <String, dynamic>{'insert': '\n'}
        ],
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pendingCreate,
      );

  factory TextDocument.fromSupabaseMap(Map<String, dynamic> map) =>
      TextDocument(
        pageId: map['page_id'] as String,
        contentDelta: List<dynamic>.from(
          map['content_delta'] as List<dynamic>? ??
              const [
                <String, dynamic>{'insert': '\n'}
              ],
        ),
        plainText: map['plain_text'] as String? ?? '',
        revision: map['revision'] as int? ?? 1,
        createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      );

  Map<String, dynamic> toSupabaseUpsertMap() => {
        'page_id': pageId,
        'content_delta': contentDelta,
        'plain_text': plainText,
        'revision': revision,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory TextDocument.fromLocalMap(Map<String, dynamic> map) => TextDocument(
        pageId: map['page_id'] as String,
        contentDelta: List<dynamic>.from(
          jsonDecode(map['content_delta'] as String) as List<dynamic>,
        ),
        plainText: map['plain_text'] as String? ?? '',
        revision: map['revision'] as int? ?? 1,
        createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
        syncStatus: SyncStatusX.fromString(map['sync_status'] as String?),
      );

  Map<String, dynamic> toLocalMap() => {
        'page_id': pageId,
        'content_delta': jsonEncode(contentDelta),
        'plain_text': plainText,
        'revision': revision,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'sync_status': syncStatus.value,
      };

  TextDocument copyWith({
    List<dynamic>? contentDelta,
    String? plainText,
    int? revision,
    DateTime? updatedAt,
    SyncStatus? syncStatus,
  }) =>
      TextDocument(
        pageId: pageId,
        contentDelta: contentDelta ?? this.contentDelta,
        plainText: plainText ?? this.plainText,
        revision: revision ?? this.revision,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        syncStatus: syncStatus ?? this.syncStatus,
      );
}
