import 'package:jm_notes/data/capture_history.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/folder_model.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/quicknote_model.dart';
import 'package:jm_notes/data/sync_status.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/repositories/folder_repository.dart';
import 'package:jm_notes/repositories/notebook_repository.dart';
import 'package:jm_notes/repositories/textdoc_repository.dart';
import 'package:jm_notes/services/connectivity_service.dart';
import 'package:jm_notes/services/sync_preference_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'library_features_test.dart' show MemoryLibrary;
import 'support/fake_auth_client.dart';

// Allow only this test's zone to use its local HTTP server instead of Flutter's
// widget-test HTTP stub. No production endpoint or account is used.
class _LocalHttp extends HttpOverrides {}

class _Local extends MemoryLibrary {
  final documents = <String, TextDocument>{};
  @override
  Future<List<NotePage>> getSyncedPagesForUser(String userId) async =>
      pages.values
          .where((p) => p.userId == userId && !p.isPendingSync)
          .toList();
  @override
  Future<List<Folder>> getSyncedFoldersForUser(String userId) async =>
      folders.values
          .where((f) => f.userId == userId && !f.isPendingSync)
          .toList();
  @override
  Future<void> mergeRemotePage(
    NotePage remote, {
    required NotePage? expectedLocal,
    required bool Function() canApply,
  }) async {
    final local = pages[remote.id];
    if (!canApply() || local?.isPendingSync == true) return;
    pages[remote.id] =
        local == null || remote.updatedAt.isAfter(local.updatedAt)
            ? remote
            : local.copyWith(isFavourite: remote.isFavourite);
  }

  @override
  Future<void> mergeRemoteFolder(
    Folder remote, {
    required Folder? expectedLocal,
    required bool Function() canApply,
  }) async {
    final local = folders[remote.id];
    if (!canApply() || local?.isPendingSync == true) return;
    folders[remote.id] =
        local == null || remote.updatedAt.isAfter(local.updatedAt)
            ? remote
            : local.copyWith(isFavourite: remote.isFavourite);
  }

  @override
  Future<void> deleteSyncedPageIfUnchanged(
    NotePage expected, {
    required bool Function() canApply,
  }) async {
    if (canApply() && pages[expected.id] == expected) pages.remove(expected.id);
  }

  @override
  Future<QuickNote?> getQuickNote(String id) async => null;
  @override
  Future<Notebook?> getNotebook(String id) async => null;
  @override
  Future<TextDocument?> getTextDocument(String id) async => documents[id];
  @override
  Future<void> upsertTextDocument(
    TextDocument document, {
    CaptureHistory? capture,
  }) async {
    documents[document.pageId] = document;
  }

