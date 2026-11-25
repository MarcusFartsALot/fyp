import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/repositories/notebook_repository.dart';
import 'package:jm_notes/screens/home/home_screen.dart';
import 'package:jm_notes/screens/home/home_shell.dart';
import 'package:jm_notes/screens/folders/folder_screen.dart';

class _CreationRepo implements NotebookRepository {
  final folders = <String?>[];
  final favourites = <bool>[];
  @override
  Future<NotePage> createQuickNote({
    required String userId,
    String? folderId,
    bool isFavourite = false,
  }) async {
    folders.add(folderId);
    favourites.add(isFavourite);
    return NotePage(
      id: 'quick',
      userId: userId,
      folderId: folderId,
      pageType: PageType.quicknote,
      isFavourite: isFavourite,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final location in ['Documents', 'Favourites', 'Folder']) {
    final inFolder = location == 'Folder';
    final inFavourites = location == 'Favourites';
    testWidgets(
      'QuickNote creates immediately with the correct star from $location',
      (tester) async {
        final repo = _CreationRepo();
        final folder = Folder(
          id: 'folder',
          userId: 'user',
          folderName: 'Ideas',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        );
        final router = GoRouter(
          routes: [
            if (inFolder)
              GoRoute(
                path: '/',
                builder: (_, _) => FolderScreen(folder: folder),
              )
            else
              ShellRoute(
                builder: (_, _, child) => HomeShell(child: child),
                routes: [
                  GoRoute(
                    path: '/',
                    builder:
                        (_, _) => HomeScreen(
                          userId: 'user',
                          favouritesOnly: inFavourites,
                        ),
                  ),
                ],
              ),
            GoRoute(
              path: '/pages/:type/:id',
              builder: (_, _) => const Scaffold(body: Text('Opened QuickNote')),
            ),
            GoRoute(
              path: '/folders/:folderId/pages/:type/:id',
              builder: (_, _) => const Scaffold(body: Text('Opened QuickNote')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(
                const User(
                  id: 'user',
                  appMetadata: {},
                  userMetadata: {},
                  aud: 'authenticated',
                  createdAt: '2026-01-01T00:00:00Z',
                ),
              ),
              profileProvider.overrideWith((_) async => null),
              libraryAvatarProvider.overrideWith((_) async => null),
              notebookRepositoryProvider.overrideWithValue(repo),
              foldersProvider.overrideWith((_) => Stream.value([])),
              homePagesProvider.overrideWith((_) => Stream.value([])),
              libraryPagesProvider.overrideWith((_) => Stream.value([])),
              pagesForFolderProvider(
                'folder',
              ).overrideWith((_) => Stream.value([])),
              isOnlineProvider.overrideWith((_) => Stream.value(false)),
              syncErrorProvider.overrideWith((_) => const Stream.empty()),
              textDocSyncErrorProvider.overrideWith(
                (_) => const Stream.empty(),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        final settingsTab = find.byIcon(Icons.settings_outlined);
        expect(settingsTab.hitTestable(), findsOneWidget);
        await tester.tap(find.text('New'));
        await tester.pumpAndSettle();
        expect(settingsTab.hitTestable(), findsNothing);
        expect(
          tester
              .getRect(find.byType(BottomSheet))
              .contains(tester.getCenter(settingsTab)),
          isTrue,
        );
        await tester.tap(find.text('Quicknote'));
        await tester.pumpAndSettle();
        expect(repo.folders, [inFolder ? 'folder' : null]);
        expect(repo.favourites, [inFavourites]);
        expect(find.text('Opened QuickNote'), findsOneWidget);
        expect(find.text('Paper size'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
