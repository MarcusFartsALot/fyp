import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/library_item.dart';
import 'package:jm_notes/data/models.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/screens/settings/profile_sheet.dart';
import 'package:jm_notes/screens/settings/trash_sheet.dart';
import 'package:jm_notes/screens/pages/notebooks/notebook_creation_dialog.dart';
import 'package:jm_notes/services/notebook_templates.dart';
import 'package:jm_notes/widgets/library/library_browser.dart';
import 'package:jm_notes/widgets/library/library_preview.dart';
import 'package:jm_notes/widgets/library/folder_artwork.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime.now();
  final folder = Folder(
    id: 'folder',
    userId: 'owner',
    folderName: 'Apples',
    icon: 'apple',
    color: '#B5432E',
    createdAt: now,
    updatedAt: now,
  );
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<void> mount(
    WidgetTester tester,
    Widget child, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileProvider.overrideWith(
            (_) async => UserProfile(
              id: 'owner',
              fullName: 'Marcus Kong',
              email: 'marcus@example.com',
              createdAt: now,
              updatedAt: now,
            ),
          ),
          libraryAvatarProvider.overrideWith((_) async => null),
          libraryPreviewProvider.overrideWith(
            (ref, key) async => const LibraryPreviewData(),
          ),
          trashItemsProvider('owner').overrideWith((_) async => []),
        ],
        child: RepaintBoundary(
          key: const ValueKey('capture'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
            home: Scaffold(body: child),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'profile opens templates, trash, guide and account without subscription actions',
    (tester) async {
      await mount(
        tester,
        Builder(
          builder:
              (context) => TextButton(
                onPressed: () => showLibraryProfile(context, 'owner'),
                child: const Text('Profile'),
              ),
        ),
      );
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('View Account'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('About'), findsOneWidget);
      expect(find.textContaining('subscription'), findsNothing);
      expect(find.text('Report an Issue'), findsNothing);
      await tester.tap(find.text('Manage Notebook Templates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New template'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Lecture paper');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        (await NotebookTemplates.load('owner')).single.name,
        'Lecture paper',
      );
      await tester.tap(find.byTooltip('Close templates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trash Bin'));
      await tester.pumpAndSettle();
      expect(find.text('Trash Bin is empty'), findsOneWidget);
      await tester.tap(find.byTooltip('Close Trash Bin'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('User Guide'));
      await tester.pumpAndSettle();
      expect(find.text('Create a document'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('saved paper preset applies to notebook creation', (
    tester,
  ) async {
    await NotebookTemplates.save('owner', [
      const NotebookTemplate(
        id: 'a',
        name: 'Landscape study',
        size: 'A5',
        orientation: NotebookOrientation.landscape,
        paper: PaperTemplate.ruledNarrow,
      ),
    ]);
    NotebookCreationOptions? options;
    await mount(
      tester,
      Builder(
        builder:
            (context) => TextButton(
              onPressed: () async {
                options = await showNotebookCreationDialog(
                  context,
                  userId: 'owner',
                );
              },
              child: const Text('Create'),
            ),
      ),
    );
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Landscape study').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create').last);
    await tester.pumpAndSettle();
    expect(options?.size, 'A5');
    expect(options?.paperTemplate, PaperTemplate.ruledNarrow);
    expect(options?.orientation, NotebookOrientation.landscape);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('folder library shares previews and fits at scale $scale', (
      tester,
    ) async {
      await mount(
        tester,
        LibraryBrowser(
          userId: 'owner',
          folderName: 'Apples',
          onBack: () {},
          folderActions: const Icon(Icons.more_horiz),
          items: [
            LibraryItem.page(
              NotePage(
                id: 'q',
                folderId: 'folder',
                userId: 'owner',
                pageType: PageType.quicknote,
                pageTitle: 'Untitled',
                createdAt: now,
                updatedAt: now,
              ),
            ),
          ],
          onOpen: (_) {},
          onRename: (_) {},
          onDelete: (_) {},
          onFavourite: (_, __) async {},
          onCreate: () {},
          onRefresh: () async {},
          onCloud: () {},
          onProfile: () {},
        ),
        scale: scale,
      );
      expect(find.byType(LibraryPreview), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'default folder has no badge and custom folder keeps its icon and colour',
    (tester) async {
      await mount(
        tester,
        Row(
          children: [
            Expanded(child: LibraryPreview(item: LibraryItem.folder(folder))),
            Expanded(
              child: LibraryPreview(
                item: LibraryItem.folder(
                  Folder(
                    id: 'plain',
                    userId: 'owner',
                    folderName: 'Default',
                    createdAt: now,
                    updatedAt: now,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
      final artwork =
          tester.widgetList<FolderArtwork>(find.byType(FolderArtwork)).toList();
      expect(artwork.first.color, const Color(0xffB5432E));
      expect(artwork.first.icon, Icons.apple_outlined);
      expect(artwork.last.icon, isNull);
    },
  );

  if (Platform.environment['CAPTURE_FOLDER'] == '1') {
    testWidgets('capture profile and empty folder', (tester) async {
      await (FontLoader('Inter')
        ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
      await (FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      Future<void> capture(String name) => tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('capture')),
        );
        final image = await boundary.toImage(pixelRatio: 1.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('build/$name.png').writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      await mount(
        tester,
        Builder(
          builder:
              (context) => TextButton(
                onPressed: () => showLibraryProfile(context, 'owner'),
                child: const Text('Profile'),
              ),
        ),
      );
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await capture('profile-sheet');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await mount(
        tester,
        LibraryBrowser(
          userId: 'owner',
          folderName: 'Apples',
          onBack: () {},
          items: const [],
          onOpen: (_) {},
          onRename: (_) {},
          onDelete: (_) {},
          onFavourite: (_, __) async {},
          onCreate: () {},
          onRefresh: () async {},
          onCloud: () {},
          onProfile: () {},
        ),
      );
      await capture('folder-empty');
    });
  }
}
