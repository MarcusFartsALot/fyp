import 'package:jm_notes/data/capture_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jm_notes/data/library_item.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/data/quicknote_model.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/sync_status.dart';
import 'package:jm_notes/repositories/textdoc_repository.dart';
import 'package:jm_notes/repositories/notebook_repository.dart';
import 'package:jm_notes/repositories/folder_repository.dart';
import 'package:jm_notes/services/sync_preference_service.dart';
import 'library_features_test.dart' show MemoryLibrary;

class _EditLocal extends MemoryLibrary {
  @override
  Future<bool> touchPageContent({
    required String pageId,
    required String userId,
    required DateTime modifiedAt,
  }) async {
    final current = pages[pageId];
    if (current == null ||
        current.userId != userId ||
        current.deletedAt != null ||
        !modifiedAt.isAfter(current.updatedAt)) {
      return false;
    }
    pages[pageId] = current.copyWith(
      updatedAt: modifiedAt,
      syncStatus:
          current.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    return true;
  }

  final documents = <String, TextDocument>{};
  final quicknotes = <String, QuickNote>{};
  final notebooks = <String, Notebook>{};
  final sheets = <String, NotebookPage>{};
  @override
  Future<TextDocument?> getTextDocument(String id) async => documents[id];
  @override
  Future<void> upsertTextDocument(
    TextDocument doc, {
    CaptureHistory? capture,
  }) async {
    documents[doc.pageId] = doc;
  }

  @override
  Future<QuickNote?> getQuickNote(String id) async => quicknotes[id];
  @override
  Future<void> upsertQuickNote(QuickNote doc) async {
    quicknotes[doc.pageId] = doc;
  }

  @override
  Future<Notebook?> getNotebook(String id) async => notebooks[id];
  @override
  Future<void> upsertNotebook(Notebook notebook) async {
    notebooks[notebook.pageId] = notebook;
  }

  @override
  Future<void> initializeNotebookCanvas(
    Notebook notebook,
    List<NotebookPage> pages,
  ) async {
    notebooks.putIfAbsent(notebook.pageId, () => notebook);
    if (!sheets.values.any((page) => page.notebookId == notebook.pageId)) {
      for (final page in pages) {
        sheets[page.id] = page;
      }
    }
  }

  @override
  Future<NotebookPage?> getNotebookPage(String id) async => sheets[id];
  @override
  Future<List<NotebookPage>> getNotebookPages(
    String id, {
    bool includeDeleted = false,
  }) async =>
      sheets.values
          .where((p) => p.notebookId == id && p.deletedAt == null)
          .toList();
  @override
  Future<void> upsertNotebookPage(NotebookPage sheet) async {
    sheets[sheet.id] = sheet;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final old = DateTime.utc(2020);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SyncPreferenceService.instance.initializeForUser('owner');
    await SyncPreferenceService.instance.setByUser(false);
  });
  NotePage page(String id, String type) => NotePage(
    id: id,
    userId: 'owner',
    pageType: type,
    pageTitle: id,
    createdAt: old,
    updatedAt: old,
    syncStatus: SyncStatus.pendingCreate,
  );

  for (final favourite in [false, true]) {
    test(
      'new folder and every document type start favourite=$favourite',
      () async {
        final local = _EditLocal();
        final pages = TextDocRepository.forTesting(local: local);
        final folders = FolderRepository.forTesting(local: local);
        final notebooks = NotebookRepository.forTesting(
          local: local,
          pages: pages,
        );
        final snapshots = <List<NotePage>>[];
        final subscription = pages.watchPages().listen(snapshots.add);
        addTearDown(subscription.cancel);
        // Omitting the flag exercises Documents' default; Favourites opts in.
        final text =
            favourite
                ? await pages.createPage(
                  userId: 'owner',
                  pageType: PageType.textdoc,
                  isFavourite: true,
                )
                : await pages.createPage(
                  userId: 'owner',
                  pageType: PageType.textdoc,
                );
        final quick =
            favourite
                ? await notebooks.createQuickNote(
                  userId: 'owner',
                  isFavourite: true,
                )
                : await notebooks.createQuickNote(userId: 'owner');
        final notebook =
            favourite
                ? await notebooks.createNotebook(
                  userId: 'owner',
                  isFavourite: true,
                )
                : await notebooks.createNotebook(userId: 'owner');
        final folder =
            favourite
                ? await folders.createFolder(
                  userId: 'owner',
                  folderName: 'Study',
                  isFavourite: true,
                )
                : await folders.createFolder(
                  userId: 'owner',
                  folderName: 'Study',
                );
        for (final page in [text, quick, notebook]) {
          expect(page.isFavourite, favourite);
          expect(local.pages[page.id]!.isFavourite, favourite);
          expect(page.syncStatus, SyncStatus.pendingCreate);
          expect(page.toSupabaseInsertMap()['is_favourite'], favourite);
        }
        expect(local.folders[folder.id]!.isFavourite, favourite);
        expect(folder.toSupabaseInsertMap()['is_favourite'], favourite);
        final items = [
          LibraryItem.folder(folder),
          ...local.pages.values.map(LibraryItem.page),
        ];
        expect(
          visibleLibraryItems(userId: 'owner', items: items),
          hasLength(4),
        );
        expect(
          visibleLibraryItems(
            userId: 'owner',
            items: items,
            favouritesOnly: true,
          ),
          hasLength(favourite ? 4 : 0),
        );
        await Future<void>.delayed(Duration.zero);
        expect(snapshots, isNotEmpty);
        expect(
          snapshots
              .expand((items) => items)
              .every((page) => page.isFavourite == favourite),
          isTrue,
        );
      },
    );
  }

