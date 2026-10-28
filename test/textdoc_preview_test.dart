import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/data/textdoc_content.dart';
import 'package:jm_notes/widgets/library/textdoc_preview.dart';

void main() {
  final now = DateTime.utc(2026);
  final document = TextDocument(
    pageId: 'doc',
    createdAt: now,
    updatedAt: now,
    contentDelta: const [
      {'insert': 'Method 1'},
      {
        'insert': '\n',
        'attributes': {'header': 2},
      },
      {
        'insert': 'First',
        'attributes': {'bold': true},
      },
      {
        'insert': '\n',
        'attributes': {'list': 'ordered'},
      },
      {'insert': 'Second'},
      {
        'insert': '\n',
        'attributes': {'list': 'ordered'},
      },
    ],
  );
  for (final dark in [false, true]) {
    testWidgets(
      'preview preserves rich text, theme and read-only state dark=$dark',
      (tester) async {
        final theme = dark ? ThemeData.dark() : ThemeData.light();
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SizedBox(
                width: 100,
                height: 140,
                child: TextDocPreview(title: 'Test', document: document),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final surface = tester.widget<ColoredBox>(
          find.byKey(const ValueKey('textdoc_preview_surface')),
        );
        expect(surface.color, theme.scaffoldBackgroundColor);
        final editor = tester.widget<quill.QuillEditor>(
          find.byType(quill.QuillEditor),
        );
        expect(editor.controller.readOnly, isTrue);
        expect(editor.config.enableInteractiveSelection, isFalse);
        expect(
          editor.controller.document.toDelta().toJson(),
          document.contentDelta,
        );
        expect(
          tester.widget<Text>(find.text('Test')).style!.color,
          theme.colorScheme.onSurface,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SizedBox(
                width: 100,
                height: 140,
                child: TextDocPreview(
                  title: 'Renamed',
                  document: document.copyWith(
                    contentDelta: const [
                      {'insert': 'Updated body\n'},
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<quill.QuillEditor>(find.byType(quill.QuillEditor))
              .controller
              .document
              .toPlainText(),
          'Updated body\n',
        );
        expect(find.text('Renamed'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  test('invalid legacy delta uses the same plain-text fallback', () {
    expect(
      decodeTextDocContent([
        {'insert': 42},
      ], 'Saved words').toPlainText(),
      'Saved words\n',
    );
  });
}
