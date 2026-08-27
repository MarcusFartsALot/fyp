import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/pages/textdoc_attachment_menu.dart';

void main() {
  testWidgets('TextDoc attachment menu shows all six actions in order',
      (tester) async {
    JMTextDocAttachmentAction? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 420,
              child: JMTextDocAttachmentMenu(
                onSelected: (action) => selected = action,
              ),
            ),
          ),
        ),
      ),
    );

    const labels = <String>[
      'Scan Text',
      'Scan Document Using OCR',
      'Take Photo or Video',
      'Choose Photo or Video',
      'Record Audio',
      'Attach File',
    ];
    for (final label in labels) {
      expect(find.text(label), findsOneWidget);
    }
    final yPositions = labels
        .map((label) => tester.getCenter(find.text(label)).dy)
        .toList(growable: false);
    expect(yPositions, orderedEquals([...yPositions]..sort()));

    await tester.tap(find.byKey(const ValueKey('attachment_scan_document')));
    expect(selected, JMTextDocAttachmentAction.scanDocument);
  });

  testWidgets('attachment menu uses the shared outlined surface',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: JMTextDocAttachmentMenu(onSelected: (_) {}),
        ),
      ),
    );

    final material =
        tester.widgetList<Material>(find.byType(Material)).firstWhere(
              (widget) => widget.shape is RoundedRectangleBorder,
            );
    final shape = material.shape! as RoundedRectangleBorder;
    expect(shape.side.width, 1);
    expect(shape.borderRadius, isNotNull);
  });
}
