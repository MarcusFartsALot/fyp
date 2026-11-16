import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/ai_notes.dart';
import '../data/capture_history.dart';
import 'capture_archive_store.dart';

class SummarizedNote {
  const SummarizedNote({
    required this.userId,
    required this.result,
    required this.createdAt,
    this.added = false,
  });
  final String userId;
  final AiNotesResult result;
  final DateTime createdAt;
  final bool added;

  String get title =>
      result.blocks.isEmpty ? 'Study notes' : result.blocks.first.plainText;

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'created_at': createdAt.toUtc().toIso8601String(),
    'added': added,
    'job_id': result.jobId,
    'document_id': result.documentId,
    'markdown': result.markdown,
    'source_count': result.sourceCount,
    'model_used': result.modelUsed,
    'prompt_version': result.promptVersion,
    'sources': [
      for (final source in result.sources)
        {
          'path': source.path,
          'text': source.text,
          'kind': source.kind,
          'captured_at': source.capturedAt.toUtc().toIso8601String(),
          'duration_seconds': source.durationSeconds,
        },
    ],
  };

  factory SummarizedNote.fromJson(Map<String, dynamic> json) => SummarizedNote(
    userId: json['user_id'] as String,
    createdAt: DateTime.parse(json['created_at'] as String),
    added: json['added'] == true,
    result: AiNotesResult(
      jobId: json['job_id'] as String,
      documentId: json['document_id'] as String,
      markdown: json['markdown'] as String,
      sourceCount: json['source_count'] as int,
      modelUsed: json['model_used'] as String?,
      promptVersion: json['prompt_version'] as String?,
      sources: [
        for (final value in json['sources'] as List)
          CaptureSource(
            path: value['path'] as String,
            text: value['text'] as String,
            kind: value['kind'] as String,
            capturedAt: DateTime.parse(value['captured_at'] as String),
            durationSeconds: value['duration_seconds'] as int?,
          ),
      ],
    ),
  );
}

abstract interface class SummarizedNotesStore {
  Future<List<SummarizedNote>> load(String userId, String documentId);
  Future<void> save(SummarizedNote note);
  Future<void> markAdded(SummarizedNote note);
  Future<void> remove(SummarizedNote note);
}

/// Generated drafts stay account/document scoped until the user inserts them.
class LocalSummarizedNotesStore implements SummarizedNotesStore {
  LocalSummarizedNotesStore({Future<Directory> Function()? documents})
    : _documents = documents ?? getApplicationDocumentsDirectory;
  final Future<Directory> Function() _documents;
  final Map<String, Future<void>> _writes = {};

  String _key(String value) =>
      base64Url.encode(utf8.encode(value)).replaceAll('=', '');

  Future<Directory> _directory(String userId, String documentId) async =>
      Directory(
        p.join(
          (await _documents()).path,
          'summarized_notes',
          _key(userId),
          _key(documentId),
        ),
      );

  @override
  Future<List<SummarizedNote>> load(String userId, String documentId) async {
    final directory = await _directory(userId, documentId);
    if (!await directory.exists()) return [];
    final notes = <SummarizedNote>[];
    await for (final entry in directory.list()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      final note = SummarizedNote.fromJson(
        jsonDecode(await entry.readAsString()) as Map<String, dynamic>,
      );
      if (note.userId == userId && note.result.documentId == documentId) {
        notes.add(note);
      }
    }
    return notes..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<void> save(SummarizedNote note) {
    final key = '${note.userId}/${note.result.documentId}/${note.result.jobId}';
    return _writes.putIfAbsent(
      key,
      () => _save(note).whenComplete(() {
        _writes.remove(key);
      }),
    );
  }

  Future<void> _save(SummarizedNote note) async {
    final directory = await _directory(note.userId, note.result.documentId);
    await directory.create(recursive: true);
    final target = File(
      p.join(directory.path, '${_key(note.result.jobId)}.json'),
    );
    if (await target.exists()) return;
    var result = note.result;
    if (result.sources.isNotEmpty) {
      // Use a separate archive so document sync cannot delete draft sources.
      final archive = CaptureArchiveStore(
        root:
            () async => Directory(
              p.join((await _documents()).path, 'summarized_note_sources'),
            ),
      );
      final history = await archive.stage(note.userId, result);
      result = result.withSources([
        for (final source in history.sources)
          CaptureSource(
            path: source['local_path'] as String,
            text: source['text'] as String,
            kind: source['kind'] as String,
            capturedAt: DateTime.parse(source['captured_at'] as String),
            durationSeconds: source['duration_seconds'] as int?,
          ),
      ]);
    }
    await _write(
      target,
      SummarizedNote(
        userId: note.userId,
        result: result,
        createdAt: note.createdAt,
      ),
    );
  }

  Future<void> _write(File target, SummarizedNote note) async {
    final temporary = File('${target.path}.tmp');
    await temporary.writeAsString(jsonEncode(note.toJson()), flush: true);
    await temporary.rename(target.path);
  }

  @override
  Future<void> markAdded(SummarizedNote note) async {
    final directory = await _directory(note.userId, note.result.documentId);
    await _write(
      File(p.join(directory.path, '${_key(note.result.jobId)}.json')),
      SummarizedNote(
        userId: note.userId,
        result: note.result,
        createdAt: note.createdAt,
        added: true,
      ),
    );
  }

  @override
  Future<void> remove(SummarizedNote note) async {
    final key = '${note.userId}/${note.result.documentId}/${note.result.jobId}';
    await _writes[key];
    final directory = await _directory(note.userId, note.result.documentId);
    final file = File(
      p.join(directory.path, '${_key(note.result.jobId)}.json'),
    );
    if (await file.exists()) await file.delete();
    if (note.result.sources.isEmpty) return;
    final archive = CaptureArchiveStore(
      root:
          () async => Directory(
            p.join((await _documents()).path, 'summarized_note_sources'),
          ),
    );
    try {
      await archive.remove(
        note.userId,
        CaptureHistory.sessionId(
          note.userId,
          note.result.documentId,
          note.result.jobId,
        ),
      );
    } on FileSystemException {
      // Metadata removal has completed. Android may still hold a cached source.
    }
  }
}
