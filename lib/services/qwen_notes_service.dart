import '../config/ai_notes_config.dart';
import '../data/ai_notes.dart';
import 'ai_notes_client.dart';
import 'ai_notes_connection.dart';

Future<AiNotesResult> summarizeTranscript({
  required String documentId,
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
    return await client.summarize(
      documentId: documentId,
      sources: [transcript],
    );
  } finally {
    await connection.close();
  }
}
