import '../data/live_transcript.dart';
import '../local/local_database.dart';

class LiveTranscriptRepository {
  LiveTranscriptRepository({
    required this.currentUserId,
    LocalDatabase? database,
  }) : _database = database ?? LocalDatabase.instance;
  final String? Function() currentUserId;
  final LocalDatabase _database;
  void _check(String userId) {
    if (currentUserId() != userId) {
      throw StateError('Account changed. Reopen Live Transcription.');
    }
  }

  Future<List<LiveTranscript>> list(String userId) async {
    _check(userId);
    final result = await _database.getLiveTranscripts(userId);
    _check(userId);
    return result;
  }

  Future<void> save(LiveTranscript transcript) async {
    _check(transcript.userId);
    if (transcript.text.trim().isEmpty || transcript.title.trim().isEmpty) {
      throw ArgumentError('Title and transcript cannot be empty.');
    }
    await _database.saveLiveTranscript(transcript);
    _check(transcript.userId);
  }

  Future<void> delete(String userId, String id) async {
    _check(userId);
    await _database.deleteLiveTranscript(userId, id);
    _check(userId);
  }
}
