import 'package:flutter/widgets.dart';
import 'package:jm_notes/data/ai_notes.dart';
import 'package:jm_notes/widgets/pages/ai_notes_flow.dart';

class FakeAiNotesFlow extends AiNotesFlow {
  FakeAiNotesFlow({this.repeatDelivery = false}) : super(session: () => null);
  final bool repeatDelivery;
  final documents = <String>[];
  @override
  Future<void> run(
    BuildContext context, {
    required String documentId,
    bool isTextDocument = false,
    required String userId,
    required String title,
    required Future<void> Function(BuildContext, AiNotesResult) onSave,
  }) async {
    documents.add(documentId);
    final result = AiNotesResult(
      jobId: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
      documentId: documentId,
      sourceCount: 1,
      markdown:
          '# Workshop notes\n\n## Main idea\n- Keep important ideas\n- Review after the workshop\n',
    );
    await onSave(context, result);
    if (repeatDelivery && context.mounted) await onSave(context, result);
  }
}
