import 'dart:convert';

import 'notebook_element.dart';
import 'notebook_model.dart';
import 'sync_status.dart';

enum NotebookBackgroundType { paper, pdf }

extension NotebookBackgroundTypeX on NotebookBackgroundType {
  String get value => name;

  static NotebookBackgroundType fromString(String? value) => value == 'pdf'
      ? NotebookBackgroundType.pdf
      : NotebookBackgroundType.paper;
}

/// Local and remote representation of `public.notebook_pages`.
class NotebookPage {
  const NotebookPage({
    required this.id,
    required this.notebookId,
    required this.pageNumber,
    this.backgroundType = NotebookBackgroundType.paper,
    this.paperTemplate = PaperTemplate.blank,
    this.pdfPageNumber,
    this.canvasWidth = 1,
    this.canvasHeight = 1,
    this.elements = const [],
    this.revision = 1,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.synced,
  });

  final String id;
  final String notebookId;
  final int pageNumber;
  final NotebookBackgroundType backgroundType;
  final PaperTemplate? paperTemplate;
  final int? pdfPageNumber;
  final double canvasWidth;
  final double canvasHeight;
  final List<NotebookElement> elements;
  final int revision;

  /// Local-only marker used to synchronize hard deletes while offline.
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final SyncStatus syncStatus;

  factory NotebookPage.paper({
    required String id,
    required String notebookId,
    required int pageNumber,
    required PaperTemplate paperTemplate,
    required DateTime now,
  }) =>
      NotebookPage(
        id: id,
        notebookId: notebookId,
        pageNumber: pageNumber,
        paperTemplate: paperTemplate,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pendingCreate,
      );

  factory NotebookPage.pdf({
    required String id,
    required String notebookId,
    required int pageNumber,
    required int pdfPageNumber,
    required double canvasWidth,
    required double canvasHeight,
    required DateTime now,
  }) =>
      NotebookPage(
        id: id,
        notebookId: notebookId,
        pageNumber: pageNumber,
        backgroundType: NotebookBackgroundType.pdf,
        paperTemplate: null,
        pdfPageNumber: pdfPageNumber,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pendingCreate,
      );

  factory NotebookPage.fromSupabaseMap(Map<String, dynamic> map) =>
      NotebookPage(
        id: map['id'] as String,
        notebookId: map['notebook_id'] as String,
        pageNumber: map['page_number'] as int,
        backgroundType: NotebookBackgroundTypeX.fromString(
          map['background_type'] as String?,
        ),
        paperTemplate: map['paper_template'] == null
            ? null
            : PaperTemplateX.fromString(map['paper_template'] as String?),
        pdfPageNumber: map['pdf_page_number'] as int?,
        canvasWidth: (map['canvas_width'] as num? ?? 1).toDouble(),
        canvasHeight: (map['canvas_height'] as num? ?? 1).toDouble(),
        elements: _elementsFromValue(map['elements']),
        revision: map['revision'] as int? ?? 1,
        createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      );

  Map<String, dynamic> toSupabaseUpsertMap() => {
        'id': id,
        'notebook_id': notebookId,
        'page_number': pageNumber,
        'background_type': backgroundType.value,
        'paper_template': paperTemplate?.value,
        'pdf_page_number': pdfPageNumber,
        'canvas_width': canvasWidth,
        'canvas_height': canvasHeight,
        'elements': elements
            .map((element) => element.toJson(includeLocalData: false))
            .toList(),
        'revision': revision,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory NotebookPage.fromLocalMap(Map<String, dynamic> map) => NotebookPage(
        id: map['id'] as String,
        notebookId: map['notebook_id'] as String,
        pageNumber: map['page_number'] as int,
        backgroundType: NotebookBackgroundTypeX.fromString(
          map['background_type'] as String?,
        ),
        paperTemplate: map['paper_template'] == null
            ? null
            : PaperTemplateX.fromString(map['paper_template'] as String?),
        pdfPageNumber: map['pdf_page_number'] as int?,
        canvasWidth: (map['canvas_width'] as num? ?? 1).toDouble(),
        canvasHeight: (map['canvas_height'] as num? ?? 1).toDouble(),
        elements: _elementsFromValue(map['elements']),
        revision: map['revision'] as int? ?? 1,
        deletedAt: map['deleted_at'] == null
            ? null
            : DateTime.parse(map['deleted_at'] as String).toUtc(),
        createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
        syncStatus: SyncStatusX.fromString(map['sync_status'] as String?),
      );

  Map<String, dynamic> toLocalMap() => {
        'id': id,
        'notebook_id': notebookId,
        'page_number': pageNumber,
        'background_type': backgroundType.value,
        'paper_template': paperTemplate?.value,
        'pdf_page_number': pdfPageNumber,
        'canvas_width': canvasWidth,
        'canvas_height': canvasHeight,
        'elements': jsonEncode(
          elements.map((element) => element.toJson()).toList(),
        ),
        'revision': revision,
        'deleted_at': deletedAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'sync_status': syncStatus.value,
      };

  NotebookPage copyWith({
    int? pageNumber,
    NotebookBackgroundType? backgroundType,
    PaperTemplate? paperTemplate,
    int? pdfPageNumber,
    double? canvasWidth,
    double? canvasHeight,
    List<NotebookElement>? elements,
    int? revision,
    DateTime? deletedAt,
    DateTime? updatedAt,
    SyncStatus? syncStatus,
  }) =>
      NotebookPage(
        id: id,
        notebookId: notebookId,
        pageNumber: pageNumber ?? this.pageNumber,
        backgroundType: backgroundType ?? this.backgroundType,
        paperTemplate: paperTemplate ?? this.paperTemplate,
        pdfPageNumber: pdfPageNumber ?? this.pdfPageNumber,
        canvasWidth: canvasWidth ?? this.canvasWidth,
        canvasHeight: canvasHeight ?? this.canvasHeight,
        elements: elements ?? this.elements,
        revision: revision ?? this.revision,
        deletedAt: deletedAt ?? this.deletedAt,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        syncStatus: syncStatus ?? this.syncStatus,
      );
}

List<NotebookElement> _elementsFromValue(Object? value) {
  final List<dynamic> raw;
  if (value is String) {
    raw = jsonDecode(value) as List<dynamic>;
  } else if (value is List<dynamic>) {
    raw = value;
  } else {
    raw = const [];
  }
  return raw
      .whereType<Map>()
      .map((element) => NotebookElement.fromJson(
            Map<String, dynamic>.from(element),
          ))
      .toList(growable: false);
}
