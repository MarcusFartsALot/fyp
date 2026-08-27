import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/annotation_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/quicknote_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/screens/pages/quicknote/quicknote_editor_screen.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/common/jm_surface_card.dart';

void main() {
  testWidgets(
    'QuickNote uses an edge-to-edge canvas and the six-action attachment menu',
    (tester) async {
      final now = DateTime.utc(2026, 8, 25);
      final page = NotePage(
        id: 'quicknote-page',
        userId: 'user-1',
        pageType: PageType.quicknote,
        pageTitle: 'Daily ideas',
        createdAt: now,
        updatedAt: now,
      );
      final note = QuickNote(
        pageId: page.id,
        contentText: 'Keep the storage format plain text.',
        createdAt: now,
        updatedAt: now,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            quickNoteProvider(page.id).overrideWith((_) async => note),
            annotationsForPageProvider(page.id).overrideWith(
              (_) => Stream.value(const <Annotation>[]),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: QuickNoteEditorScreen(page: page),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final editor = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == 'Start writing...',
      );
      expect(editor, findsOneWidget);
      expect(
        find.ancestor(of: editor, matching: find.byType(JMSurfaceCard)),
        findsNothing,
      );

      expect(find.byKey(const ValueKey('editor_attachment')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('editor_attachment')));
      await tester.pumpAndSettle();

      expect(find.text('Scan Text'), findsOneWidget);
      expect(find.text('Scan Document Using OCR'), findsOneWidget);
      expect(find.text('Take Photo or Video'), findsOneWidget);
      expect(find.text('Choose Photo or Video'), findsOneWidget);
      expect(find.text('Record Audio'), findsOneWidget);
      expect(find.text('Attach File'), findsOneWidget);
    },
  );
}
