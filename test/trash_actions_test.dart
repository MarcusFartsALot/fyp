import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/library_item.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/repositories/folder_repository.dart';
import 'package:jm_notes/repositories/textdoc_repository.dart';
import 'package:jm_notes/screens/settings/trash_sheet.dart';

class _Folders extends Fake implements FolderRepository {
  final operations = <String, Completer<void>>{};
  @override
  Future<void> permanentlyDeleteFolder(Folder folder) =>
      operations.putIfAbsent(folder.id, Completer<void>.new).future;
}

class _Pages extends Fake implements TextDocRepository {
  int refreshes = 0;
  @override
  Future<void> refreshLocal(String userId) async {
    refreshes++;
  }
}

void main() {
  Future<void> delete(WidgetTester tester, String name) async {
    await tester.tap(find.byTooltip('Trash actions for $name'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Delete permanently'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(TextButton, 'Delete permanently'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  for (final failFirst in [false, true]) {
    testWidgets(
      'pending deletion leaves other Trash actions usable; failure=$failFirst',
      (tester) async {
        final folders = _Folders();
        final pages = _Pages();
        var reads = 0;
        final items = [
          for (final name in ['First', 'Second'])
            LibraryItem.folder(
              Folder(
                id: name,
                userId: 'owner',
                folderName: name,
                createdAt: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026),
                deletedAt: DateTime.utc(2026),
              ),
            ),
        ];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              folderRepositoryProvider.overrideWithValue(folders),
              textDocRepositoryProvider.overrideWithValue(pages),
              trashItemsProvider('owner').overrideWith((_) async {
                reads++;
                return items;
              }),
            ],
            child: const MaterialApp(
              home: Scaffold(body: TrashSheet(userId: 'owner')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await delete(tester, 'First');
        expect(folders.operations.keys, ['First']);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.byTooltip('Trash actions for Second'), findsOneWidget);
        // Even while First is waiting for the server, Second can be confirmed.
        await delete(tester, 'Second');
        expect(folders.operations.keys, ['First', 'Second']);
        if (failFirst) {
          folders.operations['First']!.completeError(
            StateError('Server unavailable'),
          );
        } else {
          folders.operations['First']!.complete();
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Second'), findsOneWidget);
        if (failFirst) {
          expect(find.byTooltip('Trash actions for First'), findsOneWidget);
          expect(find.textContaining('Could not complete'), findsOneWidget);
        } else {
          expect(find.text('First'), findsNothing);
        }
        folders.operations['Second']!.complete();
        await tester.pumpAndSettle();
        expect(find.text('Second'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(pages.refreshes, failFirst ? 1 : 2);
        expect(reads, lessThanOrEqualTo(3));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