  @override
  Future<List<NotePage>> getPendingPages(String userId) async =>
      pages.values
          .where((p) => p.userId == userId && p.syncStatus != SyncStatus.synced)
          .toList();
  @override
  Future<List<TextDocument>> getPendingTextDocuments(String userId) async =>
      documents.values
          .where(
            (d) =>
                pages[d.pageId]?.userId == userId &&
                d.syncStatus != SyncStatus.synced,
          )
          .toList();
  @override
  Future<List<QuickNote>> getPendingQuickNotes(String userId) async => [];
  @override
  Future<List<Folder>> getPendingFolders(String userId) async =>
      folders.values
          .where(
            (f) =>
                f.userId == userId && f.syncStatus != FolderSyncStatus.synced,
          )
          .toList();
  @override
  Future<bool> touchPageContent({
    required String pageId,
    required String userId,
    required DateTime modifiedAt,
  }) async {
    final page = pages[pageId]!;
    if (page.userId != userId) return false;
    pages[pageId] = page.copyWith(
      updatedAt: modifiedAt,
      syncStatus:
          page.syncStatus == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate
              : SyncStatus.pendingUpdate,
    );
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'offline writes stay pending; SDK uploads the latest content after reconnect and survives a failed pull',
    () => HttpOverrides.runWithHttpOverrides(() async {
      SharedPreferences.setMockInitialValues({});
      await SyncPreferenceService.instance.initializeForUser('original-user');
      var online = false;
      const channel = MethodChannel('dev.fluttercommunity.plus/connectivity');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => [online ? 'wifi' : 'none'],
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <String>[];
      final remote = <String, Map<String, Map<String, dynamic>>>{};
      var failPull = false;
      server.listen((request) async {
        final table = request.uri.pathSegments.last;
        requests.add('${request.method} $table');
        request.response.headers.contentType = ContentType.json;
        final rows = remote.putIfAbsent(table, () => {});
        if (request.method == 'GET') {
          if (failPull) {
            request.response.statusCode = 503;
            request.response.write(
              jsonEncode({'message': 'Temporarily unavailable', 'code': '503'}),
            );
          } else {
            var result = rows.values.toList();
            for (final entry in request.uri.queryParameters.entries) {
              if (entry.value.startsWith('gt.')) {
                result =
                    result
                        .where(
                          (row) =>
                              (row[entry.key] as String).compareTo(
                                entry.value.substring(3),
                              ) >
                              0,
                        )
                        .toList();
              } else if (entry.value.startsWith('eq.')) {
                result =
                    result
                        .where(
                          (row) => row[entry.key] == entry.value.substring(3),
                        )
                        .toList();
              }
            }
            final order =
                request.uri.queryParameters['order']?.split('.').first;
            if (order != null) {
              result.sort(
                (a, b) => (a[order] as String).compareTo(b[order] as String),
              );
            }
            request.response.write(jsonEncode(result));
          }
        } else {
          final data =
              jsonDecode(await utf8.decoder.bind(request).join())
                  as Map<String, dynamic>;
          final id = (data['id'] ?? data['page_id']) as String;
          rows[id] = data;
          request.response.statusCode = 201;
          request.response.write('[]');
        }
        await request.response.close();
      });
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
      final local = _Local();
      final folders = FolderRepository.forTesting(local: local);
      final pages = TextDocRepository.forTesting(local: local);
      final cloudOnly = NotePage(
        id: 'not-downloaded',
        userId: 'original-user',
        pageType: PageType.textdoc,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      local.pages[cloudOnly.id] = cloudOnly;
      await expectLater(
        pages.getOrCreateTextDocument(cloudOnly.id),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('not downloaded'),
          ),
        ),
      );
      expect(local.documents[cloudOnly.id], isNull);
      final canvasOnly = NotePage(
        id: 'canvas-not-downloaded',
        userId: 'original-user',
        pageType: PageType.notebook,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      local.pages[canvasOnly.id] = canvasOnly;
      final quickOnly = NotePage(
        id: 'quick-not-downloaded',
        userId: 'original-user',
        pageType: PageType.quicknote,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      local.pages[quickOnly.id] = quickOnly;
      await expectLater(
        pages.getOrCreateQuickNote(quickOnly.id),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('not downloaded'),
          ),
        ),
      );
      final notebooks = NotebookRepository.forTesting(
        local: local,
        pages: pages,
      );
      final unavailable = expectLater(
        notebooks.watchNotebook(canvasOnly.id).first,
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('not downloaded'),
          ),
        ),
      );
      await notebooks.loadInitial(
        pageId: canvasOnly.id,
        userId: canvasOnly.userId,
      );
      await unavailable;
      final folder = await folders.createFolder(
        userId: 'original-user',
        folderName: 'Offline',
      );
      final page = await pages.createPage(
        userId: 'original-user',
        folderId: folder.id,
        pageType: PageType.textdoc,
      );
      await pages.updateTextDocument(
        pageId: page.id,
        userId: page.userId,
        contentDelta: [
          {'insert': 'Edited offline\n'},
        ],
        plainText: 'Edited offline',
      );
      await Future<void>.delayed(Duration.zero);
      await folders.syncAll(page.userId);
      await pages.syncAll(page.userId);
      expect(requests, isEmpty);
      expect(local.pages[page.id]!.syncStatus, SyncStatus.pendingCreate);
      expect(local.documents[page.id]!.plainText, 'Edited offline');
      expect(local.documents[page.id]!.syncStatus, SyncStatus.pendingCreate);

      online = true;
      await ConnectivityService.instance.checkNow();
      await folders.syncAll(page.userId);
      await pages.syncAll(page.userId);
      expect(remote['folders']![folder.id]!['user_id'], page.userId);
      expect(
        remote['text_documents']![page.id]!['plain_text'],
        'Edited offline',
      );
      expect(local.pages[page.id]!.syncStatus, SyncStatus.synced);
      expect(local.documents[page.id]!.syncStatus, SyncStatus.synced);
      expect(
        requests.indexOf('POST pages'),
        lessThan(requests.indexOf('POST text_documents')),
      );

      failPull = true;
      await pages.syncAll(page.userId);
      expect(local.documents[page.id]!.plainText, 'Edited offline');
      failPull = false;
      await pages.syncAll(page.userId);
      expect(local.documents[page.id]!.plainText, 'Edited offline');
    }, _LocalHttp()),
  );
}
