import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/library_item.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/widgets/library/library_browser.dart';
import 'package:jm_notes/widgets/library/library_preview.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/screens/home/home_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final date = DateTime.utc(2026, 9, 9);
  final initial = [
    LibraryItem.page(
      NotePage(
        id: 'q',
        userId: 'owner',
        pageType: PageType.quicknote,
        pageTitle: 'Lecture notes',
        createdAt: date,
        updatedAt: date,
      ),
    ),
    LibraryItem.page(
      NotePage(
        id: 'n',
        userId: 'owner',
        pageType: PageType.notebook,
        pageTitle: 'Research notebook',
        createdAt: date,
        updatedAt: date,
        isFavourite: true,
      ),
    ),
    LibraryItem.page(
      NotePage(
        id: 't',
        userId: 'owner',
        pageType: PageType.textdoc,
        pageTitle: 'Project proposal',
        createdAt: date,
        updatedAt: date,
      ),
    ),
    LibraryItem.folder(
      Folder(
        id: 'f',
        userId: 'owner',
        folderName: 'University',
        createdAt: date,
        updatedAt: date,
        color: '#4F8EF7',
      ),
    ),
  ];
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> mount(
    WidgetTester tester, {
    bool favourites = false,
    String userId = 'owner',
    double scale = 1,
    bool dark = false,
    String? folderName,
    Size size = const Size(390, 844),
    ValueChanged<LibraryItem>? open,
    Future<void> Function(LibraryItem, bool)? star,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryPreviewProvider.overrideWith(
            (ref, key) async => LibraryPreviewData(
              document:
                  key.type == PageType.textdoc
                      ? TextDocument(
                        pageId: key.pageId,
                        createdAt: date,
                        updatedAt: date,
                        contentDelta: [
                          {'insert': 'Exploring a better way to learn.\n'},
                          {
                            'insert': {
                              'jm_notes_table': {
                                'id': 'table',
                                'rows': [
                                  ['Topic', 'Status'],
                                  ['Research', 'In progress'],
                                ],
                              },
                            },
                          },
                        ],
                      )
                      : null,
            ),
          ),
        ],
        child: RepaintBoundary(
          key: const ValueKey('preview'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
            home: Scaffold(
              body: LibraryBrowser(
                key: ValueKey(userId),
                userId: userId,
                items: folderName == null ? initial : [],
                folderName: folderName,
                onBack: folderName == null ? null : () {},
                folderActions:
                    folderName == null
                        ? null
                        : IconButton(
                          tooltip: 'Folder actions',
                          onPressed: () {},
                          icon: const Icon(Icons.more_horiz_rounded),
                        ),
                favouritesOnly: favourites,
                profileName: 'Marcus',
                onOpen: open ?? (_) {},
                onRename: (_) {},
                onDelete: (_) {},
                onFavourite: star ?? (_, __) async {},
                onCreate: () {},
                onRefresh: () async {},
                onCloud: () {},
                onProfile: () {},
              ),
              bottomNavigationBar: LibraryNavigationBar(
                selectedIndex: favourites ? 1 : 0,
                onDestinationSelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('empty folder header and hint fit at scale $scale', (
      tester,
    ) async {
      await mount(
        tester,
        folderName: 'University lecture notes',
        scale: scale,
        size: const Size(360, 800),
      );
      expect(find.text('This folder is empty'), findsOneWidget);
      expect(find.text('Create a new document with New'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byTooltip('Folder actions')).dy,
        greaterThan(tester.getBottomLeft(find.byTooltip('Back')).dy),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'folders and books share a bottom baseline with stars inside their artwork',
    (tester) async {
      await mount(tester);
      final ids = ['folder:f', 'page:n', 'page:q'];
      final frames = [
        for (final id in ids)
          tester.getRect(find.byKey(ValueKey('library_artwork_$id'))),
      ];
      expect(
        frames.every((rect) => (rect.bottom - frames.first.bottom).abs() < .1),
        isTrue,
      );
      expect(frames.first.top, greaterThan(frames[1].top));
      final folderStar = tester.getRect(
        find.byTooltip('Add University to Favourites'),
      );
      expect(folderStar.top, greaterThanOrEqualTo(frames.first.top));
      expect(folderStar.bottom, lessThanOrEqualTo(frames.first.bottom));
      final folderIcon = tester.getRect(
        find.descendant(
          of: find.byTooltip('Add University to Favourites'),
          matching: find.byIcon(Icons.star_border_rounded),
        ),
      );
      final documentIcon = tester.getRect(
        find.descendant(
          of: find.byTooltip('Add Lecture notes to Favourites'),
          matching: find.byIcon(Icons.star_border_rounded),
        ),
      );
      expect(
        frames.first.right - folderIcon.right,
        closeTo(frames[2].right - documentIcon.right, .1),
      );
      // The star sits below the folder tab, on its front panel.
      expect(
        folderIcon.top,
        greaterThan(frames.first.top + frames.first.height * .23),
      );
    },
  );

  testWidgets(
    'document thumbnails share a top edge despite different title lengths',
    (tester) async {
      await mount(tester);
      await tester.tap(find.byTooltip('Filter documents and folders'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Documents').last);
      await tester.pumpAndSettle();
      final thumbnails =
          tester
              .widgetList<LibraryPreview>(find.byType(LibraryPreview))
              .where((w) => w.item.page != null)
              .toList();
      final tops = [
        for (final preview in thumbnails)
          tester.getTopLeft(find.byWidget(preview)).dy,
      ];
      expect(tops, hasLength(3));
      // At this screen width all three documents occupy the same grid row.
      expect(tops.every((top) => (top - tops.first).abs() < .1), isTrue);
    },
  );

  testWidgets(
    'filter, list view, search, stars and selection preserve document actions',
    (tester) async {
      final starred = <String>[];
      final opened = <String>[];
      await mount(
        tester,
        open: (item) => opened.add(item.id),
        star: (item, value) async => starred.add('${item.id}:$value'),
      );
      expect(find.byType(SliverGrid), findsOneWidget);
      await tester.tap(find.byTooltip('Filter documents and folders'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Folders'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('folder:f')), findsOneWidget);
      expect(find.byKey(const ValueKey('page:q')), findsNothing);
      await tester.tap(find.byTooltip('Filter documents and folders'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('View and sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      expect(find.byType(SliverGrid), findsNothing);
      await tester.tap(find.byTooltip('Add Lecture notes to Favourites'));
      await tester.pumpAndSettle();
      expect(starred, ['q:true']);
      expect(opened, isEmpty);
      await tester.tap(find.byKey(const ValueKey('page:q')));
      expect(opened, ['q']);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'project');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('page:t')), findsOneWidget);
      expect(find.byKey(const ValueKey('page:q')), findsNothing);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('View and sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select Items'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('page:q')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Favourite selected'));
      await tester.pumpAndSettle();
      expect(starred, ['q:true', 'q:true']);
      expect(opened, ['q']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('view preference survives reopening and stays account scoped', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.byTooltip('View and sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await mount(tester);
    expect(find.byType(SliverGrid), findsNothing);
    await mount(tester, userId: 'other');
    expect(find.text('No items here yet'), findsOneWidget);
    await tester.tap(find.byTooltip('View and sort'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('library_view_v1_owner')!.first, 'list');
    expect(prefs.containsKey('library_view_v1_other'), false);
  });

  testWidgets(
    'favourites shows only saved items and notifications have an honest empty state',
    (tester) async {
      await mount(tester, favourites: true);
      expect(find.byKey(const ValueKey('page:n')), findsOneWidget);
      expect(find.byKey(const ValueKey('page:q')), findsNothing);
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('You’re all caught up'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets('grid and list fit a narrow screen at scale $scale', (
      tester,
    ) async {
      await mount(tester, scale: scale, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('View and sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  if (Platform.environment['CAPTURE_LIBRARY'] == '1') {
    testWidgets('capture library visual previews', (tester) async {
      await (FontLoader('Inter')
        ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
      await (FontLoader('Roboto')
        ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
      await (FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      Future<void> capture(String name) async {
        await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('preview')),
          );
          final image = await boundary.toImage(pixelRatio: 1.5);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await mount(tester, dark: true);
      await capture('home-grid');
      await tester.tap(find.byTooltip('View and sort'));
      await tester.pumpAndSettle();
      await capture('home-view-menu');
      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      await capture('home-list');
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues({});
      await mount(tester);
      await capture('home-light');
      await tester.pumpWidget(const SizedBox());
      await mount(tester, dark: true, folderName: 'University lecture notes');
      await capture('folder-empty');
    });
  }
}
