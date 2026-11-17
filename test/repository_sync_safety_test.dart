import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/capture_history.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/quicknote_model.dart';
import 'package:jm_notes/data/sync_status.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/local/local_database.dart';
import 'package:jm_notes/repositories/folder_repository.dart';
import 'package:jm_notes/repositories/notebook_repository.dart';
import 'package:jm_notes/repositories/textdoc_repository.dart';
import 'package:jm_notes/services/manual_sync_selection.dart';
import 'package:jm_notes/services/sync_preference_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/fake_auth_client.dart';

class _LocalHttp extends HttpOverrides {}

/// A deliberately tiny server row cap exercises the real SDK and SQLite paths.
class _Remote {
  final tables = <String, List<Map<String, dynamic>>>{};
  final reads = <Uri>[];
  int cap = 2;
  bool failWrites = false;
  bool ignoreCursor = false;
  bool Function(Uri)? failRead;
  Future<void> Function(Uri)? beforeRead;

  List<Map<String, dynamic>> rows(String table) =>
      tables.putIfAbsent(table, () => []);

  bool matches(Map<String, dynamic> row, Uri uri) {
    for (final entry in uri.queryParametersAll.entries.expand(
      (entry) => entry.value.map((value) => MapEntry(entry.key, value)),
    )) {
      final filter = entry.value;
      final value = row[entry.key];
      if (filter.startsWith('eq.') &&
          value?.toString() != filter.substring(3)) {
        return false;
      }
      if (!ignoreCursor &&
          filter.startsWith('gt.') &&
          (value == null ||
              value.toString().compareTo(filter.substring(3)) <= 0)) {
        return false;
      }
      if (filter.startsWith('in.(') &&
          !filter
              .substring(4, filter.length - 1)
              .replaceAll('"', '')
              .split(',')
              .contains(value)) {
        return false;
      }
    }
    return true;
  }

