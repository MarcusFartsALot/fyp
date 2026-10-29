import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/library_item.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/sync_status.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/local/local_database.dart';
import 'package:jm_notes/repositories/folder_repository.dart';
import 'package:jm_notes/repositories/textdoc_repository.dart';
import 'package:jm_notes/services/sync_preference_service.dart';
import 'package:jm_notes/services/notebook_templates.dart';

class MemoryLibrary extends Fake implements LocalDatabase {
  final pages = <String, NotePage>{};
  final folders = <String, Folder>{};
  int removedContent = 0;
  @override
  Future<void> upsertPage(NotePage page) async {
    pages[page.id] = page;
  }

  @override
  Future<NotePage?> getPageById(String id) async => pages[id];
  @override
  Future<List<NotePage>> getPagesForUser(String userId) async =>
      pages.values
          .where((p) => p.userId == userId && p.deletedAt == null)
          .toList();
  @override
  Future<void> upsertFolder(Folder folder) async {
    folders[folder.id] = folder;
  }

  @override
  Future<Folder?> getFolderById(String id) async => folders[id];
  @override
  Future<List<Folder>> getFolders(String userId) async =>
      folders.values
          .where((f) => f.userId == userId && f.deletedAt == null)
          .toList();
  @override
  Future<void> deletePageContentRows(String id) async {
    removedContent++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SyncPreferenceService.instance.initializeForUser('owner');
    await SyncPreferenceService.instance.setByUser(false);
  });
  for (final type in [
    PageType.quicknote,
    PageType.notebook,
    PageType.textdoc,
  ]) {
    for (final status in [SyncStatus.synced, SyncStatus.pendingCreate]) {
      test('favourite keeps $type in place and syncable: $status', () async {
        final local = MemoryLibrary();
        final repo = TextDocRepository.forTesting(local: local);
        final old = DateTime.utc(2026, 1, 1);
        final original = NotePage(
          id: 'older',
          userId: 'owner',
          pageType: type,
          createdAt: old,
          updatedAt: old,
          syncStatus: status,
        );
        local.pages['older'] = original;
        local.pages['newer'] = NotePage(
          id: 'newer',
          userId: 'owner',
          pageType: type,
          createdAt: old,
          updatedAt: old.add(const Duration(days: 1)),
        );
        for (final favourite in [true, false]) {
          // Reuse the original card to also exercise stale UI snapshots.
          await repo.editPage(original, isFavourite: favourite);
          final updated = local.pages['older']!;
          expect(updated.isFavourite, favourite);
          expect(updated.updatedAt, old);
          expect(
            updated.syncStatus,
            status == SyncStatus.pendingCreate
                ? SyncStatus.pendingCreate
                : SyncStatus.pendingUpdate,
          );
          expect(
            visibleLibraryItems(
              userId: 'owner',
              items: local.pages.values.map(LibraryItem.page).toList(),
            ).map((item) => item.id),
            ['newer', 'older'],
          );
        }
        final edited = await repo.editPage(original, pageTitle: 'New title');
        await repo.editPage(original, isFavourite: true);
        expect(local.pages['older']!.pageTitle, 'New title');
        expect(local.pages['older']!.updatedAt, edited.updatedAt);
        expect(edited.updatedAt.isAfter(old), isTrue);
      });
    }
  }
  test(
    'folder favourites keep mixed library order and latest metadata',
    () async {
      final local = MemoryLibrary();
      final repo = FolderRepository.forTesting(local: local);
      final old = DateTime.utc(2026);
      final original = Folder(
        id: 'folder',
        userId: 'owner',
        folderName: 'Study',
        createdAt: old,
        updatedAt: old,
        syncStatus: FolderSyncStatus.synced,
      );
      local.folders['folder'] = original;
      final newer = NotePage(
        id: 'doc',
        userId: 'owner',
        pageType: PageType.textdoc,
        createdAt: old,
        updatedAt: old.add(const Duration(days: 1)),
      );
      for (final favourite in [true, false]) {
        await repo.editFolder(original, isFavourite: favourite);
        final updated = local.folders['folder']!;
        expect(updated.isFavourite, favourite);
        expect(updated.updatedAt, old);
        expect(updated.syncStatus, FolderSyncStatus.pendingUpdate);
        expect(
          visibleLibraryItems(
            userId: 'owner',
            items: [LibraryItem.folder(updated), LibraryItem.page(newer)],
          ).map((item) => item.id),
          ['doc', 'folder'],
        );
      }
      await repo.editFolder(original, folderName: 'Renamed');
      final edited = local.folders['folder']!;
      await repo.editFolder(original, isFavourite: true);
      expect(local.folders['folder']!.folderName, 'Renamed');
      expect(local.folders['folder']!.updatedAt, edited.updatedAt);
      expect(edited.updatedAt.isAfter(old), isTrue);
    },
  );
  test('saved templates round trip and remain account scoped', () async {
    const template = NotebookTemplate(
      id: 'study',
      name: 'Study notes',
      size: 'A5',
      orientation: NotebookOrientation.landscape,
      paper: PaperTemplate.ruledNarrow,
    );
    await NotebookTemplates.save('owner', [template]);
    final loaded = await NotebookTemplates.load('owner');
    expect(loaded.single.name, 'Study notes');
    expect(loaded.single.size, 'A5');
    expect(loaded.single.orientation, NotebookOrientation.landscape);
    expect(loaded.single.paper, PaperTemplate.ruledNarrow);
    expect(await NotebookTemplates.load('other'), isEmpty);
    await NotebookTemplates.save('owner', []);
    expect(await NotebookTemplates.load('owner'), isEmpty);
  });
  for (final status in [SyncStatus.pendingCreate, SyncStatus.synced]) {
    test(
      'trash and restore retain unsynced and synced document content: $status',
      () async {
        final local = MemoryLibrary();
        final repo = TextDocRepository.forTesting(local: local);
        final now = DateTime.utc(2026);
        final original = NotePage(
          id: 'doc',
          userId: 'owner',
          pageType: PageType.notebook,
          pageTitle: 'Research',
          createdAt: now,
          updatedAt: now,
          syncStatus: status,
          isFavourite: true,
        );
        local.pages[original.id] = original;
        await repo.deletePage(original);
        final trashed = local.pages['doc']!;
        expect(trashed.deletedAt, isNotNull);
        expect(
          trashed.syncStatus,
          status == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
        );
        expect(local.removedContent, 0);
        expect(await local.getPagesForUser('owner'), isEmpty);
        await repo.restorePage(trashed);
        final restored = local.pages['doc']!;
        expect(restored.deletedAt, isNull);
        expect(restored.pageTitle, 'Research');
        expect(restored.isFavourite, true);
        expect(restored.toSupabaseUpdateMap()['deleted_at'], isNull);
        expect(local.removedContent, 0);
        await Future<void>.delayed(Duration.zero);
      },
    );
  }
  test('folders retain identity and colour across trash and restore', () async {
    final local = MemoryLibrary();
    final repo = FolderRepository.forTesting(local: local);
    final now = DateTime.utc(2026);
    final folder = Folder(
      id: 'folder',
      userId: 'owner',
      folderName: 'Apples',
      icon: 'apple',
      color: '#B5432E',
      createdAt: now,
      updatedAt: now,
      syncStatus: FolderSyncStatus.pendingCreate,
      isFavourite: true,
    );
    local.folders[folder.id] = folder;
    await repo.deleteFolder(folder);
    expect(
      local.folders[folder.id]!.toSupabaseInsertMap()['deleted_at'],
      isNotNull,
    );
    await repo.restoreFolder(local.folders[folder.id]!);
    final restored = local.folders[folder.id]!;
    expect(restored.deletedAt, isNull);
    expect(restored.icon, 'apple');
    expect(restored.color, '#B5432E');
    expect(restored.isFavourite, true);
    expect(restored.toSupabaseUpdateMap()['deleted_at'], isNull);
    await Future<void>.delayed(Duration.zero);
  });
}
