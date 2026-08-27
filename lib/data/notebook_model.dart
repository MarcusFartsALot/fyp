import 'sync_status.dart';

enum PaperTemplate { blank, dotted, squared, ruledNarrow, ruledWide }

extension PaperTemplateX on PaperTemplate {
  String get value => switch (this) {
        PaperTemplate.blank => 'blank',
        PaperTemplate.dotted => 'dotted_paper',
        PaperTemplate.squared => 'squared_paper',
        PaperTemplate.ruledNarrow => 'ruled_narrow',
        PaperTemplate.ruledWide => 'ruled_wide',
      };

  String get label => switch (this) {
        PaperTemplate.blank => 'Blank',
        PaperTemplate.dotted => 'Dotted',
        PaperTemplate.squared => 'Squared',
        PaperTemplate.ruledNarrow => 'Narrow ruled',
        PaperTemplate.ruledWide => 'Wide ruled',
      };

  static PaperTemplate fromString(String? value) => switch (value) {
        // `dotted` and `squared` were written by app/database versions before
        // the public.paper_template_enum labels were made explicit. Continue
        // accepting them so an offline row can be opened and rewritten using
        // the canonical value during its next local/remote upsert.
        'dotted_paper' || 'dotted' => PaperTemplate.dotted,
        'squared_paper' || 'squared' => PaperTemplate.squared,
        'ruled_narrow' => PaperTemplate.ruledNarrow,
        'ruled_wide' => PaperTemplate.ruledWide,
        _ => PaperTemplate.blank,
      };
}

enum NotebookOrientation { portrait, landscape }

extension NotebookOrientationX on NotebookOrientation {
  String get value => name;

  static NotebookOrientation fromString(String? value) => value == 'landscape'
      ? NotebookOrientation.landscape
      : NotebookOrientation.portrait;
}

/// Local and remote representation of `public.notebooks`.
class Notebook {
  const Notebook({
    required this.pageId,
    this.coverType,
    this.size,
    this.defaultPaperTemplate = PaperTemplate.blank,
    this.orientation = NotebookOrientation.portrait,
    this.importedPdfPath,
    this.importedPdfPageCount,
    this.localPdfPath,
    this.orderSyncPending = false,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.synced,
  });

  final String pageId;
  final String? coverType;
  final String? size;
  final PaperTemplate defaultPaperTemplate;
  final NotebookOrientation orientation;
  final String? importedPdfPath;
  final int? importedPdfPageCount;

  /// Device-only cached copy. Never included in a Supabase payload.
  final String? localPdfPath;

  /// Local-only flag indicating that remote page numbers need two-phase sync.
  final bool orderSyncPending;
  final DateTime createdAt;
  final DateTime updatedAt;
  final SyncStatus syncStatus;

  factory Notebook.empty(
    String pageId,
    DateTime now, {
    String? coverType,
    String? size,
    PaperTemplate defaultPaperTemplate = PaperTemplate.blank,
    NotebookOrientation orientation = NotebookOrientation.portrait,
  }) =>
      Notebook(
        pageId: pageId,
        coverType: coverType,
        size: size,
        defaultPaperTemplate: defaultPaperTemplate,
        orientation: orientation,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pendingCreate,
      );

  factory Notebook.fromSupabaseMap(Map<String, dynamic> map) => Notebook(
        pageId: map['page_id'] as String,
        coverType: map['cover_type'] as String?,
        size: map['size'] as String?,
        defaultPaperTemplate:
            PaperTemplateX.fromString(map['default_paper_template'] as String?),
        orientation:
            NotebookOrientationX.fromString(map['orientation'] as String?),
        importedPdfPath: map['imported_pdf_path'] as String?,
        importedPdfPageCount: map['imported_pdf_page_count'] as int?,
        createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      );

  Map<String, dynamic> toSupabaseUpsertMap() => {
        'page_id': pageId,
        'cover_type': coverType,
        'size': size,
        'default_paper_template': defaultPaperTemplate.value,
        'orientation': orientation.value,
        'imported_pdf_path': importedPdfPath,
        'imported_pdf_page_count': importedPdfPageCount,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Notebook.fromLocalMap(Map<String, dynamic> map) => Notebook(
        pageId: map['page_id'] as String,
        coverType: map['cover_type'] as String?,
        size: map['size'] as String?,
        defaultPaperTemplate:
            PaperTemplateX.fromString(map['default_paper_template'] as String?),
        orientation:
            NotebookOrientationX.fromString(map['orientation'] as String?),
        importedPdfPath: map['imported_pdf_path'] as String?,
        importedPdfPageCount: map['imported_pdf_page_count'] as int?,
        localPdfPath: map['local_pdf_path'] as String?,
        orderSyncPending: (map['order_sync_pending'] as int? ?? 0) == 1,
        createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
        syncStatus: SyncStatusX.fromString(map['sync_status'] as String?),
      );

  Map<String, dynamic> toLocalMap() => {
        'page_id': pageId,
        'cover_type': coverType,
        'size': size,
        'default_paper_template': defaultPaperTemplate.value,
        'orientation': orientation.value,
        'imported_pdf_path': importedPdfPath,
        'imported_pdf_page_count': importedPdfPageCount,
        'local_pdf_path': localPdfPath,
        'order_sync_pending': orderSyncPending ? 1 : 0,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'sync_status': syncStatus.value,
      };

  Notebook copyWith({
    String? coverType,
    String? size,
    PaperTemplate? defaultPaperTemplate,
    NotebookOrientation? orientation,
    String? importedPdfPath,
    int? importedPdfPageCount,
    String? localPdfPath,
    bool clearImportedPdf = false,
    bool? orderSyncPending,
    DateTime? updatedAt,
    SyncStatus? syncStatus,
  }) =>
      Notebook(
        pageId: pageId,
        coverType: coverType ?? this.coverType,
        size: size ?? this.size,
        defaultPaperTemplate: defaultPaperTemplate ?? this.defaultPaperTemplate,
        orientation: orientation ?? this.orientation,
        importedPdfPath:
            clearImportedPdf ? null : importedPdfPath ?? this.importedPdfPath,
        importedPdfPageCount: clearImportedPdf
            ? null
            : importedPdfPageCount ?? this.importedPdfPageCount,
        localPdfPath:
            clearImportedPdf ? null : localPdfPath ?? this.localPdfPath,
        orderSyncPending: orderSyncPending ?? this.orderSyncPending,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        syncStatus: syncStatus ?? this.syncStatus,
      );
}
