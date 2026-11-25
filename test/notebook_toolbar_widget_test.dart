import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_ink_style.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/notebook/notebook_toolbar.dart';

void main() {
  testWidgets('navigation keeps Pages, Summarize Notes and Read Only in order', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: NotebookNavigationBar(
            readOnly: true,
            tool: NotebookTool.pen,
            pen: NotebookPenStyle.fountain,
            onPages: () => actions.add('pages'),
            onAskAi: () => actions.add('ai'),
            onToggleReadOnly: () => actions.add('mode'),
            onTools: () {},
            onCurrentTool: () {},
          ),
        ),
      ),
    );
    final pages = find.byKey(const ValueKey('notebook_pages_button'));
    final ai = find.byKey(const ValueKey('notebook_ask_ai'));
    final mode = find.byKey(const ValueKey('notebook_read_only'));
    expect(tester.getCenter(pages).dx, lessThan(tester.getCenter(ai).dx));
    expect(tester.getCenter(ai).dx, lessThan(tester.getCenter(mode).dx));
    expect(find.text('Read Only'), findsOneWidget);
    expect(find.byKey(const ValueKey('notebook_all_tools')), findsNothing);
    await tester.tap(pages);
    await tester.tap(ai);
    await tester.tap(mode);
    expect(actions, ['pages', 'ai', 'mode']);
  });

  testWidgets('tool buttons select and adjacent chevrons open settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final selected = <NotebookTool>[];
    final settings = <NotebookTool>[];
    var readOnly = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: NotebookToolbar(
            tool: NotebookTool.pen,
            pen: NotebookPenStyle.fountain,
            color: Colors.black,
            onReadOnly: () => readOnly = true,
            onToolChanged: selected.add,
            onToolSettings: settings.add,
            onThickness: () {},
            onColor: () {},
          ),
        ),
      ),
    );
    for (final tool in [
      NotebookTool.pen,
      NotebookTool.pencil,
      NotebookTool.highlighter,
    ]) {
      final button = find.byKey(ValueKey('notebook_tool_${tool.name}'));
      final chevron = find.byKey(
        ValueKey('notebook_tool_settings_${tool.name}'),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.ensureVisible(chevron);
      await tester.tap(chevron);
    }
    expect(selected, [
      NotebookTool.pen,
      NotebookTool.pencil,
      NotebookTool.highlighter,
    ]);
    expect(settings, selected);
    await tester.tap(find.byTooltip('Back to Read Only'));
    expect(readOnly, isTrue);
    expect(tester.takeException(), isNull);
  });
}