  Future<void> handle(HttpRequest request) async {
    final uri = request.uri;
    final table = uri.pathSegments.last;
    request.response.headers.contentType = ContentType.json;
    if (uri.path.startsWith('/storage/v1/object/list/')) {
      // These scenarios have no uploaded assets; exercise the real cleanup
      // requests without contacting Supabase or removing any real files.
      await request.drain<void>();
      request.response.write('[]');
      await request.response.close();
      return;
    }
    if (request.method == 'GET') {
      reads.add(uri);
      await beforeRead?.call(uri);
      if (failRead?.call(uri) == true) {
        request.response.statusCode = 400;
        request.response.write(
          jsonEncode({
            'code': 'test_failure',
            'message': 'Incomplete download',
          }),
        );
      } else {
        var result = rows(table).where((row) => matches(row, uri)).toList();
        final order = uri.queryParameters['order']?.split('.').first;
        if (order != null) {
          result.sort(
            (a, b) => a[order].toString().compareTo(b[order].toString()),
          );
        }
        final limit = int.tryParse(uri.queryParameters['limit'] ?? '') ?? cap;
        result = result.take(limit < cap ? limit : cap).toList();
        final select = uri.queryParameters['select'];
        if (select != null && select != '*') {
          result =
              result
                  .map(
                    (row) => {
                      for (final key in select.split(',')) key: row[key],
                    },
                  )
                  .toList();
        }
        request.response.write(jsonEncode(result));
      }
    } else if (failWrites) {
      await request.drain<void>();
      request.response.statusCode = 400;
      request.response.write(
        jsonEncode({'code': 'test_failure', 'message': 'Upload refused'}),
      );
    } else if (request.method == 'DELETE') {
      await request.drain<void>();
      rows(table).removeWhere((row) => matches(row, uri));
      request.response.statusCode = HttpStatus.noContent;
    } else {
      final data =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      if (request.method == 'PATCH') {
        final updated = rows(table).where((row) => matches(row, uri)).toList();
        for (final row in updated) {
          row.addAll(data);
        }
        if (request.headers.value('accept')?.contains('vnd.pgrst.object') ==
            true) {
          if (updated.length != 1) {
            request.response.statusCode = 406;
            request.response.write(
              jsonEncode({
                'code': 'PGRST116',
                'message': 'Expected one updated row',
              }),
            );
          } else {
            request.response.write(jsonEncode(updated.single));
          }
        } else {
          request.response.write(jsonEncode(updated));
        }
      } else {
        final key = data.containsKey('id') ? 'id' : 'page_id';
        rows(table).removeWhere((row) => row[key] == data[key]);
        rows(table).add(data);
        request.response.statusCode = 201;
        request.response.write('[]');
      }
    }
    await request.response.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const owner = 'original-user';
  final stamp = DateTime.utc(2026, 1, 1);
  late Directory directory;
  late LocalDatabase local;
  late _Remote remote;
  late FolderRepository folders;
  late TextDocRepository documents;
  late NotebookRepository notebooks;

  NotePage page(
    String id, {
    String type = PageType.notebook,
    String? folderId,
  }) => NotePage(
    id: id,
    userId: owner,
    pageType: type,
    folderId: folderId,
    createdAt: stamp,
    updatedAt: stamp,
  );
  Folder folder(String id) => Folder(
    id: id,
    userId: owner,
    folderName: id,
    createdAt: stamp,
    updatedAt: stamp,
  );

  void scenario(String name, Future<void> Function() body) {
    test(
      name,
      () => HttpOverrides.runWithHttpOverrides(() async {
        SharedPreferences.setMockInitialValues({});
        await SyncPreferenceService.instance.initializeForUser(owner);
        directory = await Directory.systemTemp.createTemp('jm-sync-safety-');
        local = LocalDatabase.forTesting(
          documents: () async => directory,
          factory: databaseFactoryFfi,
        );
        addTearDown(() async {
          await local.close();
          await directory.delete(recursive: true);
        });
        remote = _Remote();
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen(remote.handle);
        addTearDown(() => server.close(force: true));
        await Supabase.initialize(
          url: 'http://127.0.0.1:${server.port}',
          publishableKey: 'synthetic-key',
          authOptions: const FlutterAuthClientOptions(
            autoRefreshToken: false,
            detectSessionInUri: false,
            localStorage: EmptyLocalStorage(),
          ),
        );
        addTearDown(() => Supabase.instance.dispose());
        await Supabase.instance.client.auth.setInitialSession(
          jsonEncode(testSession().toJson()),
        );
        const channel = MethodChannel('dev.fluttercommunity.plus/connectivity');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (_) async => ['wifi']);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        folders = FolderRepository.forTesting(local: local);
        documents = TextDocRepository.forTesting(local: local);
        notebooks = NotebookRepository.forTesting(
          local: local,
          pages: documents,
        );
        await body();
      }, _LocalHttp()),
    );
  }

  Future<void> seedNotebook(int count) async {
    final parent = page('book');
    await local.upsertPage(parent);
    remote.rows('pages').add(parent.toSupabaseInsertMap());
    final book = Notebook(
      pageId: parent.id,
      createdAt: stamp,
      updatedAt: stamp,
    );
    await local.upsertNotebook(book);
    remote.rows('notebooks').add(book.toSupabaseUpsertMap());
    for (var i = 0; i < count; i++) {
      final sheet = NotebookPage.paper(
        id: 'sheet-$i',
        notebookId: parent.id,
        pageNumber: i + 1,
        paperTemplate: PaperTemplate.blank,
        now: stamp,
      ).copyWith(syncStatus: SyncStatus.synced);
      await local.upsertNotebookPage(sheet);
      remote.rows('notebook_pages').add(sheet.toSupabaseUpsertMap());
    }
  }

