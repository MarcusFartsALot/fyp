import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_audio_recording.dart';
import 'package:jm_notes/services/notebook_audio_storage.dart';

void main() {
  test('persists Notebook recording metadata and transcript locally', () async {
    final root = await Directory.systemTemp.createTemp(
      'jm_notebook_audio_store_test_',
    );
    addTearDown(() => root.delete(recursive: true));
    final ids = <String>['file', 'recording'].iterator;
    final now = DateTime.utc(2026, 8, 26, 10, 11);
    final store = LocalNotebookAudioStore(
      documentsDirectory: () async => root,
      idGenerator: () {
        ids.moveNext();
        return ids.current;
      },
      clock: () => now,
    );

    final path = await store.createRecordingPath('notebook/1');
    expect(path, endsWith('.wav'));
    await File(path).writeAsBytes(<int>[1, 2, 3, 4]);
    final saved = await store.registerRecording(
      notebookId: 'notebook/1',
      localPath: path,
      duration: const Duration(seconds: 6),
    );
    final completed = saved.copyWith(
      transcript: 'Today we covered offline-first storage.',
      transcribedAt: now.add(const Duration(minutes: 1)),
      transcriptionStatus: NotebookAudioTranscriptionStatus.completed,
      updatedAt: now.add(const Duration(minutes: 1)),
    );
    await store.upsert(completed);

    final restored = await store.load('notebook/1');

    expect(restored, hasLength(1));
    expect(restored.single.id, 'recording');
    expect(restored.single.title, 'Audio Clip 1');
    expect(restored.single.duration, const Duration(seconds: 6));
    expect(restored.single.sizeBytes, 4);
    expect(
      restored.single.transcript,
      'Today we covered offline-first storage.',
    );
    expect(
      restored.single.transcriptionStatus,
      NotebookAudioTranscriptionStatus.completed,
    );
  });

  test('an interrupted transcription restores as retryable failure', () {
    final recording = NotebookAudioRecording(
      id: 'audio-1',
      notebookId: 'notebook-1',
      title: 'Audio Clip 1',
      localPath: '/recording.m4a',
      durationMilliseconds: 1000,
      sizeBytes: 2,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      transcriptionStatus: NotebookAudioTranscriptionStatus.transcribing,
    );

    final restored = NotebookAudioRecording.tryFromJson(recording.toJson())!;

    expect(
      restored.transcriptionStatus,
      NotebookAudioTranscriptionStatus.failed,
    );
    expect(restored.transcriptionError, contains('interrupted'));
  });

  test(
    'removing a recording cannot delete a file outside its Notebook folder',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jm_notebook_audio_remove_test_',
      );
      addTearDown(() => root.delete(recursive: true));
      final external = File(
        '${root.path}${Platform.pathSeparator}do-not-delete.m4a',
      );
      await external.writeAsBytes(<int>[9]);
      final directory = Directory(
        '${root.path}${Platform.pathSeparator}jm_notes'
        '${Platform.pathSeparator}notebook_audio'
        '${Platform.pathSeparator}notebook-safe',
      );
      await directory.create(recursive: true);
      final recording = NotebookAudioRecording(
        id: 'outside',
        notebookId: 'notebook-safe',
        title: 'Audio Clip 1',
        localPath: external.path,
        durationMilliseconds: 1,
        sizeBytes: 1,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      await File(
        '${directory.path}${Platform.pathSeparator}recordings.json',
      ).writeAsString(jsonEncode(<Object>[recording.toJson()]));
      final store = LocalNotebookAudioStore(
        documentsDirectory: () async => root,
      );

      await store.remove(notebookId: 'notebook-safe', recordingId: 'outside');

      expect(await external.exists(), isTrue);
      expect(await store.load('notebook-safe'), isEmpty);
    },
  );
}
