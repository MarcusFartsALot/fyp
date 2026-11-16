import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/ai_notes.dart';
import 'package:jm_notes/data/capture_history.dart';
import 'package:jm_notes/services/summarized_notes_store.dart';
import 'package:jm_notes/services/capture_archive_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'summaries survive reopening, retain sources, and stay account/document scoped',
    () async {
      final root = await Directory.systemTemp.createTemp('jm-summary-');
      addTearDown(() => root.delete(recursive: true));
      const owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
      final source = await File(
        '${root.path}/clip.wav',
      ).writeAsBytes([1, 2, 3]);
      final store = LocalSummarizedNotesStore(documents: () async => root);
      final note = SummarizedNote(
        userId: owner,
        createdAt: DateTime.utc(2026),
        result: AiNotesResult(
          jobId: 'summary',
          documentId: 'notebook',
          markdown: '# Lecture notes\n\nMain points',
          sourceCount: 1,
          sources: [
            CaptureSource(
              path: source.path,
              text: 'Original transcript',
              kind: 'audio',
              capturedAt: DateTime.utc(2026),
              durationSeconds: 20,
            ),
          ],
        ),
      );
      await Future.wait([store.save(note), store.save(note)]);
      await source.delete();
      final reopened = LocalSummarizedNotesStore(documents: () async => root);
      final notes = await reopened.load(owner, 'notebook');
      expect(notes, hasLength(1));
      expect(notes.single.title, 'Lecture notes');
      expect(notes.single.result.sources.single.text, 'Original transcript');
      expect(
        await File(notes.single.result.sources.single.path).readAsBytes(),
        [1, 2, 3],
      );
      expect(await reopened.load('other-owner', 'notebook'), isEmpty);
      expect(await reopened.load(owner, 'other-document'), isEmpty);
      await reopened.markAdded(notes.single);
      await reopened.save(note);
      expect((await store.load(owner, 'notebook')).single.added, isTrue);
      final insertedArchive = CaptureArchiveStore(
        root: () async => Directory('${root.path}/inserted'),
      );
      final inserted = await insertedArchive.stage(owner, notes.single.result);
      final cachedSource = File(notes.single.result.sources.single.path);
      await reopened.remove(notes.single);
      expect(await store.load(owner, 'notebook'), isEmpty);
      expect(await cachedSource.exists(), isFalse);
      expect(
        await File(
          inserted.sources.single['local_path'] as String,
        ).readAsBytes(),
        [1, 2, 3],
      );
      await reopened.remove(notes.single);
    },
  );
}