  scenario(
    'canvas edits survive reopening and sync both ways through elements',
    () async {
      await seedNotebook(1);
      await SyncPreferenceService.instance.setByUser(false);
      const ink = StrokeElement(
        id: 'highlight',
        tool: NotebookTool.highlighter,
        color: '#FFEB3B',
        width: 12,
        opacity: .4,
        zIndex: 0,
        points: [NotebookPoint(x: .1, y: .2), NotebookPoint(x: .8, y: .2)],
      );
      const label = TextElement(
        id: 'label',
        x: .1,
        y: .4,
        width: .5,
        height: .1,
        zIndex: 1,
        text: 'Offline annotation',
      );
      await notebooks.updateElements(
        page: (await local.getPageById('book'))!,
        notebookPageId: 'sheet-0',
        elements: [ink, label],
      );
      await local.close();
      final saved = (await local.getNotebookPage('sheet-0'))!;
      expect(saved.elements.map((e) => e.toJson()).toList(), [
        ink.toJson(),
        label.toJson(),
      ]);
      expect(saved.syncStatus, SyncStatus.pendingUpdate);

      await documents.syncAll(owner, manual: true);
      await notebooks.syncNotebook(pageId: 'book', userId: owner, manual: true);
      final uploaded = remote.rows('notebook_pages').single;
      expect(uploaded['elements'], saved.toSupabaseUpsertMap()['elements']);
      expect(
        (await local.getNotebookPage('sheet-0'))!.syncStatus,
        SyncStatus.synced,
      );

      final incoming = [
        ink.toJson(),
        {...label.toJson(), 'text': 'From another device'},
      ];
      uploaded['elements'] = incoming;
      uploaded['revision'] = (uploaded['revision'] as int) + 1;
      await notebooks.syncNotebook(pageId: 'book', userId: owner, manual: true);
      await local.close();
      expect(
        (await local.getNotebookPage(
          'sheet-0',
        ))!.elements.map((e) => e.toJson()).toList(),
        incoming,
      );
    },
  );

  scenario(
    'permanent document deletion cleans each document type without the legacy table',
    () async {
      for (final type in [
        PageType.notebook,
        PageType.quicknote,
        PageType.textdoc,
      ]) {
        final p = page(type, type: type).copyWith(deletedAt: stamp);
        await local.upsertPage(p);
        remote.rows('pages').add(p.toSupabaseInsertMap());
        if (type == PageType.textdoc) {
          await local.upsertTextDocument(TextDocument.empty(p.id, stamp));
        } else {
          await local.upsertNotebook(
            Notebook(pageId: p.id, createdAt: stamp, updatedAt: stamp),
          );
          await local.upsertNotebookPage(
            NotebookPage.paper(
              id: '$type-sheet',
              notebookId: p.id,
              pageNumber: 1,
              paperTemplate: PaperTemplate.blank,
              now: stamp,
            ),
          );
          if (type == PageType.quicknote) {
            await local.upsertQuickNote(QuickNote.empty(p.id, stamp));
          }
        }
        await documents.permanentlyDeletePage(p);
        expect(await local.getPageById(p.id), isNull);
        expect(await local.getNotebook(p.id), isNull);
        expect(
          await local.getNotebookPages(p.id, includeDeleted: true),
          isEmpty,
        );
        expect(await local.getTextDocument(p.id), isNull);
        expect(await local.getQuickNote(p.id), isNull);
        expect(remote.rows('pages'), isEmpty);
      }
    },
  );

  scenario(
    'permanent folder deletion cleans all capped children and keeps other documents',
    () async {
      final f = folder('trashed-folder').copyWith(deletedAt: stamp);
      await local.upsertFolder(f);
      remote.rows('folders').add(f.toSupabaseInsertMap());
      await seedNotebook(1); // An unrelated notebook must survive.
      for (var i = 0; i < 5; i++) {
        final p = page('child-$i', type: PageType.textdoc, folderId: f.id);
        await local.upsertPage(p);
        await local.upsertTextDocument(TextDocument.empty(p.id, stamp));
        remote.rows('pages').add(p.toSupabaseInsertMap());
      }
      await folders.permanentlyDeleteFolder(f);
      expect(await local.getFolderById(f.id), isNull);
      for (var i = 0; i < 5; i++) {
        expect(await local.getPageById('child-$i'), isNull);
        expect(await local.getTextDocument('child-$i'), isNull);
      }
      expect(await local.getNotebookPage('sheet-0'), isNotNull);
      expect(remote.rows('folders'), isEmpty);
      expect(remote.rows('pages').map((row) => row['id']), ['book']);
    },
  );

