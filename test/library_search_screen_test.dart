import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jm_notes/widgets/search/search_match_widgets.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/library_item.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/search/search_models.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/search/search_controller.dart';
import 'package:jm_notes/search/search_recognizer.dart';
import 'package:jm_notes/search/search_issue.dart';
import 'package:jm_notes/screens/search/library_search_screen.dart';
import 'package:jm_notes/services/notebook_export_service.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/library/library_browser.dart';
import 'package:jm_notes/widgets/library/library_preview.dart';
import 'search_test.dart'
    show
        MemorySearchSource,
        FakeSearchRecognizer,
        sampleSearchLibrary,
        searchDate;

void main() {
  final boundaryKey = GlobalKey();
  late MemorySearchSource source;
  late GoRouter router;
  late ProviderContainer container;

  Future<void> mount(
    WidgetTester tester, {
    bool dark = false,
    double scale = 1,
    Size size = const Size(390, 844),
    bool startHome = false,
    SearchLibrary Function()? library,
    FakeSearchRecognizer? recognizer,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    source = MemorySearchSource(build: library ?? sampleSearchLibrary);
    if (Platform.environment['SEARCH_PREVIEW'] == '1') {
      await tester.runAsync(() async {
        for (final family in ['Inter', 'Arial', 'Roboto', 'NotebookModern']) {
          await (FontLoader(family)..addFont(
            rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
          )).load();
        }
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
        final unit = sampleSearchLibrary().units.first;
        source.preview = await NotebookExportService().renderPage(
          unit.notebook!,
          unit.sheet!.copyWith(
            elements: const [
              TextElement(
                id: 'heading',
                x: .1,
                y: .15,
                width: .8,
                height: .12,
                zIndex: 1,
                text: 'Chapter 1',
                fontSize: 25,
                bold: true,
              ),
              TextElement(
                id: 'body',
                x: .1,
                y: .33,
                width: .8,
                height: .5,
                zIndex: 2,
                text:
                    'Image processing\n\nDigital images represent visual information as a grid of pixels.\n\nToday: restoration and filtering.',
                fontSize: 17,
              ),
            ],
          ),
          targetWidth: 360,
        );
      });
    }
    router = GoRouter(
      initialLocation: startHome ? '/home' : '/search',
      routes: [
        GoRoute(
          path: '/home',
          builder:
              (context, _) => Scaffold(
                body: LibraryBrowser(
                  userId: 'owner',
                  items: const [],
                  onOpen: (_) {},
                  onRename: (_) {},
                  onDelete: (_) {},
                  onFavourite: (_, __) async {},
                  onCreate: () {},
                  onRefresh: () async {},
                  onCloud: () {},
                  onProfile: () {},
                  onSearch: () => context.push('/search'),
                ),
              ),
        ),
        GoRoute(
          path: '/search',
          builder: (_, __) => const LibrarySearchScreen(userId: 'owner'),
        ),
        GoRoute(
          path: '/pages/:type/:id',
          builder:
              (_, state) =>
                  Scaffold(body: Text('Opened ${state.pathParameters['id']}')),
        ),
        GoRoute(
          path: '/folders/:id',
          builder:
              (_, state) =>
                  Scaffold(body: Text('Folder ${state.pathParameters['id']}')),
        ),
      ],
    );
    container = ProviderContainer(
      overrides: [
        searchSourceProvider.overrideWithValue(source),
        searchRecognizerProvider.overrideWithValue(
          recognizer ??
              FakeSearchRecognizer(result: const RecognitionResult([])),
        ),
        libraryPreviewProvider.overrideWith(
          (ref, key) async => LibraryPreviewData(
            image: key.type == 'notebook' ? source.preview : null,
            document:
                key.type == 'textdoc'
                    ? TextDocument(
                      pageId: key.pageId,
                      createdAt: searchDate,
                      updatedAt: searchDate,
                      contentDelta: [
                        {
                          'insert':
                              'Chapter notes\n\nThe foundations of image processing and restoration.\n',
                        },
                      ],
                    )
                    : null,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: RepaintBoundary(key: boundaryKey, child: child!),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> query(WidgetTester tester) async {
    await tester.enterText(
      find.byKey(const ValueKey('library-search-input')),
      'chapter',
    );
    await tester.pump(const Duration(milliseconds: 220));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (Platform.environment['SEARCH_PREVIEW'] != '1') return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('build/$name.png').writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('search has separate back and clear actions and returns home', (
    tester,
  ) async {
    await mount(tester, startHome: true);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(find.byType(LibrarySearchScreen), findsOneWidget);
    expect(find.text('Search documents and folders'), findsOneWidget);
    expect(find.byTooltip('Close search'), findsNothing);
    await query(tester);
    expect(
      tester.getCenter(find.byTooltip('Back')).dx,
      lessThan(
        tester.getCenter(find.byKey(const ValueKey('library-search-input'))).dx,
      ),
    );
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(find.byType(LibrarySearchScreen), findsOneWidget);
    expect(find.text('Find anything in your notes'), findsOneWidget);
    expect(find.byTooltip('Clear search'), findsNothing);
    // Clearing cancels any delayed query so old results cannot reappear.
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('Find anything in your notes'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Documents'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'search groups and highlights without overflow: dark=$dark scale=$scale',
        (tester) async {
          await mount(
            tester,
            dark: dark,
            scale: scale,
            size: const Size(320, 700),
          );
          await query(tester);
          expect(find.text('3 results · 2 matching pages'), findsOneWidget);
          expect(find.text('Titles'), findsOneWidget);
          expect(find.byType(SearchHighlightedText), findsWidgets);
          expect(tester.takeException(), isNull);
          await capture(tester, 'search-${dark ? 'dark' : 'light'}-$scale');
          final vertical =
              find
                  .byType(Scrollable)
                  .evaluate()
                  .where(
                    (e) =>
                        (e.widget as Scrollable).axisDirection ==
                        AxisDirection.down,
                  )
                  .first;
          await tester.scrollUntilVisible(
            find.text('Written Notes'),
            180,
            scrollable: find.byWidget(vertical.widget),
          );
          await tester.pumpAndSettle();
          await tester.drag(
            find.byWidget(vertical.widget),
            const Offset(0, -130),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await capture(
            tester,
            'search-matches-${dark ? 'dark' : 'light'}-$scale',
          );
          await tester.tap(find.text('p. 1'));
          await tester.pumpAndSettle();
          expect(find.text('Opened book'), findsOneWidget);
          // Search opens the existing workspace instead of pushing a second
          // copy of the shell Navigator onto the stack.
          expect(router.canPop(), isFalse);
          expect(container.read(searchDestinationProvider)?.sheetId, 'sheet-0');
        },
      );
    }
  }

  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets(
      'mixed-script TextDoc excerpts fit small screens at scale $scale',
      (tester) async {
        final item = LibraryItem.page(
          NotePage(
            id: 'mixed',
            userId: 'owner',
            pageType: PageType.textdoc,
            pageTitle: 'Test 🌼 中文研究 notes',
            createdAt: searchDate,
            updatedAt: searchDate,
          ),
        );
        await mount(
          tester,
          dark: true,
          scale: scale,
          size: const Size(320, 700),
          library:
              () => SearchLibrary(
                [item],
                [
                  SearchUnit(
                    item: item,
                    id: 'mixed-text',
                    number: 1,
                    fingerprint: 'mixed-v1',
                    text: const [
                      SearchText(
                        '有没有玩过 Roblox/CSGO/元气骑士 英文研究资料 🌼\n'
                        'Roblox Java Practical Exercise: Software Corrective Maintenance',
                      ),
                    ],
                  ),
                ],
              ),
        );
        for (final term in ['roblox', 'Test']) {
          await tester.enterText(
            find.byKey(const ValueKey('library-search-input')),
            term,
          );
          await tester.pump(const Duration(milliseconds: 220));
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await capture(tester, 'search-mixed-$scale');
        if (scale == 1) {
          await tester.enterText(
            find.byKey(const ValueKey('library-search-input')),
            'roblox',
          );
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('2 matches'));
          await tester.tap(find.text('2 matches'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('2'));
          await tester.pumpAndSettle();
          expect(container.read(searchDestinationProvider)?.occurrenceIndex, 1);
          expect(find.text('Opened mixed'), findsOneWidget);
        }
      },
    );
  }

  testWidgets('type filter narrows the results on a larger screen', (
    tester,
  ) async {
    await mount(tester, size: const Size(600, 900));
    await query(tester);
    final filter = find.widgetWithText(ChoiceChip, 'Notebooks (1)');
    await tester.ensureVisible(filter);
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.text('1 result · 2 matching pages'), findsOneWidget);
    expect(find.text('Folders'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'indexing details identify affected pages without misleading connection advice',
    (tester) async {
      await mount(
        tester,
        size: const Size(320, 700),
        scale: 2,
        recognizer: FakeSearchRecognizer(
          result: const RecognitionResult([], issues: [SearchIssue.appUpdate]),
        ),
      );
      expect(find.text('Search needs attention on 2 pages'), findsNothing);
      await query(tester);
      expect(find.text('Search needs attention on 2 pages'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      final vertical = find
          .byType(Scrollable)
          .evaluate()
          .firstWhere(
            (e) => (e.widget as Scrollable).axisDirection == AxisDirection.down,
          );
      await tester.scrollUntilVisible(
        find.text('See details'),
        180,
        scrollable: find.byWidget(vertical.widget),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('See details'));
      await tester.pumpAndSettle();
      expect(find.text('Search details'), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text(SearchIssue.appUpdate.message), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('thumbnail refreshes when delayed indexing finishes', (
    tester,
  ) async {
    final pending = Completer<RecognitionResult>();
    // Mount uses pumpAndSettle, so attach the pending operation after the initial
    // empty index settles, then publish already-searchable typed text.
    final recognizer = FakeSearchRecognizer(
      result: const RecognitionResult([]),
    );
    await mount(tester, recognizer: recognizer);
    await query(tester);
    source.entries.clear();
    recognizer.pending = pending.future;
    final work = container.read(librarySearchProvider('owner')).refresh();
    await tester.pump();
    final vertical =
        find
            .byType(Scrollable)
            .evaluate()
            .where(
              (e) =>
                  (e.widget as Scrollable).axisDirection == AxisDirection.down,
            )
            .first;
    await tester.scrollUntilVisible(
      find.text('p. 1'),
      170,
      scrollable: find.byWidget(vertical.widget),
    );
    await tester.pump();
    final before = source.previewReads;
    pending.complete(const RecognitionResult([]));
    await tester.pumpAndSettle();
    await work;
    expect(source.previewReads, greaterThan(before));
    expect(tester.takeException(), isNull);
  });
}
