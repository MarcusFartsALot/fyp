import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/pages/editor_chrome.dart';

void main() {
  testWidgets('editor chrome exposes the requested top actions',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          appBar: JMEditorTopBar(
            onBack: () {},
            onUndo: () {},
            onRedo: () {},
            onShare: () {},
            onMenuSelected: (_) {},
            canUndo: true,
            canRedo: true,
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('editor_back')), findsOneWidget);
    expect(find.byKey(const ValueKey('editor_undo')), findsOneWidget);
    expect(find.byKey(const ValueKey('editor_redo')), findsOneWidget);
    expect(find.byKey(const ValueKey('editor_share')), findsOneWidget);
    expect(find.byKey(const ValueKey('editor_more')), findsOneWidget);
  });

  testWidgets('editor chrome supports a custom More menu without Share',
      (tester) async {
    var selected = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          appBar: JMEditorTopBar(
            onBack: () {},
            onUndo: () {},
            onRedo: () {},
            canUndo: false,
            canRedo: false,
            moreMenu: PopupMenuButton<String>(
              key: const ValueKey('editor_more'),
              tooltip: 'More options',
              onSelected: (_) => selected = true,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'settings',
                  child: Text('Notebook settings'),
                ),
              ],
              child: const SizedBox.square(
                dimension: 40,
                child: Icon(Icons.more_horiz_rounded),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('editor_share')), findsNothing);
    expect(find.byKey(const ValueKey('editor_more')), findsOneWidget);

    final actionGroup = tester.widget<Material>(
      find.byKey(const ValueKey('editor_share_more_group')),
    );
    final shape = actionGroup.shape! as RoundedRectangleBorder;
    expect(shape.side.style, BorderStyle.solid);

    await tester.tap(find.byKey(const ValueKey('editor_more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notebook settings'));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
  });

  testWidgets('annotation toolbar stays above a simulated keyboard',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(400, 800),
            viewInsets: EdgeInsets.only(bottom: 300),
          ),
          child: Scaffold(
            resizeToAvoidBottomInset: true,
            body: Column(
              children: [
                const Expanded(child: SizedBox()),
                JMEditorKeyboardToolbar(
                  mode: JMEditorToolbarMode.annotations,
                  keyboardVisible: true,
                  actions: [
                    JMEditorToolbarAction(
                      icon: Icons.edit_note,
                      tooltip: 'Annotations',
                      semanticKey: const ValueKey('editor_annotations_tab'),
                      onPressed: () {},
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final toolbar = find.byKey(const ValueKey('editor_toolbar_annotations'));
    expect(toolbar, findsOneWidget);
    expect(
        find.byKey(const ValueKey('editor_annotations_tab')), findsOneWidget);
    expect(tester.getBottomLeft(toolbar).dy, lessThanOrEqualTo(500));

    final container = tester.widget<Container>(toolbar);
    final decoration = container.decoration! as BoxDecoration;
    expect(decoration.border, isNotNull);
    expect(decoration.borderRadius, isNotNull);
  });
}