  scenario(
    'downloads every folder, document and subtype despite a smaller server cap',
    () async {
      for (var i = 0; i < 5; i++) {
        remote.rows('folders').add(folder('folder-$i').toSupabaseInsertMap());
        for (final type in [PageType.textdoc, PageType.quicknote]) {
          final p = page('$type-$i', type: type);
          remote.rows('pages').add(p.toSupabaseInsertMap());
          if (type == PageType.textdoc) {
            remote
                .rows('text_documents')
                .add(TextDocument.empty(p.id, stamp).toSupabaseUpsertMap());
          } else {
            remote
                .rows('quicknotes')
                .add(QuickNote.empty(p.id, stamp).toSupabaseUpsertMap());
          }
        }
      }
      await folders.syncAll(owner, manual: true);
      await documents.syncAll(owner, manual: true);
      expect(await local.getFolders(owner), hasLength(5));
      expect(await local.getPagesForUser(owner), hasLength(10));
      expect(await local.getTextDocument('textdoc-4'), isNotNull);
      expect(await local.getQuickNote('quicknote-4'), isNotNull);
      expect(
        remote.reads.where(
          (uri) =>
              uri.path.endsWith('/pages') &&
              uri.queryParameters['id']?.startsWith('gt.') == true,
        ),
        isNotEmpty,
      );
    },
  );

  scenario(
    'a capped notebook pull retains every valid local page and removes only confirmed deletions',
    () async {
      await seedNotebook(5);
      remote
          .rows('notebook_pages')
          .removeWhere((row) => row['id'] == 'sheet-3');
      await notebooks.syncNotebook(pageId: 'book', userId: owner, manual: true);
      expect((await local.getNotebookPages('book')).map((p) => p.id), [
        'sheet-0',
        'sheet-1',
        'sheet-2',
        'sheet-4',
      ]);
      expect(
        remote.reads.any(
          (uri) =>
              uri.path.endsWith('/notebook_pages') &&
              uri.queryParameters['id'] == 'eq.sheet-3',
        ),
        isTrue,
      );
    },
  );

  scenario('a failed later notebook batch never prunes local pages', () async {
    await seedNotebook(5);
    remote.rows('notebook_pages').removeLast();
    remote.failRead =
        (uri) =>
            uri.path.endsWith('/notebook_pages') &&
            uri.queryParameters['id']?.startsWith('gt.') == true;
    await notebooks.syncNotebook(pageId: 'book', userId: owner, manual: true);
    expect(await local.getNotebookPages('book'), hasLength(5));
  });

  scenario(
    'a repeated pagination batch fails safely instead of treating it as a complete snapshot',
    () async {
      await seedNotebook(5);
      remote.ignoreCursor = true;
      await notebooks.syncNotebook(pageId: 'book', userId: owner, manual: true);
      expect(await local.getNotebookPages('book'), hasLength(5));
      expect(
        remote.reads.where((uri) => uri.path.endsWith('/notebook_pages')),
        hasLength(2),
      );
    },
  );

  scenario(
    'same-timestamp favourites arrive without changing library order',
    () async {
      final f = folder('folder');
      final p = page('doc');
      await local.upsertFolder(f);
      await local.upsertPage(p);
      remote
          .rows('folders')
          .add(f.copyWith(isFavourite: true).toSupabaseInsertMap());
      remote
          .rows('pages')
          .add(p.copyWith(isFavourite: true).toSupabaseInsertMap());
      await folders.syncAll(owner, manual: true);
      await documents.syncAll(owner, manual: true);
      expect((await local.getFolderById(f.id))!.isFavourite, isTrue);
      expect((await local.getPageById(p.id))!.isFavourite, isTrue);
      expect((await local.getFolderById(f.id))!.updatedAt, stamp);
      expect((await local.getPageById(p.id))!.updatedAt, stamp);
      remote.rows('folders').single['is_favourite'] = false;
      remote.rows('pages').single['is_favourite'] = false;
      await folders.syncAll(owner, manual: true);
      await documents.syncAll(owner, manual: true);
      expect((await local.getFolderById(f.id))!.isFavourite, isFalse);
      expect((await local.getPageById(p.id))!.isFavourite, isFalse);
    },
  );

