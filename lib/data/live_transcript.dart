enum AudioSourceType { phone, glasses }

class LiveTranscript {
  const LiveTranscript({
    required this.id,
    required this.userId,
    required this.title,
    required this.source,
    required this.createdAt,
    required this.durationSeconds,
    required this.language,
    required this.text,
    this.summary,
    this.noteId,
  });

  final String id;
  final String userId;
  final String title;
  final AudioSourceType source;
  final DateTime createdAt;
  final double durationSeconds;
  final String language;
  final String text;
  final String? summary;
  final String? noteId;

  Map<String, Object?> toMap() => {
    'id': id,
    'user_id': userId,
    'title': title,
    'source': source.name,
    'created_at': createdAt.toUtc().toIso8601String(),
    'duration_seconds': durationSeconds,
    'language': language,
    'transcript': text,
    'summary': summary,
    'note_id': noteId,
  };

  factory LiveTranscript.fromMap(Map<String, Object?> row) => LiveTranscript(
    id: row['id'] as String,
    userId: row['user_id'] as String,
    title: row['title'] as String,
    source: AudioSourceType.values.byName(row['source'] as String),
    createdAt: DateTime.parse(row['created_at'] as String),
    durationSeconds: (row['duration_seconds'] as num).toDouble(),
    language: row['language'] as String,
    text: row['transcript'] as String,
    summary: row['summary'] as String?,
    noteId: row['note_id'] as String?,
  );
}
