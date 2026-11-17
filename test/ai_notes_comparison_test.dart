import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/ai_notes.dart';
import 'package:jm_notes/widgets/pages/ai_notes_comparison_screen.dart';

void main() {
  testWidgets(
    'both models get identical input and an evaluation retry reuses outputs',
    (tester) async {
      const input =
          'In the workshop, students measured light before recording results.';
      final requests = <String, String>{};
      final evaluations = <Map<String, Object?>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: AiNotesComparisonScreen(
            documentId: 'doc',
            userId: 'owner',
            title: 'Workshop',
            session: () => const AiNotesSession('owner', 'token'),
            pickImages: (_) async => null,
            pickRecordings: (_) async => '  $input  ',
            summarizeWithBart: (text) async {
              expect(requests.containsKey('BART'), isFalse);
              requests['BART'] = text;
              return 'Measure light first.';
            },
            summarizeWithQwen: (text) async {
              expect(requests.containsKey('Qwen'), isFalse);
              requests['Qwen'] = text;
              return const AiNotesResult(
                jobId: 'job',
                documentId: 'doc',
                markdown: 'Record results after measuring light.',
                sourceCount: 1,
                modelUsed: 'Qwen test model',
              );
            },
            evaluate: (payload) async {
              evaluations.add(payload);
              if (evaluations.length == 1) {
                throw const FormatException('Judge unavailable.');
              }
              return {
                'judge': 'Local judge',
                'winner': 'Qwen',
                'explanation': 'Qwen retained the order of the steps.',
                'ratings': {
                  for (final name in ['BART', 'Qwen'])
                    name: {
                      'total': name == 'Qwen' ? 9.0 : 8.0,
                      'faithfulness': 5,
                      'coverage': 4,
                      'clarity': 4,
                      'concision': 4,
                      'reason': 'The instructions are supported by the source.',
                    },
                },
              };
            },
          ),
        ),
      );
      await tester.tap(find.text('From recordings'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      final runButton = find.text('Run comparison');
      await tester.ensureVisible(runButton);
      await tester.tap(runButton);
      await tester.pumpAndSettle();
      expect(requests, {'BART': input, 'Qwen': input});
      final retry = find.text('Retry evaluation');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(evaluations, hasLength(2));
      expect(evaluations.first, evaluations.last);
      expect(
        evaluations.last.keys,
        unorderedEquals(['source', 'bart', 'qwen']),
      );
      expect(evaluations.last['source'], input);
      await tester.scrollUntilVisible(
        find.text('Qwen scored higher'),
        150,
        scrollable:
            find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      expect(find.text('Qwen scored higher'), findsOneWidget);
    },
  );
}
