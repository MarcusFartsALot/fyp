import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/pages/ocr_review_screen.dart';

void main() {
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
      editor.controller.updateSelection(
        const TextSelection(baseOffset: 0, extentOffset: 6),
        quill.ChangeSource.local,
      );
      await tester.tap(find.byTooltip('Bold'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Add below existing content'), findsOneWidget);
    });
  }
}
