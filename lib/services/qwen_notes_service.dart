import '../config/ai_notes_config.dart';
import '../data/ai_notes.dart';
import 'ai_notes_client.dart';
import 'ai_notes_connection.dart';

Future<AiNotesResult> summarizeTranscript({
  required String documentId,
  required String title,
  required String text,
  required String userId,
  required AiNotesSession? Function() session,
}) async {
  final transcript = text.trim();
  if (transcript.isEmpty || transcript.length > 120000) {
    throw const AiNotesException(
      'Choose recordings with up to 120,000 characters of transcript text.',
    );
  }
  final connection = AiNotesConnection(
    createClient:
        (endpoint) => AiNotesClient(
          endpoint: endpoint,
          ownerId: userId,
          session: session,
        ),
  );
  try {
    final client = await connection.connect(
      await AiNotesConfig.loadEndpoints(),
    );
    // Keep each transport segment within the image API's per-source limit.
    final parts = <String>[];
    for (var offset = 0; offset < transcript.length;) {
      var end = (offset + 40000).clamp(0, transcript.length);
      if (end < transcript.length) {
        final boundary = transcript.lastIndexOf(RegExp(r'\s'), end - 1);
        if (boundary > offset) end = boundary + 1;
      }
      parts.add(transcript.substring(offset, end));
      offset = end;
    }
    return await client.summarize(
      documentId: documentId,
      title: title,
      sources: parts,
    );
  } finally {
    await connection.close();
  }
}
