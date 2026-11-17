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
                'explanation':
                    'Qwen scored higher on this source. It retained the order of the steps.',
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
        find.textContaining('Qwen scored higher'),
        150,
        scrollable:
            find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      expect(find.textContaining('Qwen scored higher'), findsOneWidget);
      final table = find.byType(Table);
      Finder cell(String label) =>
          find.descendant(of: table, matching: find.text(label));
      expect(
        tester.getCenter(cell('Qwen')).dx,
        lessThan(tester.getCenter(cell('BART')).dx),
      );
      expect(cell('Source consistency'), findsOneWidget);
      expect(cell('9.0 / 10'), findsOneWidget);
      expect(cell('8.0 / 10'), findsOneWidget);

      final method = find.text('How scores are calculated');
      await tester.ensureVisible(method);
      await tester.pumpAndSettle();
      await tester.tap(method);
      await tester.pumpAndSettle();
      expect(find.text('SummEval · Fabbri et al. (2021)'), findsOneWidget);
      expect(find.text('G-Eval · Liu et al. (2023)'), findsOneWidget);
      await tester.tap(method);
      await tester.pumpAndSettle();

      final summaryTitle = find.text('Qwen summary');
      await tester.scrollUntilVisible(
        summaryTitle,
        120,
        scrollable:
            find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
      );
      final summaryCard = find.ancestor(
        of: summaryTitle,
        matching: find.byType(Card),
      );
      expect(
        find.descendant(of: summaryCard, matching: find.text('9.0 / 10')),
        findsNothing,
      );
    },
  );

  testWidgets('same weighted total is explained on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AiNotesComparisonScreen(
          documentId: 'doc',
          userId: 'owner',
          title: 'Workshop',
          session: () => const AiNotesSession('owner', 'token'),
          pickImages: (_) async => 'Measure light and record the result.',
          pickRecordings: (_) async => null,
          summarizeWithBart: (_) async => 'Measure light.',
          summarizeWithQwen:
              (_) async => const AiNotesResult(
                jobId: 'job',
                documentId: 'doc',
                markdown: 'Measure light and record it.',
                sourceCount: 1,
              ),
          evaluate:
              (_) async => {
                'judge': 'Local judge',
                'winner': 'Tie',
                'explanation': 'Same total.',
                'ratings': {
                  'Qwen': {
                    'total': 8.0,
                    'faithfulness': 4,
                    'coverage': 4,
                    'clarity': 4,
                    'concision': 4,
                    'reason': 'Includes the recording step.',
                  },
                  'BART': {
                    'total': 8.0,
                    'faithfulness': 5,
                    'coverage': 3,
                    'clarity': 4,
                    'concision': 3,
                    'reason': 'Omits the recording step.',
                  },
                },
              },
        ),
      ),
    );
    await tester.tap(find.text('From images'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run comparison'));
    await tester.pumpAndSettle();
    final result = find.text('Same overall score');
    await tester.scrollUntilVisible(
      result,
      180,
      scrollable:
          find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
    );
    expect(result, findsOneWidget);
    expect(
      find.textContaining('Individual criteria can still differ'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
