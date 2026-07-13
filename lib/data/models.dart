// lib/data/data.dart
// All data matching the Supabase schema exactly

// ── Enums ─────────────────────────────────────────────────────────────────

enum ProcessingStatus { pending, processing, completed, failed }

enum DeviceType { raybanMeta, manual, upload }

enum NoiseEnvironment { quiet, moderate, loud }

enum AnnotationType { highlight, comment, bookmark }

enum ExportFormat { pdf, docx, markdown, txt }

extension ProcessingStatusX on ProcessingStatus {
  String get value => switch (this) {
        ProcessingStatus.pending => 'pending',
        ProcessingStatus.processing => 'processing',
        ProcessingStatus.completed => 'completed',
        ProcessingStatus.failed => 'failed',
      };

  static ProcessingStatus fromString(String v) => switch (v) {
        'processing' => ProcessingStatus.processing,
        'completed' => ProcessingStatus.completed,
        'failed' => ProcessingStatus.failed,
        _ => ProcessingStatus.pending,
      };
}

// ── Profile ───────────────────────────────────────────────────────────────

class UserProfile {
  final String id;
  final String fullName;
  final String email;
  final String? mobilePhone;
  final String fontSize;
  final String layoutPreference;
  final String appLanguage;
  final bool highContrast;
  final bool reduceMotion;
  final DateTime createdAt;
  final DateTime updatedAt;

  const UserProfile({
    required this.id,
    required this.fullName,
    required this.email,
    this.mobilePhone,
    this.fontSize = 'medium',
    this.layoutPreference = 'standard',
    this.appLanguage = 'en',
    this.highContrast = false,
    this.reduceMotion = false,
    required this.createdAt,
    required this.updatedAt,
  });

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      id: map['id'] as String,
      fullName: map['full_name'] as String,
      email: map['email'] as String,
      mobilePhone: map['mobile_phone'] as String?,
      fontSize: map['font_size'] as String? ?? 'medium',
      layoutPreference: map['layout_preference'] as String? ?? 'standard',
      appLanguage: map['app_language'] as String? ?? 'en',
      highContrast: map['high_contrast'] as bool? ?? false,
      reduceMotion: map['reduce_motion'] as bool? ?? false,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'full_name': fullName,
        'email': email,
        if (mobilePhone != null) 'mobile_phone': mobilePhone,
        'font_size': fontSize,
        'layout_preference': layoutPreference,
        'app_language': appLanguage,
        'high_contrast': highContrast,
        'reduce_motion': reduceMotion,
      };

  UserProfile copyWith({
    String? fullName,
    String? mobilePhone,
    String? fontSize,
    String? layoutPreference,
    String? appLanguage,
    bool? highContrast,
    bool? reduceMotion,
  }) =>
      UserProfile(
        id: id,
        fullName: fullName ?? this.fullName,
        email: email,
        mobilePhone: mobilePhone ?? this.mobilePhone,
        fontSize: fontSize ?? this.fontSize,
        layoutPreference: layoutPreference ?? this.layoutPreference,
        appLanguage: appLanguage ?? this.appLanguage,
        highContrast: highContrast ?? this.highContrast,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
      );
}

// ── Notebook ──────────────────────────────────────────────────────────────

class Notebook {
  final String id;
  final String userId;
  final String name;
  final String? description;
  final String? parentId;
  final String? icon;
  final String colorHex;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  // computed
  final int pageCount;

  const Notebook({
    required this.id,
    required this.userId,
    required this.name,
    this.description,
    this.parentId,
    this.icon,
    this.colorHex = '#4F8EF7',
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.pageCount = 0,
  });