  scenario(
    'permanently deleted folders remove synced child documents in one pass',
    () async {
      final f = folder('gone');
      final p = page('child', folderId: f.id);
      await local.upsertFolder(f);
      await local.upsertPage(p);
      await local.upsertTextDocument(
        TextDocument.empty(p.id, stamp).copyWith(syncStatus: SyncStatus.synced),
      );
      await folders.syncAll(owner, manual: true);
      expect(await local.getFolderById(f.id), isNull);
      expect(await local.getPageById(p.id), isNull);
      expect(await local.getTextDocument(p.id), isNull);
    },
  );

  scenario(
    'standalone deletion respects account and selected document types',
    () async {
      final p = page('gone', type: PageType.textdoc);
      final other = NotePage(
        id: 'other',
        userId: 'other-user',
        pageType: PageType.textdoc,
        createdAt: stamp,
        updatedAt: stamp,
      );
      final unselected = page('unselected', type: PageType.quicknote);
      await local.upsertPage(p);
      await local.upsertPage(other);
      await local.upsertPage(unselected);
      await documents.syncAll(
        owner,
        manual: true,
        selection: const ManualSyncSelection(pageTypes: {PageType.textdoc}),
      );
      expect(await local.getPageById(p.id), isNull);
      expect(await local.getPageById(other.id), isNotNull);
      expect(await local.getPageById(unselected.id), isNotNull);
    },
  );

  scenario(
    'folder reconciliation preserves pending content and unselected children',
    () async {
      final f = folder('gone');
      await local.upsertFolder(f);
      final p = page('pending', type: PageType.textdoc, folderId: f.id);
      final unselected = page(
        'quick',
        type: PageType.quicknote,
        folderId: f.id,
      );
      await local.upsertPage(p);
      await local.upsertPage(unselected);
      await local.upsertTextDocument(TextDocument.empty(p.id, stamp));
      await folders.syncAll(
        owner,
        manual: true,
        selection: const ManualSyncSelection(pageTypes: {PageType.textdoc}),
      );
      expect(await local.getFolderById(f.id), isNotNull);
      expect(await local.getPageById(p.id), isNotNull);
      expect(await local.getTextDocument(p.id), isNotNull);
      expect(await local.getPageById(unselected.id), isNotNull);
    },
  );

  scenario(
    'a document found by the final lookup survives an empty list response',
    () async {
      final p = page('late');
      await local.upsertPage(p);
      remote.beforeRead = (uri) async {
        if (uri.path.endsWith('/pages') &&
            uri.queryParameters['id'] == 'eq.late') {
          remote.rows('pages').add(p.toSupabaseInsertMap());
        }
      };
      await documents.syncAll(owner, manual: true);
      expect(await local.getPageById(p.id), isNotNull);
    },
  );

  scenario(
    'local edits during a deletion lookup survive reconciliation',
    () async {
      final p = page('edited');
      await local.upsertPage(p);
      remote.beforeRead = (uri) async {
        if (uri.path.endsWith('/pages') &&
            uri.queryParameters['id'] == 'eq.edited') {
          await local.upsertPage(
            p.copyWith(isFavourite: true, syncStatus: SyncStatus.pendingUpdate),
          );
        }
      };
      await documents.syncAll(owner, manual: true);
      expect((await local.getPageById(p.id))!.isPendingSync, isTrue);
    },
  );

