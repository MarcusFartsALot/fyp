import 'package:uuid/uuid.dart';

/// Sources actually used by an accepted AI result, in input order.
/// Unknown hardware/model metadata remains null rather than being guessed.
class CaptureSource {
  const CaptureSource({
    required this.path,
    required this.text,
    required this.kind,
    required this.capturedAt,
    this.durationSeconds,
  });
  final String path, text, kind;
  final DateTime capturedAt;
  final int? durationSeconds;
  bool get isAudio => kind == 'audio';
}

class CaptureHistory {
  const CaptureHistory({
    required this.id,
    required this.userId,
    required this.pageId,
    required this.payload,
  });
  final String id, userId, pageId;
  final Map<String, dynamic> payload;

  static String sessionId(String userId, String pageId, String jobId) =>
      const Uuid().v5(Namespace.url.value, 'jm-capture:$userId:$pageId:$jobId');

  List<Map<String, dynamic>> get sources =>
      (payload['sources'] as List)
          .map((s) => Map<String, dynamic>.from(s as Map))
          .toList();
}