  test(
    'real TextDoc edits advance library order; no-op saves do not',
    () async {
      final local = _EditLocal();
      final repo = TextDocRepository.forTesting(local: local);
      local.pages['a'] = page('a', PageType.textdoc);
      local.pages['b'] = page('b', PageType.textdoc);
      local.documents['a'] = TextDocument.empty('a', old);
      local.documents['b'] = TextDocument.empty('b', old);
      final notifications = <List<NotePage>>[];
      final subscription = repo.watchPages().listen(notifications.add);
      addTearDown(subscription.cancel);
      Future<void> edit(String id, String text) => repo.updateTextDocument(
        pageId: id,
        userId: 'owner',
        contentDelta: [
          {'insert': '$text\n'},
        ],
        plainText: text,
      );
      await edit('a', 'First edit');
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await edit('b', 'Latest edit');
      final sorted = visibleLibraryItems(
        userId: 'owner',
        items:
            (await local.getPagesForUser(
              'owner',
            )).map(LibraryItem.page).toList(),
      );
      expect(sorted.first.id, 'b');
      final timestamp = local.pages['a']!.updatedAt;
      await edit('a', 'First edit');
      expect(local.pages['a']!.updatedAt, timestamp);
      expect(local.pages['b']!.syncStatus, SyncStatus.pendingCreate);
      expect(notifications, isNotEmpty);
    },
  );

  for (final type in [PageType.quicknote, PageType.notebook]) {
    test(
      '$type canvas writes update parent timestamp; no-op writes do not',
      () async {
        final local = _EditLocal();
        final parent = page('canvas', type);
        local.pages[parent.id] = parent;
        local.notebooks[parent.id] = Notebook.empty(parent.id, old);
        local.sheets['sheet'] = NotebookPage.paper(
          id: 'sheet',
          notebookId: parent.id,
          pageNumber: 1,
          paperTemplate: PaperTemplate.blank,
          now: old,
        );
        final pages = TextDocRepository.forTesting(local: local);
        final repo = NotebookRepository.forTesting(local: local, pages: pages);
        const elements = [
          TextElement(
            id: 'text',
            x: .1,
            y: .1,
            width: .5,
            height: .1,
            zIndex: 0,
            text: 'Updated',
          ),
        ];
        await repo.updateElements(
          page: parent,
          notebookPageId: 'sheet',
          elements: elements,
        );
        final timestamp = local.pages[parent.id]!.updatedAt;
        expect(timestamp.isAfter(old), isTrue);
        await repo.updateElements(
          page: parent,
          notebookPageId: 'sheet',
          elements: elements,
        );
        expect(local.pages[parent.id]!.updatedAt, timestamp);
        await pages.recordContentEdit(
          pageId: parent.id,
          userId: 'owner',
          modifiedAt: old,
        );
        expect(local.pages[parent.id]!.updatedAt, timestamp);
      },
    );
  }
  test('content timestamp writes reject a different owner', () async {
    final local = _EditLocal()..pages['a'] = page('a', PageType.textdoc);
    final repo = TextDocRepository.forTesting(local: local);
    await expectLater(
      repo.recordContentEdit(
        pageId: 'a',
        userId: 'other',
        modifiedAt: DateTime.now(),
      ),
      throwsStateError,
    );
    expect(local.pages['a']!.updatedAt, old);
  });
}