  factory Notebook.fromMap(Map<String, dynamic> map) {
    return Notebook(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      name: map['name'] as String,
      description: map['description'] as String?,
      parentId: map['parent_id'] as String?,
      icon: map['icon'] as String?,
      colorHex: map['color_hex'] as String? ?? '#4F8EF7',
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      pageCount: map['page_count'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'user_id': userId,
        'name': name,
        if (description != null) 'description': description,
        if (parentId != null) 'parent_id': parentId,
        if (icon != null) 'icon': icon,
        'color_hex': colorHex,
      };

  Notebook copyWith({
    String? name,
    String? description,
    String? icon,
    String? colorHex,
    int? pageCount,
  }) =>
      Notebook(
        id: id,
        userId: userId,
        name: name ?? this.name,
        description: description ?? this.description,
        parentId: parentId,
        icon: icon ?? this.icon,
        colorHex: colorHex ?? this.colorHex,
        deletedAt: deletedAt,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
        pageCount: pageCount ?? this.pageCount,
      );
}

// ── Page ──────────────────────────────────────────────────────────────────

class NotePage {
  final String id;
  final String notebookId;
  final String title;
  final int versionNumber;
  final bool isBookmarked;
  final ProcessingStatus processingStatus;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  // For display
  final String? notebookName;
  final String? notebookColorHex;

  const NotePage({
    required this.id,
    required this.notebookId,
    this.title = 'Untitled Session',
    this.versionNumber = 1,
    this.isBookmarked = false,
    this.processingStatus = ProcessingStatus.pending,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.notebookName,
    this.notebookColorHex,
  });

  factory NotePage.fromMap(Map<String, dynamic> map) {
    return NotePage(
      id: map['id'] as String,
      notebookId: map['notebook_id'] as String,
      title: map['title'] as String? ?? 'Untitled Session',
      versionNumber: map['version_number'] as int? ?? 1,
      isBookmarked: map['is_bookmarked'] as bool? ?? false,
      processingStatus: ProcessingStatusX.fromString(
        map['processing_status'] as String? ?? 'pending',
      ),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      notebookName: map['notebook_name'] as String?,
      notebookColorHex: map['notebook_color_hex'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'notebook_id': notebookId,
        'title': title,
        'version_number': versionNumber,
        'is_bookmarked': isBookmarked,
        'processing_status': processingStatus.value,
      };

  NotePage copyWith({
    String? title,
    bool? isBookmarked,
    ProcessingStatus? processingStatus,
  }) =>
      NotePage(
        id: id,
        notebookId: notebookId,
        title: title ?? this.title,
        versionNumber: versionNumber,
        isBookmarked: isBookmarked ?? this.isBookmarked,
        processingStatus: processingStatus ?? this.processingStatus,
        deletedAt: deletedAt,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
        notebookName: notebookName,
        notebookColorHex: notebookColorHex,
      );
}

// ── Structured Note ────────────────────────────────────────────────────────

class StructuredNote {
  final String id;
  final String pageId;
  final int versionNumber;
  final bool isCurrent;
  final String rawAiOutput;
  final Map<String, dynamic>? richTextContent;
  final String? modelUsed;
  final String? promptVersion;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const StructuredNote({
    required this.id,
    required this.pageId,
    this.versionNumber = 1,
    this.isCurrent = true,
    required this.rawAiOutput,
    this.richTextContent,
    this.modelUsed,
    this.promptVersion,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  factory StructuredNote.fromMap(Map<String, dynamic> map) {
    return StructuredNote(
      id: map['id'] as String,
      pageId: map['page_id'] as String,
      versionNumber: map['version_number'] as int? ?? 1,
      isCurrent: map['is_current'] as bool? ?? true,
      rawAiOutput: map['raw_ai_output'] as String,
      richTextContent: map['rich_text_content'] as Map<String, dynamic>?,
      modelUsed: map['model_used'] as String?,
      promptVersion: map['prompt_version'] as String?,
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

// ── Audio Capture ──────────────────────────────────────────────────────────

class AudioCapture {
  final String id;
  final String pageId;
  final String? captureSessionId;
  final String storagePath;
  final int? fileSizeBytes;
  final String mimeType;
  final String? transcriptText;
  final String? transcriptLanguage;
  final String? whisperModel;
  final int sequenceOrder;
  final DateTime capturedAt;
  final ProcessingStatus processingStatus;
  final int? durationSeconds;
  final DateTime createdAt;

  const AudioCapture({
    required this.id,
    required this.pageId,
    this.captureSessionId,
    required this.storagePath,
    this.fileSizeBytes,
    this.mimeType = 'audio/m4a',
    this.transcriptText,
    this.transcriptLanguage,
    this.whisperModel,
    this.sequenceOrder = 1,
    required this.capturedAt,
    this.processingStatus = ProcessingStatus.pending,
    this.durationSeconds,
    required this.createdAt,
  });

  factory AudioCapture.fromMap(Map<String, dynamic> map) {
    return AudioCapture(
      id: map['id'] as String,
      pageId: map['page_id'] as String,
      captureSessionId: map['capture_session_id'] as String?,
      storagePath: map['storage_path'] as String,
      fileSizeBytes: map['file_size_bytes'] as int?,
      mimeType: map['mime_type'] as String? ?? 'audio/m4a',
      transcriptText: map['transcript_text'] as String?,
      transcriptLanguage: map['transcript_language'] as String?,
      whisperModel: map['whisper_model'] as String?,
      sequenceOrder: map['sequence_order'] as int? ?? 1,
      capturedAt: DateTime.parse(map['captured_at'] as String),
      processingStatus: ProcessingStatusX.fromString(
        map['processing_status'] as String? ?? 'pending',
      ),
      durationSeconds: map['duration_seconds'] as int?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

// ── Image Capture ──────────────────────────────────────────────────────────

class ImageCapture {
  final String id;
  final String pageId;
  final String? captureSessionId;
  final String storagePath;
  final int? fileSizeBytes;
  final String mimeType;
  final int? widthPx;
  final int? heightPx;
  final String? ocrRawText;
  final Map<String, dynamic>? yoloMetadata;
  final int sequenceOrder;
  final DateTime capturedAt;
  final ProcessingStatus processingStatus;
  final DateTime createdAt;

  const ImageCapture({
    required this.id,
    required this.pageId,
    this.captureSessionId,
    required this.storagePath,
    this.fileSizeBytes,
    this.mimeType = 'image/jpeg',
    this.widthPx,
    this.heightPx,
    this.ocrRawText,
    this.yoloMetadata,
    this.sequenceOrder = 1,
    required this.capturedAt,
    this.processingStatus = ProcessingStatus.pending,
    required this.createdAt,
  });

  factory ImageCapture.fromMap(Map<String, dynamic> map) {
    return ImageCapture(
      id: map['id'] as String,
      pageId: map['page_id'] as String,
      captureSessionId: map['capture_session_id'] as String?,
      storagePath: map['storage_path'] as String,
      fileSizeBytes: map['file_size_bytes'] as int?,
      mimeType: map['mime_type'] as String? ?? 'image/jpeg',
      widthPx: map['width_px'] as int?,
      heightPx: map['height_px'] as int?,
      ocrRawText: map['ocr_raw_text'] as String?,
      yoloMetadata: map['yolo_metadata'] as Map<String, dynamic>?,
      sequenceOrder: map['sequence_order'] as int? ?? 1,
      capturedAt: DateTime.parse(map['captured_at'] as String),
      processingStatus: ProcessingStatusX.fromString(
        map['processing_status'] as String? ?? 'pending',
      ),
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

// ── Tag ───────────────────────────────────────────────────────────────────

class Tag {
  final String id;
  final String userId;
  final String name;
  final String colorHex;

  const Tag({
    required this.id,
    required this.userId,
    required this.name,
    this.colorHex = '#4F8EF7',
  });

  factory Tag.fromMap(Map<String, dynamic> map) {
    return Tag(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      name: map['name'] as String,
      colorHex: map['color_hex'] as String? ?? '#4F8EF7',
    );
  }

  Map<String, dynamic> toMap() => {
        'user_id': userId,
        'name': name,
        'color_hex': colorHex,
      };
}

// ── Annotation ────────────────────────────────────────────────────────────

class Annotation {
  final String id;
  final String pageId;
  final String? structuredNoteId;
  final String userId;
  final AnnotationType annotationType;
  final String? content;
  final Map<String, dynamic>? targetRange;
  final String colorHex;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Annotation({
    required this.id,
    required this.pageId,
    this.structuredNoteId,
    required this.userId,
    required this.annotationType,
    this.content,
    this.targetRange,
    this.colorHex = '#FFEB3B',
    required this.createdAt,
    required this.updatedAt,
  });

  factory Annotation.fromMap(Map<String, dynamic> map) {
    return Annotation(
      id: map['id'] as String,
      pageId: map['page_id'] as String,
      structuredNoteId: map['structured_note_id'] as String?,
      userId: map['user_id'] as String,
      annotationType: AnnotationType.values.firstWhere(
        (e) => e.name == map['annotation_type'],
        orElse: () => AnnotationType.highlight,
      ),
      content: map['content'] as String?,
      targetRange: map['target_range'] as Map<String, dynamic>?,
      colorHex: map['color_hex'] as String? ?? '#FFEB3B',
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}
