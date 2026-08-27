import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/notebook/notebook_continuous_pages.dart';

void main() {
  final now = DateTime.utc(2026, 8, 26);

  List<NotebookPage> buildPages(int count) => List.generate(
        count,
        (index) => NotebookPage.paper(
          id: 'page-${index + 1}',
          notebookId: 'notebook-1',
          pageNumber: index + 1,
          paperTemplate: PaperTemplate.blank,
          now: now,
        ),
      );

  Future<void> pumpDocument(
    WidgetTester tester, {
    required List<NotebookPage> pages,
    required NotebookPageNavigationController controller,
    ValueChanged<String>? onVisiblePageChanged,
  }) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: NotebookContinuousPages(
            pages: pages,
            activePageId: pages.first.id,
            navigationController: controller,
            onVisiblePageChanged: onVisiblePageChanged,
            pageBuilder: (_, page, __) => Center(child: Text(page.id)),
          ),
        ),
      ),
    );
  }

  testWidgets('stacks every page in order with a visible gap', (tester) async {
    final controller = NotebookPageNavigationController();
    await pumpDocument(
      tester,
      pages: buildPages(3),
      controller: controller,
    );

    expect(
      find.byKey(const ValueKey('notebook_continuous_page_page-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('notebook_continuous_page_page-2'),
          skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('notebook_page_gap_0'), skipOffstage: false),
      findsOneWidget,
    );
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.maxScrollExtent, greaterThan(1200));
  });

  testWidgets('navigates to a selected page and reports it as visible',
      (tester) async {
    final visiblePages = <String>[];
    final controller = NotebookPageNavigationController();
    await pumpDocument(
      tester,
      pages: buildPages(3),
      controller: controller,
      onVisiblePageChanged: visiblePages.add,
    );

    final navigation = controller.animateToPage(
      'page-3',
      duration: const Duration(milliseconds: 1),
    );
    await tester.pumpAndSettle();
    await navigation;

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, greaterThan(600));
    expect(visiblePages.last, 'page-3');
  });

  testWidgets('newly appended page can be brought into view', (tester) async {
    final controller = NotebookPageNavigationController();
    final pages = buildPages(2);
    await pumpDocument(tester, pages: pages, controller: controller);

    final updatedPages = [...pages, ...buildPages(3).skip(2)];
    await pumpDocument(
      tester,
      pages: updatedPages,
      controller: controller,
    );
    final navigation = controller.animateToPage(
      'page-3',
      duration: const Duration(milliseconds: 1),
    );
    await tester.pumpAndSettle();
    await navigation;

    expect(find.text('page-3'), findsOneWidget);
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, greaterThan(600));
  });
}
