enum NotebookAudioTranscriptionStatus {
  notStarted,
  transcribing,
  completed,
  failed,
}

extension NotebookAudioTranscriptionStatusX
    on NotebookAudioTranscriptionStatus {
  String get value => switch (this) {
        NotebookAudioTranscriptionStatus.notStarted => 'not_started',
        NotebookAudioTranscriptionStatus.transcribing => 'transcribing',
        NotebookAudioTranscriptionStatus.completed => 'completed',
        NotebookAudioTranscriptionStatus.failed => 'failed',
      };

  static NotebookAudioTranscriptionStatus fromString(String? value) =>
      switch (value) {
        'transcribing' => NotebookAudioTranscriptionStatus.transcribing,
        'completed' => NotebookAudioTranscriptionStatus.completed,
        'failed' => NotebookAudioTranscriptionStatus.failed,
        _ => NotebookAudioTranscriptionStatus.notStarted,
      };
}

/// Device-local metadata for one Notebook audio clip.
///
/// Notebook audio currently has no matching Supabase table. Keeping this
/// model local avoids silently changing the team's backend contract while
/// still making recordings and completed Whisper transcripts durable.
class NotebookAudioRecording {
  const NotebookAudioRecording({
    required this.id,
    required this.notebookId,
    required this.title,
    required this.localPath,
    required this.durationMilliseconds,
    required this.sizeBytes,
    required this.createdAt,
    required this.updatedAt,
    this.transcript,
    this.transcribedAt,
    this.transcriptionStatus = NotebookAudioTranscriptionStatus.notStarted,
    this.transcriptionError,
  });

  static const int schemaVersion = 1;

  final String id;
  final String notebookId;
  final String title;
  final String localPath;
  final int durationMilliseconds;
  final int sizeBytes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? transcript;
  final DateTime? transcribedAt;
  final NotebookAudioTranscriptionStatus transcriptionStatus;
  final String? transcriptionError;

  Duration get duration => Duration(milliseconds: durationMilliseconds);

  bool get hasTranscript => transcript?.trim().isNotEmpty == true;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': schemaVersion,
        'id': id,
        'notebookId': notebookId,
        'title': title,
        'localPath': localPath,
        'durationMilliseconds': durationMilliseconds,
        'sizeBytes': sizeBytes,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'transcript': transcript,
        'transcribedAt': transcribedAt?.toUtc().toIso8601String(),
        'transcriptionStatus': transcriptionStatus.value,
        'transcriptionError': transcriptionError,
      };

  static NotebookAudioRecording? tryFromJson(Object? value) {
    if (value is! Map) return null;
    try {
      final json = Map<String, dynamic>.from(value);
      final createdAt = DateTime.parse(json['createdAt'] as String).toUtc();
      final updatedAt = DateTime.parse(json['updatedAt'] as String).toUtc();
      final transcribedAtValue = json['transcribedAt'] as String?;
      final status = NotebookAudioTranscriptionStatusX.fromString(
        json['transcriptionStatus'] as String?,
      );
      return NotebookAudioRecording(
        id: json['id'] as String,
        notebookId: json['notebookId'] as String,
        title: json['title'] as String,
        localPath: json['localPath'] as String,
        durationMilliseconds:
            (json['durationMilliseconds'] as num? ?? 0).toInt(),
        sizeBytes: (json['sizeBytes'] as num? ?? 0).toInt(),
        createdAt: createdAt,
        updatedAt: updatedAt,
        transcript: json['transcript'] as String?,
        transcribedAt: transcribedAtValue == null
            ? null
            : DateTime.parse(transcribedAtValue).toUtc(),
        // A process cannot still be transcribing after a cold restore. Treat
        // an interrupted request as failed so the UI can offer Retry.
        transcriptionStatus:
            status == NotebookAudioTranscriptionStatus.transcribing
                ? NotebookAudioTranscriptionStatus.failed
                : status,
        transcriptionError:
            status == NotebookAudioTranscriptionStatus.transcribing
                ? 'Transcription was interrupted. Please try again.'
                : json['transcriptionError'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  NotebookAudioRecording copyWith({
    String? title,
    int? durationMilliseconds,
    int? sizeBytes,
    DateTime? updatedAt,
    String? transcript,
    DateTime? transcribedAt,
    NotebookAudioTranscriptionStatus? transcriptionStatus,
    String? transcriptionError,
    bool clearTranscript = false,
    bool clearTranscriptionError = false,
  }) =>
      NotebookAudioRecording(
        id: id,
        notebookId: notebookId,
        title: title ?? this.title,
        localPath: localPath,
        durationMilliseconds:
            durationMilliseconds ?? this.durationMilliseconds,
        sizeBytes: sizeBytes ?? this.sizeBytes,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        transcript: clearTranscript ? null : transcript ?? this.transcript,
        transcribedAt:
            clearTranscript ? null : transcribedAt ?? this.transcribedAt,
        transcriptionStatus:
            transcriptionStatus ?? this.transcriptionStatus,
        transcriptionError: clearTranscriptionError
            ? null
            : transcriptionError ?? this.transcriptionError,
      );
}
