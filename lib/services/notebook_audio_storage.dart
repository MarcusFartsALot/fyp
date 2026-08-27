import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/notebook_audio_recording.dart';

typedef NotebookAudioDirectoryProvider = Future<Directory> Function();
typedef NotebookAudioIdGenerator = String Function();
typedef NotebookAudioClock = DateTime Function();

abstract interface class NotebookAudioStore {
  Future<String> createRecordingPath(String notebookId);

  Future<List<NotebookAudioRecording>> load(String notebookId);

  Future<NotebookAudioRecording> registerRecording({
    required String notebookId,
    required String localPath,
    required Duration duration,
    String? title,
  });

  Future<void> upsert(NotebookAudioRecording recording);

  Future<void> remove({
    required String notebookId,
    required String recordingId,
  });
}

/// Stores Notebook audio and its transcript metadata under app documents.
///
/// Layout:
/// `jm_notes/notebook_audio/<notebook-id>/recordings.json`
/// `jm_notes/notebook_audio/<notebook-id>/<recording-id>.wav`
class LocalNotebookAudioStore implements NotebookAudioStore {
  LocalNotebookAudioStore({
    NotebookAudioDirectoryProvider? documentsDirectory,
    NotebookAudioIdGenerator? idGenerator,
    NotebookAudioClock? clock,
  }) : _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory,
       _idGenerator = idGenerator ?? const Uuid().v4,
       _clock = clock ?? DateTime.now;

  static const _manifestName = 'recordings.json';

  final NotebookAudioDirectoryProvider _documentsDirectory;
  final NotebookAudioIdGenerator _idGenerator;
  final NotebookAudioClock _clock;

  Future<Directory> _notebookDirectory(String notebookId) async {
    final documents = await _documentsDirectory();
    final safeNotebookId = notebookId.replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '_',
    );
    final directory = Directory(
      p.join(documents.path, 'jm_notes', 'notebook_audio', safeNotebookId),
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  @override
  Future<String> createRecordingPath(String notebookId) async {
    final directory = await _notebookDirectory(notebookId);
    return p.join(directory.path, '${_idGenerator()}.wav');
  }

  @override
  Future<List<NotebookAudioRecording>> load(String notebookId) async {
    final directory = await _notebookDirectory(notebookId);
    final manifest = File(p.join(directory.path, _manifestName));
    if (!await manifest.exists()) return const [];
    try {
      final decoded = jsonDecode(await manifest.readAsString());
      if (decoded is! List) return const [];
      final recordings = decoded
          .map(NotebookAudioRecording.tryFromJson)
          .whereType<NotebookAudioRecording>()
          .where((recording) => recording.notebookId == notebookId)
          .toList(growable: false);
      return _newestFirst(recordings);
    } catch (_) {
      // A damaged local manifest must not crash the Notebook editor.
      return const [];
    }
  }

  @override
  Future<NotebookAudioRecording> registerRecording({
    required String notebookId,
    required String localPath,
    required Duration duration,
    String? title,
  }) async {
    final file = File(localPath);
    if (!await file.exists()) {
      throw FileSystemException(
        'The audio recording is unavailable.',
        localPath,
      );
    }
    final existing = await load(notebookId);
    final now = _clock().toUtc();
    final normalizedTitle = title?.trim() ?? '';
    final recording = NotebookAudioRecording(
      id: _idGenerator(),
      notebookId: notebookId,
      title:
          normalizedTitle.isEmpty
              ? 'Audio Clip ${_nextClipNumber(existing)}'
              : normalizedTitle,
      localPath: file.path,
      durationMilliseconds: duration.inMilliseconds.clamp(0, 1 << 31).toInt(),
      sizeBytes: await file.length(),
      createdAt: now,
      updatedAt: now,
    );
    await _write(notebookId, <NotebookAudioRecording>[...existing, recording]);
    return recording;
  }

  @override
  Future<void> upsert(NotebookAudioRecording recording) async {
    final existing = await load(recording.notebookId);
    final index = existing.indexWhere((item) => item.id == recording.id);
    final updated = List<NotebookAudioRecording>.from(existing);
    if (index == -1) {
      updated.add(recording);
    } else {
      updated[index] = recording;
    }
    await _write(recording.notebookId, updated);
  }

  @override
  Future<void> remove({
    required String notebookId,
    required String recordingId,
  }) async {
    final existing = await load(notebookId);
    final removed = existing
        .where((recording) => recording.id == recordingId)
        .toList(growable: false);
    await _write(
      notebookId,
      existing
          .where((recording) => recording.id != recordingId)
          .toList(growable: false),
    );
    if (removed.isEmpty) return;

    // The manifest is local JSON and can be corrupted or manually edited.
    // Never let an untrusted path delete a file outside this Notebook folder.
    final directory = await _notebookDirectory(notebookId);
    final directoryPath = p.normalize(p.absolute(directory.path));
    for (final recording in removed) {
      final recordingPath = p.normalize(p.absolute(recording.localPath));
      if (!p.isWithin(directoryPath, recordingPath)) continue;
      final file = File(recordingPath);
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _write(
    String notebookId,
    List<NotebookAudioRecording> recordings,
  ) async {
    final directory = await _notebookDirectory(notebookId);
    final manifest = File(p.join(directory.path, _manifestName));
    await manifest.writeAsString(
      jsonEncode(
        _newestFirst(
          recordings,
        ).map((recording) => recording.toJson()).toList(growable: false),
      ),
      flush: true,
    );
  }
}

List<NotebookAudioRecording> _newestFirst(
  Iterable<NotebookAudioRecording> recordings,
) {
  final result = recordings.toList(growable: false);
  result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return result;
}

int _nextClipNumber(Iterable<NotebookAudioRecording> recordings) {
  final pattern = RegExp(r'^Audio Clip (\d+)$');
  var largest = 0;
  for (final recording in recordings) {
    final match = pattern.firstMatch(recording.title);
    final value = match == null ? null : int.tryParse(match.group(1)!);
    if (value != null && value > largest) largest = value;
  }
  return largest + 1;
}
