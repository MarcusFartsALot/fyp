import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/notebook/notebook_pages_sheet.dart';

void main() {
  final now = DateTime.utc(2026, 8, 26);
  final notebook = Notebook.empty('note-1', now);
  late List<NotebookPage> pages;

  setUp(() {
    pages = [
      NotebookPage.paper(
        id: 'page-1',
        notebookId: 'note-1',
        pageNumber: 1,
        paperTemplate: PaperTemplate.blank,
        now: now,
      ),
      NotebookPage.paper(
        id: 'page-2',
        notebookId: 'note-1',
        pageNumber: 2,
        paperTemplate: PaperTemplate.ruledWide,
        now: now,
      ),
    ];
  });

  Future<void> pumpSheet(
    WidgetTester tester, {
    Future<void> Function(String)? onPageSelected,
    VoidCallback? onAddPage,
    VoidCallback? onAudioPressed,
  }) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: NotebookPagesSheet(
            notebook: notebook,
            pages: pages,
            currentPageId: 'page-1',
            onPageSelected: onPageSelected ?? (_) async {},
            onAddPage: onAddPage ?? () {},
            onReorderPages: () {},
            onDeletePage: () {},
            onChangeTemplate: () {},
            onAudioPressed: onAudioPressed,
          ),
        ),
      ),
    );
  }

  testWidgets('shows only Pages and Audio destinations with page thumbnails',
      (tester) async {
    await pumpSheet(tester, onAudioPressed: () {});

    expect(find.byTooltip('Pages'), findsOneWidget);
    expect(find.byTooltip('Recorded audio'), findsOneWidget);
    expect(find.text('Outline'), findsNothing);
    expect(find.byKey(const ValueKey('notebook_page_page-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('notebook_page_page-2')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notebook_add_page_tile')),
      findsOneWidget,
    );
  });

  testWidgets('switches page from a thumbnail', (tester) async {
    String? selectedId;
    await pumpSheet(
      tester,
      onPageSelected: (pageId) async {
        selectedId = pageId;
      },
    );

    await tester.tap(find.byKey(const ValueKey('notebook_page_page-2')));
    await tester.pump();
    expect(selectedId, 'page-2');
  });

  testWidgets('add tile invokes the existing add-page operation',
      (tester) async {
    var addCount = 0;
    await pumpSheet(tester, onAddPage: () => addCount++);

    await tester.tap(find.byKey(const ValueKey('notebook_add_page_tile')));
    await tester.pump();
    expect(addCount, 1);
  });
}
