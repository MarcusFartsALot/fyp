import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/pages/ocr_review_screen.dart';
import 'package:jm_notes/widgets/pages/ocr_image_preview.dart';

void main() {
  testWidgets('scan review preserves text and line breaks as read', (
    tester,
  ) async {
    const text = '# Label\nChapter 3: Heading\n\nsplit wor\nd\n3. 中文';
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: [quill.FlutterQuillLocalizations.delegate],
        home: OcrReviewScreen(text: text),
      ),
    );
    final editor = tester.widget<quill.QuillEditor>(
      find.byType(quill.QuillEditor),
    );
    expect(editor.controller.document.toDelta().toJson(), [
      {'insert': '$text\n'},
    ]);
  });

  testWidgets('canvas review corrects text with the correct insertion action', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: [quill.FlutterQuillLocalizations.delegate],
        home: OcrReviewScreen(
          text: 'Chinese 中文 and English',
          allowFormatting: false,
          actionLabel: 'Add text box',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add text box'), findsOneWidget);
    expect(find.byTooltip('Bold'), findsNothing);
    expect(
      find.text('Edit the text and headings, then add a movable text box'),
      findsOneWidget,
    );
    final editor = tester.widget<quill.QuillEditor>(
      find.byType(quill.QuillEditor),
    );
    expect(
      editor.controller.document.toPlainText(),
      contains('Chinese 中文 and English'),
    );
    await tester.tap(find.byTooltip('Heading level'));
    await tester.pumpAndSettle();
    expect(find.text('Heading 1'), findsOneWidget);
    expect(find.text('Heading 2'), findsOneWidget);
    await tester.tap(find.text('Heading 3'));
    await tester.pumpAndSettle();
    expect(
      editor.controller.document.toDelta().toJson().any(
        (op) => (op['attributes'] as Map?)?['header'] == 3,
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
  for (final dark in [false, true]) {
    testWidgets('review formatting stays editable on small phones dark=$dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          localizationsDelegates: const [
            quill.FlutterQuillLocalizations.delegate,
          ],
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.8),
            ),
            child: OcrReviewScreen(
              sourceImagePath: '/missing-original.png',
              text:
                  'Method 1: Delete a Page\n1. First instruction\n2. Next step',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(quill.QuillEditor), findsOneWidget);
      final editor = tester.widget<quill.QuillEditor>(
        find.byType(quill.QuillEditor),
      );
      final before = editor.controller.document.toDelta().toJson();
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('View scanned image'));
        await tester.tap(find.byTooltip('View scanned image'));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pumpAndSettle();
      expect(find.byType(OcrImagePreview), findsOneWidget);
      expect(find.text('Scanned image'), findsOneWidget);
      expect(find.text('Pinch or double-tap to zoom'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.fit, BoxFit.contain);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(editor.controller.document.toDelta().toJson(), before);
      editor.controller.updateSelection(
        const TextSelection(baseOffset: 0, extentOffset: 6),
        quill.ChangeSource.local,
      );
      await tester.tap(find.byTooltip('Bold'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Add below existing content'), findsOneWidget);
      expect(find.textContaining('OCR can misread'), findsNothing);
      expect(
        find.text('Edit the text and formatting, then add it to your note'),
        findsOneWidget,
      );
    });
  }
}
