import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:jm_notes/data/ai_notes.dart';
import 'package:jm_notes/data/capture_history.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/local/local_database.dart';
import 'package:jm_notes/repositories/capture_history_repository.dart';
import 'package:jm_notes/services/capture_archive_store.dart';
import 'package:jm_notes/services/manual_sync_selection.dart';
import 'package:jm_notes/services/capture_sync_lock.dart';
import 'dart:async';

class Remote implements CaptureHistoryRemote {
  final calls = <CaptureHistory>[];
  bool fail = false;
  @override
  Future<void> save(CaptureHistory history, void Function() check) async {
    check();
    calls.add(history);
    if (fail) throw const SocketException('offline');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const owner = '10000000-0000-4000-8000-000000000001';
  const pageId = '20000000-0000-4000-8000-000000000001';
  const other = '10000000-0000-4000-8000-000000000002';
  late Directory dir;
  late LocalDatabase db;
  late CaptureArchiveStore store;
  late Remote remote;
  late CaptureHistoryRepository repo;
  late NotePage page;
  bool online = true, enabled = true;
  String? signedIn = owner;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('jm_capture_test_');
    db = LocalDatabase.forTesting(documents: () async => dir, factory: databaseFactoryFfi);
    store = CaptureArchiveStore(root: () async => dir);
    remote = Remote();
    online = enabled = true;
    signedIn = owner;
    repo = CaptureHistoryRepository(local: db, store: store, remote: remote,
      online: () async => online, canSync: (manual) => manual || enabled, currentUser: () => signedIn);
    page = NotePage(id: pageId, userId: owner, pageType: PageType.textdoc,
      createdAt: DateTime.utc(2026), updatedAt: DateTime.utc(2026));
    await db.upsertPage(page);
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<AiNotesResult> result({String job = 'job-one', bool audio = false}) async {
    final file = File('${dir.path}/original${audio ? '.m4a' : '.png'}');
    await file.writeAsBytes(audio ? [1,2,3,4] : base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII='));
    return AiNotesResult(jobId: job, documentId: pageId, markdown: '# Topic\n\n- Useful evidence', sourceCount: 1,
      modelUsed: 'test-model', promptVersion: 'test-prompt', sources: [CaptureSource(
        path: file.path, text: 'Workshop evidence', kind: audio ? 'audio' : 'glasses',
        capturedAt: DateTime.utc(2026), durationSeconds: audio ? 12 : null,
      )]);
  }

  Future<CaptureHistory> commit(AiNotesResult output) async {
    final history = (await repo.stage(owner, output))!;
    await db.upsertTextDocument(TextDocument.empty(pageId, DateTime.utc(2026))
      .copyWith(contentDelta: output.delta, plainText: output.markdown), capture: history);
    return history;
  }

  test('accepted image metadata and document persist together across reopening', () async {
    final output = await result();
    final history = await commit(output);
    expect(history.payload['device_type'], 'rayban_meta');
    final source = history.sources.single;
    expect(source['width_px'], 1);
    expect(source['sequence_order'], 1);
    expect(source['text'], 'Workshop evidence');
    expect(source['storage_path'], startsWith('$owner/$pageId/${history.id}/'));
    await db.close();
    expect((await db.getTextDocument(pageId))!.plainText, output.markdown);
    expect((await db.pendingCaptureHistory(owner)).single.id, history.id);
    expect(await db.pendingCaptureHistory(other), isEmpty);
  });

  test('invalid ownership rolls back notes and outbox and removes staged copies', () async {
    final output = await result();
    final history = (await repo.stage(other, output))!;
    await expectLater(db.upsertTextDocument(TextDocument.empty(pageId, DateTime.utc(2026)), capture: history), throwsStateError);
    expect(await db.getTextDocument(pageId), isNull);
    expect(await db.pendingCaptureHistory(other), isEmpty);
    await repo.discardUncommitted(history);
    expect(await File(history.sources.single['local_path'] as String).exists(), false);
    expect(await File(output.sources.single.path).exists(), true);
  });

  test('cancel before save removes archive without touching source originals', () async {
    final output = await result();
    final history = (await repo.stage(owner, output))!;
    await repo.discardUncommitted(history);
    expect(await db.pendingCaptureHistory(owner), isEmpty);
    expect(await File(history.sources.single['local_path'] as String).exists(), false);
    expect(await File(output.sources.single.path).exists(), true);
  });

  test('offline, disabled sync and unselected document retain pending sources', () async {
    final history = await commit(await result(audio: true));
    expect(history.sources.single['duration_seconds'], 12);
    online = false;
    await repo.synchronize(owner);
    online = true;
    enabled = false;
    await repo.synchronize(owner);
    await repo.synchronize(owner, manual: true, selection: const ManualSyncSelection(pageTypes: {PageType.notebook}));
    expect(remote.calls, isEmpty);
    expect(await File(history.sources.single['local_path'] as String).exists(), true);
    await repo.synchronize(owner, manual: true);
    expect(remote.calls.length, 1);
    expect(await db.pendingCaptureHistory(owner), isEmpty);
  });

  test('failed sync retries same session and purges upload copies only on success', () async {
    final output = await result();
    final history = await commit(output);
    remote.fail = true;
    expect(await repo.synchronize(owner), false);
    expect(await File(history.sources.single['local_path'] as String).exists(), true);
    expect((await repo.stage(owner, output))!.id, history.id);
    remote.fail = false;
    expect(await repo.synchronize(owner), true);
    expect(remote.calls.map((c) => c.id).toSet(), {history.id});
    expect(await File(history.sources.single['local_path'] as String).exists(), false);
    expect(await File(output.sources.single.path).exists(), true);
    await commit(output);
    expect(await db.pendingCaptureHistory(owner), isEmpty);
  });

  test('account change and trashed document cannot upload history', () async {
    await commit(await result());
    signedIn = other;
    await expectLater(repo.synchronize(owner), throwsStateError);
    signedIn = owner;
    await db.upsertPage(page.copyWith(deletedAt: DateTime.utc(2026)));
    await repo.synchronize(owner);
    expect(remote.calls, isEmpty);
  });

  test('canvas pages and capture outbox commit once on repeated delivery', () async {
    final output = await result();
    final history = (await repo.stage(owner, output))!;
    final generated = [NotebookPage.paper(id: 'sheet', notebookId: pageId, pageNumber: 0,
      paperTemplate: PaperTemplate.blank, now: DateTime.utc(2026))];
    final first = await db.appendOwnedNotebookPages(notebookId: pageId, userId: owner, pages: generated, capture: history);
    final retry = await db.appendOwnedNotebookPages(notebookId: pageId, userId: owner, pages: generated, capture: history);
    expect(first.inserted, true);
    expect(retry.inserted, false);
    expect((await db.getNotebookPages(pageId)).length, 1);
    expect((await db.pendingCaptureHistory(owner)).length, 1);
  });

  test('permanent deletion waits for an active capture upload', () async {
    final release = Completer<void>();
    final events = <String>[];
    final upload = CaptureSyncLock.run(pageId, () async { events.add('upload'); await release.future; events.add('uploaded'); });
    final delete = CaptureSyncLock.run(pageId, () async => events.add('deleted'));
    await Future<void>.delayed(Duration.zero);
    expect(events, ['upload']);
    release.complete();
    await Future.wait([upload, delete]);
    expect(events, ['upload','uploaded','deleted']);
  });
}