  scenario(
    'pending capture outbox and notebook edits prevent document removal',
    () async {
      final p = page('captured');
      await local.upsertPage(p);
      await local.upsertTextDocument(
        TextDocument.empty(p.id, stamp).copyWith(syncStatus: SyncStatus.synced),
        capture: CaptureHistory(
          id: 'capture',
          userId: owner,
          pageId: p.id,
          payload: {'sources': []},
        ),
      );
      final book = page('pending-book');
      await local.upsertPage(book);
      await local.upsertNotebook(
        Notebook(pageId: book.id, createdAt: stamp, updatedAt: stamp),
      );
      await local.upsertNotebookPage(
        NotebookPage.paper(
          id: 'unsaved',
          notebookId: book.id,
          pageNumber: 1,
          paperTemplate: PaperTemplate.blank,
          now: stamp,
        ).copyWith(syncStatus: SyncStatus.pendingUpdate),
      );
      await local.deleteSyncedPageIfUnchanged(p, canApply: () => true);
      await local.deleteSyncedPageIfUnchanged(book, canApply: () => true);
      expect(await local.getPageById(p.id), isNotNull);
      expect(await local.pendingCaptureHistory(owner), hasLength(1));
      expect(await local.getNotebookPage('unsaved'), isNotNull);
    },
  );

  scenario('account change during a pull stops merges and deletion', () async {
    await local.upsertPage(page('local'));
    remote.rows('pages').add(page('remote').toSupabaseInsertMap());
    remote.beforeRead = (uri) async {
      if (uri.path.endsWith('/pages')) {
        await Supabase.instance.client.auth.setInitialSession(
          jsonEncode(testSession('other-user').toJson()),
        );
      }
    };
    await documents.syncAll(owner, manual: true);
    expect(await local.getPageById('local'), isNotNull);
    expect(await local.getPageById('remote'), isNull);
  });

  scenario('updates matching no remote row stay pending', () async {
    final p = page('missing').copyWith(syncStatus: SyncStatus.pendingUpdate);
    final f = folder(
      'missing-folder',
    ).copyWith(syncStatus: FolderSyncStatus.pendingUpdate);
    await local.upsertPage(p);
    await local.upsertFolder(f);
    await folders.syncAll(owner, manual: true);
    await documents.syncAll(owner, manual: true);
    expect((await local.getPageById(p.id))!.isPendingSync, isTrue);
    expect((await local.getFolderById(f.id))!.isPendingSync, isTrue);
  });

  scenario(
    'a failed folder or document batch preserves missing local rows',
    () async {
      await local.upsertFolder(folder('local-folder'));
      await local.upsertPage(page('local-page'));
      for (var i = 0; i < 5; i++) {
        remote
            .rows('folders')
            .add(folder('remote-folder-$i').toSupabaseInsertMap());
        remote.rows('pages').add(page('remote-page-$i').toSupabaseInsertMap());
      }
      remote.failRead =
          (uri) => uri.queryParameters['id']?.startsWith('gt.') == true;
      await folders.syncAll(owner, manual: true);
      await documents.syncAll(owner, manual: true);
      expect(await local.getFolderById('local-folder'), isNotNull);
      expect(await local.getPageById('local-page'), isNotNull);
      expect(await local.getFolderById('remote-folder-0'), isNull);
      expect(await local.getPageById('remote-page-0'), isNull);
    },
  );

  scenario(
    'remote favourites cannot overwrite pending local choices after failed uploads',
    () async {
      final f = folder(
        'folder',
      ).copyWith(isFavourite: true, syncStatus: FolderSyncStatus.pendingUpdate);
      final p = page(
        'doc',
      ).copyWith(isFavourite: true, syncStatus: SyncStatus.pendingUpdate);
      await local.upsertFolder(f);
      await local.upsertPage(p);
      remote.rows('folders').add(folder(f.id).toSupabaseInsertMap());
      remote.rows('pages').add(page(p.id).toSupabaseInsertMap());
      remote.failWrites = true;
      await folders.syncAll(owner, manual: true);
      await documents.syncAll(owner, manual: true);
      expect((await local.getFolderById(f.id))!.isFavourite, isTrue);
      expect((await local.getPageById(p.id))!.isFavourite, isTrue);
      expect((await local.getFolderById(f.id))!.isPendingSync, isTrue);
      expect((await local.getPageById(p.id))!.isPendingSync, isTrue);
    },
  );

