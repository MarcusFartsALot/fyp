import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/services/manual_sync_selection.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  NotePage page({required String id, required String type, String? folderId}) =>
      NotePage(
        id: id,
        folderId: folderId,
        userId: 'user-1',
        pageType: type,
        createdAt: DateTime.utc(2026, 8, 26),
        updatedAt: DateTime.utc(2026, 8, 26),
      );

  test('page type and location filters use intersection semantics', () {
    const selection = ManualSyncSelection(
      pageTypes: {PageType.textdoc},
      allFolders: false,
      folderIds: {'folder-a'},
      includeHomePages: false,
    );

    expect(
      selection.includesPage(
        page(id: 'selected', type: PageType.textdoc, folderId: 'folder-a'),
      ),
      isTrue,
    );
    expect(
      selection.includesPage(
        page(id: 'wrong-type', type: PageType.quicknote, folderId: 'folder-a'),
      ),
      isFalse,
    );
    expect(
      selection.includesPage(
        page(id: 'wrong-folder', type: PageType.textdoc, folderId: 'folder-b'),
      ),
      isFalse,
    );
    expect(
      selection.includesPage(page(id: 'home', type: PageType.textdoc)),
      isFalse,
    );
  });

  test('manual selection persists per user', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ManualSyncSelectionService.instance;
    const selection = ManualSyncSelection(
      pageTypes: {PageType.notebook},
      allFolders: false,
      folderIds: {'folder-a', 'folder-b'},
      includeHomePages: true,
    );

    await service.save('user-a', selection);
    final restored = await service.load('user-a');

    expect(restored.pageTypes, {PageType.notebook});
    expect(restored.allFolders, isFalse);
    expect(restored.folderIds, {'folder-a', 'folder-b'});
    expect(restored.includeHomePages, isTrue);
    expect(
      (await service.load('user-b')).pageTypes,
      ManualSyncSelection.allPageTypes,
    );
  });

  test(
    'named folders include their contents while a named page excludes its siblings',
    () {
      final original = ManualSyncSelection.items(
        ['page:essay', 'folder:lectures', 'folder:empty'],
        parentFolderIds: ['drafts'],
      );
      final scope = ManualSyncSelection.fromJson(original.toJson());
      expect(scope.itemKeys!.toList(), [
        'page:essay',
        'folder:lectures',
        'folder:empty',
      ]);
      expect(scope.canSynchronize, isTrue);
      expect(scope.includesFolderId('empty'), isTrue);
      expect(scope.includesFolderId('drafts'), isTrue);
      expect(
        scope.includesPage(
          page(id: 'essay', type: PageType.textdoc, folderId: 'drafts'),
        ),
        isTrue,
      );
      expect(
        scope.includesPage(
          page(id: 'other', type: PageType.textdoc, folderId: 'drafts'),
        ),
        isFalse,
      );
      expect(
        scope.includesPage(
          page(id: 'week-one', type: PageType.notebook, folderId: 'lectures'),
        ),
        isTrue,
      );
      expect(
        scope.includesPage(page(id: 'home', type: PageType.quicknote)),
        isFalse,
      );
      expect(ManualSyncSelection.items(const []).canSynchronize, isFalse);
    },
  );
}
