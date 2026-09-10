import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/repositories/notebook_repository.dart';
import 'package:jm_notes/screens/pages/quicknote/quicknote_editor_screen.dart';
import 'package:jm_notes/services/quicknote_canvas.dart';
import 'package:jm_notes/widgets/notebook/notebook_canvas.dart';
import 'package:jm_notes/widgets/pages/document_workspace.dart';

void main() {
  testWidgets('QuickNote opens notebook paper and the same annotation tools', (
    tester,
  ) async {
    final now = DateTime.utc(2026);
    final page = NotePage(
      id: 'quick',
      userId: 'user',
      pageType: PageType.quicknote,
      createdAt: now,
      updatedAt: now,
    );
    var id = 0;
    final snapshot = NotebookSnapshot(
      notebook: Notebook.empty(
        page.id,
        now,
        defaultPaperTemplate: PaperTemplate.ruledNarrow,
      ),
      pages: initialQuickNotePages(
        pageId: page.id,
        text: '',
        now: now,
        newId: () => 'id-${id++}',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notebookProvider(page).overrideWith((_) => Stream.value(snapshot)),
          notebookSyncErrorProvider.overrideWith((_) => const Stream.empty()),
        ],
        child: MaterialApp(home: QuickNoteEditorScreen(page: page)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DocumentHeader), findsOneWidget);
    expect(find.byType(NotebookCanvas), findsOneWidget);
    expect(find.text('Choose paper'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('notebook_read_only')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notebook_annotation_toolbar')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('notebook_all_tools')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
