import 'dart:async';

import 'support/fake_auth_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/models.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/screens/home/home_shell.dart';
import 'package:jm_notes/services/manual_sync_selection.dart';
import 'package:jm_notes/services/sync_coordinator.dart';
import 'package:jm_notes/screens/settings/manual_sync_sheet.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/screens/settings/settings_screen.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sync extends SyncCoordinator {
  ManualSyncSelection? submitted;
  @override
  Future<ManualSyncResult> synchronizeNow(
    String userId, {
    ManualSyncSelection? selection,
    bool manual = true,
  }) async {
    submitted = selection;
    return ManualSyncResult.completed;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('manual sync selects real documents above floating navigation', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.utc(2026, 8, 26);
    final profile = UserProfile(
      id: 'user-1',
      fullName: 'Marcus',
      email: 'marcus@example.com',
      syncEnabled: false,
      createdAt: now,
      updatedAt: now,
    );
    final folder = Folder(
      id: 'folder-1',
      userId: profile.id,
      folderName: 'Research',
      createdAt: now,
      updatedAt: now,
    );

    final sync = _Sync();
    final pages = List.generate(
      15,
      (i) => NotePage(
        id: 'p$i',
        userId: profile.id,
        folderId: i < 2 ? folder.id : null,
        pageTitle: 'Lecture $i',
        pageType:
            i == 2
                ? PageType.textdoc
                : i == 3
                ? PageType.quicknote
                : PageType.notebook,
        createdAt: now,
        updatedAt: now,
      ),
    );
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((_) => testUser('user-1')),
          googleAccountStatusProvider.overrideWith((_) async => null),
          profileProvider.overrideWith((_) async => profile),
          syncEnabledProvider.overrideWith((_) => false),
          syncCoordinatorProvider.overrideWithValue(sync),
          libraryPagesProvider.overrideWith((_) => Stream.value(pages)),
          foldersProvider.overrideWith((_) => Stream.value([folder])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            extendBody: true,
            body: Navigator(
              onGenerateRoute:
                  (_) => MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
            ),
            bottomNavigationBar: LibraryNavigationBar(
              selectedIndex: 2,
              onDestinationSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Sync now'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync now'));
    await tester.pumpAndSettle();

    expect(find.text('Choose data to sync'), findsOneWidget);
    final submit = find.byKey(const ValueKey('manual_sync_submit'));
    final pickerList = find.descendant(
      of: find.byType(ManualSyncSheet),
      matching: find.byType(CustomScrollView),
    );
    expect(
      find.descendant(of: pickerList, matching: find.byType(Divider)),
      findsNothing,
    );
    expect(
      tester.getTopLeft(submit).dy - tester.getBottomLeft(pickerList).dy,
      greaterThanOrEqualTo(24),
    );
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    expect(find.text('Home'), findsNothing);
    expect(find.text('Notebook · Research'), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Folders')).dy,
      lessThan(tester.getTopLeft(find.text('Research')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Research')).dy,
      lessThan(tester.getTopLeft(find.text('Page types')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Page types')).dy,
      lessThan(tester.getTopLeft(find.text('Lecture 0')).dy),
    );
    expect(find.text('Text Doc'), findsOneWidget);
    bool checked(String key) =>
        tester.widget<CheckboxListTile>(find.byKey(ValueKey(key))).value!;
    final left =
        tester.getTopLeft(find.widgetWithText(TextButton, 'Select all')).dx;
    expect(left, tester.getTopLeft(find.text('Folders')).dx);
    await tester.tap(find.text('Select all'));
    await tester.pump();
    expect(checked('folder:folder-1'), isTrue);
    expect(checked('page:p0'), isTrue);
    expect(
      tester.getTopLeft(find.widgetWithText(TextButton, 'Deselect all')).dx,
      left,
    );
    await tester.tap(find.text('Deselect all'));
    await tester.pump();
    expect(checked('folder:folder-1'), isFalse);
    expect(checked('page:p0'), isFalse);
    await tester.tap(find.text('Research'));
    await tester.pump();
    expect(checked('folder:folder-1'), isTrue);
    expect(checked('page:p0'), isTrue);
    expect(checked('page:p1'), isTrue);
    await tester.tap(find.text('Lecture 0'));
    await tester.pump();
    expect(checked('folder:folder-1'), isFalse);
    expect(checked('page:p0'), isFalse);
    expect(checked('page:p1'), isTrue);
    final initialButtonPosition = tester.getCenter(submit);
    await tester.scrollUntilVisible(
      find.text('Quicknote'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Quicknote'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Lecture 14'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Lecture 14'));
    await tester.pumpAndSettle();
    expect(checked('page:p14'), isTrue);
    expect(tester.getCenter(submit), initialButtonPosition);
    expect(submit.hitTestable(), findsOneWidget);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(sync.submitted!.includesPage(pages.first), isFalse);
    expect(sync.submitted!.includesPage(pages[1]), isTrue);
    expect(sync.submitted!.includesPage(pages.last), isTrue);
    expect(sync.submitted!.includesFolderId(folder.id), isTrue);
    expect(sync.submitted!.itemKeys, {'page:p1', 'page:p14'});
    final saved = await ManualSyncSelectionService.instance.load(profile.id);
    expect(saved.itemKeys, sync.submitted!.itemKeys);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty sections and an empty library show Nothing to sync', (
    tester,
  ) async {
    final folders = StreamController<List<Folder>>();
    final pages = StreamController<List<NotePage>>();
    addTearDown(folders.close);
    addTearDown(pages.close);
    final now = DateTime.utc(2026);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((_) => testUser('owner')),
          foldersProvider.overrideWith((_) => folders.stream),
          libraryPagesProvider.overrideWith((_) => pages.stream),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ManualSyncSheet(
              userId: 'owner',
              initial: ManualSyncSelection.items(const []),
            ),
          ),
        ),
      ),
    );
    folders.add([]);
    pages.add([]);
    await tester.pumpAndSettle();
    expect(find.text('Nothing to sync'), findsOneWidget);
    expect(find.text('Select all'), findsNothing);
    expect(find.text('Sync now'), findsNothing);

    folders.add([
      Folder(
        id: 'f',
        userId: 'owner',
        folderName: 'Work',
        createdAt: now,
        updatedAt: now,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Work'), findsOneWidget);
    expect(find.text('Nothing to sync'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Nothing to sync')).dy,
      greaterThan(tester.getTopLeft(find.text('Page types')).dy),
    );

    folders.add([]);
    pages.add([
      NotePage(
        id: 'q',
        userId: 'owner',
        pageType: PageType.quicknote,
        pageTitle: 'Reminder',
        createdAt: now,
        updatedAt: now,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Reminder'), findsOneWidget);
    expect(find.text('Nothing to sync'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Nothing to sync')).dy,
      lessThan(tester.getTopLeft(find.text('Page types')).dy),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
