import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_ink_style.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/notebook/notebook_tool_sheets.dart';

void main() {
  Future<void> open(
    WidgetTester tester,
    Widget sheet, {
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
        home: Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  onPressed: () => showNotebookSheet<void>(context, sheet),
                  child: const Text('Open'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'settings use the app foreground in light mode and scroll on small screens',
    (tester) async {
      await open(
        tester,
        NotebookToolSettingsSheet(
          tool: NotebookTool.pen,
          options: const NotebookToolOptions(),
          onChanged: (_) {},
        ),
        textScale: 1.3,
      );
      final title = find.text('Fountain Pen').first;
      expect(
        DefaultTextStyle.of(tester.element(title)).style.color,
        AppTheme.lightTheme.colorScheme.onSurface,
      );
      final width = find.text('Stroke width & style');
      await tester.ensureVisible(width);
      await tester.tap(width);
      await tester.pumpAndSettle();
      expect(find.text('Fountain Pen · Stroke'), findsOneWidget);
      await tester.ensureVisible(find.text('Dotted'));
      await tester.tap(find.text('Dotted'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('custom colors remain editable with the keyboard visible', (
    tester,
  ) async {
    var color = Colors.black;
    await open(
      tester,
      NotebookColorSheet(
        color: color,
        history: const [],
        onChanged: (value) => color = value,
      ),
    );
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('notebook_custom_color'));
    await tester.ensureVisible(input);
    await tester.enterText(input, '12zz!!');
    expect(color, Colors.black);
    await tester.enterText(input, '12ABEF');
    expect(color.toARGB32(), 0xFF12ABEF);
    await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
