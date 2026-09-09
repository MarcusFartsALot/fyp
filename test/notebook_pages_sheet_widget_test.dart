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
    ValueChanged<String>? onEditPage,
    ValueChanged<String>? onDeletePage,
    ValueChanged<String>? onChangeTemplate,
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
            onDeletePage: onDeletePage ?? (_) {},
            onChangeTemplate: onChangeTemplate ?? (_) {},
            onEditPage: onEditPage ?? (_) {},
            onAudioPressed: onAudioPressed,
          ),
        ),
      ),
    );
  }

  testWidgets('shows only Pages and Audio destinations with page thumbnails', (
    tester,
  ) async {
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

  testWidgets('add tile invokes the existing add-page operation', (
    tester,
  ) async {
    var addCount = 0;
    await pumpSheet(tester, onAddPage: () => addCount++);

    await tester.tap(find.byKey(const ValueKey('notebook_add_page_tile')));
    await tester.pump();
    expect(addCount, 1);
  });

  testWidgets(
    'holding an unselected page offers editing and deletion for that page',
    (tester) async {
      String? edited;
      await pumpSheet(tester, onEditPage: (id) => edited = id);
      await tester.longPress(
        find.byKey(const ValueKey('notebook_page_page-2')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit page'), findsOneWidget);
      expect(find.text('Delete page'), findsOneWidget);
      await tester.tap(find.text('Edit page'));
      await tester.pumpAndSettle();
      expect(edited, 'page-2');
    },
  );

  testWidgets(
    'page menu deletes the held page, not the previously selected page',
    (tester) async {
      String? deleted;
      await pumpSheet(tester, onDeletePage: (id) => deleted = id);
      await tester.longPress(
        find.byKey(const ValueKey('notebook_page_page-2')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete page'));
      await tester.pumpAndSettle();
      expect(deleted, 'page-2');
    },
  );

  testWidgets(
    'thumbnail options expose the same page-specific template action',
    (tester) async {
      String? changed;
      await pumpSheet(tester, onChangeTemplate: (id) => changed = id);
      await tester.tap(
        find.byKey(const ValueKey('notebook_page_options_page-2')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change paper template'));
      await tester.pumpAndSettle();
      expect(changed, 'page-2');
    },
  );

  testWidgets('holding the final page disables deletion', (tester) async {
    pages = [pages.first];
    await pumpSheet(tester);
    await tester.longPress(find.byKey(const ValueKey('notebook_page_page-1')));
    await tester.pumpAndSettle();
    final tile = tester.widget<ListTile>(
      find.ancestor(
        of: find.text('Delete page'),
        matching: find.byType(ListTile),
      ),
    );
    expect(tile.enabled, false);
    expect(
      find.text('Keep at least one page in your notebook'),
      findsOneWidget,
    );
  });
}
