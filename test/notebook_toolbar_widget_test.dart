import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/notebook/notebook_toolbar.dart';

void main() {
  testWidgets('notebook toolbar can move history actions to the top bar',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget toolbar({bool? showHistoryActions}) => MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: NotebookToolbar(
              tool: NotebookTool.pen,
              color: Colors.black,
              canUndo: true,
              canRedo: true,
              hasSelection: false,
              onToolChanged: (_) {},
              onColorChanged: (_) {},
              onUndo: () {},
              onRedo: () {},
              onDelete: () {},
              onZoomIn: () {},
              onZoomOut: () {},
              showHistoryActions: showHistoryActions ?? true,
            ),
          ),
        );

    await tester.pumpWidget(toolbar(showHistoryActions: false));
    expect(find.byTooltip('Undo'), findsNothing);
    expect(find.byTooltip('Redo'), findsNothing);
    expect(find.byTooltip('Zoom in'), findsOneWidget);

    await tester.pumpWidget(toolbar());
    expect(find.byTooltip('Undo'), findsOneWidget);
    expect(find.byTooltip('Redo'), findsOneWidget);
  });

  testWidgets('notebook toolbar exposes the pages panel below the top bar',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: NotebookToolbar(
            tool: NotebookTool.pen,
            color: Colors.black,
            canUndo: false,
            canRedo: false,
            hasSelection: false,
            onToolChanged: (_) {},
            onColorChanged: (_) {},
            onUndo: null,
            onRedo: null,
            onDelete: null,
            onZoomIn: () {},
            onZoomOut: () {},
            onPagesPressed: () => opened = true,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('notebook_pages_button')));
    expect(opened, isTrue);
    expect(find.byTooltip('Pages'), findsOneWidget);
  });
}