  scenario('notebook edits during a final deletion lookup survive', () async {
    await seedNotebook(1);
    remote.rows('notebook_pages').clear();
    remote.beforeRead = (uri) async {
      if (uri.path.endsWith('/notebook_pages') &&
          uri.queryParameters['id'] == 'eq.sheet-0') {
        final current = (await local.getNotebookPage('sheet-0'))!;
        await local.upsertNotebookPage(
          current.copyWith(
            revision: current.revision + 1,
            syncStatus: SyncStatus.pendingUpdate,
          ),
        );
      }
    };
    await notebooks.syncNotebook(pageId: 'book', userId: owner, manual: true);
    expect(
      (await local.getNotebookPage('sheet-0'))!.syncStatus,
      SyncStatus.pendingUpdate,
    );
  });

  scenario(
    'pending child edits arriving during deletion preserve the synced parent',
    () async {
      final p = page('doc', type: PageType.textdoc);
      await local.upsertPage(p);
      remote.beforeRead = (uri) async {
        if (uri.path.endsWith('/pages') &&
            uri.queryParameters['id'] == 'eq.doc') {
          await local.upsertTextDocument(TextDocument.empty(p.id, stamp));
        }
      };
      await documents.syncAll(owner, manual: true);
      expect(await local.getPageById(p.id), isNotNull);
      expect(
        (await local.getTextDocument(p.id))!.syncStatus,
        SyncStatus.pendingCreate,
      );
    },
  );

  scenario(
    'large subtype downloads use bounded ID batches and keep their last rows',
    () async {
      remote.cap = 37;
      for (var i = 0; i < 205; i++) {
        final p = page(
          'doc-${i.toString().padLeft(3, '0')}',
          type: PageType.textdoc,
        );
        remote.rows('pages').add(p.toSupabaseInsertMap());
        remote
            .rows('text_documents')
            .add(TextDocument.empty(p.id, stamp).toSupabaseUpsertMap());
      }
      await documents.syncAll(owner, manual: true);
      expect(await local.getPagesForUser(owner), hasLength(205));
      expect(await local.getTextDocument('doc-204'), isNotNull);
      final contentQueries = remote.reads.where(
        (uri) => uri.path.endsWith('/text_documents'),
      );
      expect(contentQueries.length, greaterThan(3));
      for (final uri in contentQueries) {
        final filter = uri.queryParametersAll['page_id']!.firstWhere(
          (value) => value.startsWith('in.('),
        );
        expect(filter.startsWith('in.('), isTrue);
        expect(filter.split(',').length, lessThanOrEqualTo(100));
      }
    },
  );

  scenario(
    'a local favourite saved while a pull is in flight wins over its stale response',
    () async {
      final f = folder('folder');
      final p = page('doc');
      await local.upsertFolder(f);
      await local.upsertPage(p);
      remote.rows('folders').add(f.toSupabaseInsertMap());
      remote.rows('pages').add(p.toSupabaseInsertMap());
      remote.beforeRead = (uri) async {
        if (uri.path.endsWith('/folders') &&
            !uri.queryParameters.containsKey('id')) {
          await local.upsertFolder(f.copyWith(isFavourite: true));
        }
        if (uri.path.endsWith('/pages') &&
            !uri.queryParameters.containsKey('id')) {
          await local.upsertPage(p.copyWith(isFavourite: true));
        }
      };
      await folders.syncAll(owner, manual: true);
      await documents.syncAll(owner, manual: true);
      expect((await local.getFolderById(f.id))!.isFavourite, isTrue);
      expect((await local.getPageById(p.id))!.isFavourite, isTrue);
    },
  );
}
