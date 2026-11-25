import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../config/ai_notes_config.dart';
import '../config/ocr_config.dart';
import '../data/ai_notes.dart';
import '../data/capture_history.dart';
import 'ocr_text_service.dart';

/// Only copies owned by this batch are removed. Gallery originals are untouched.
class AiImageBatch {
  final List<String> paths = [];
  final Map<String, ({String kind, DateTime at})> _origins = {};

  List<CaptureSource> captureSources(
    List<String> text, {
    List<String>? imagePaths,
  }) {
    final selected = imagePaths ?? paths;
    if (text.length != selected.length) {
      throw StateError('Capture source mismatch');
    }
    return [
      for (final (i, path) in selected.indexed)
        CaptureSource(
          path: path,
          text: text[i],
          kind: _origins[path]?.kind ?? 'gallery',
          capturedAt: _origins[path]?.at ?? DateTime.now().toUtc(),
        ),
    ];
  }

  Directory? _directory;

  Future<Directory> _createWorkspace() async {
    final temporary = await getTemporaryDirectory();
    // Recover only this feature's abandoned workspaces after an app/process kill.
    await for (final entry in temporary.list(followLinks: false)) {
      if (entry is! Directory ||
          !p.basename(entry.path).startsWith('jm_ai_batch_')) {
        continue;
      }
      try {
        final age = DateTime.now().difference((await entry.stat()).modified);
        if (age > const Duration(days: 1)) await entry.delete(recursive: true);
      } on FileSystemException {
        // Android can reclaim temporary files independently.
      }
    }
    return Directory(
      p.join(temporary.path, 'jm_ai_batch_${const Uuid().v4()}'),
    ).create();
  }

  Future<void> add(List<String> sources, {String source = 'gallery'}) async {
    if (sources.isEmpty) return;
    final remaining = AiNotesConfig.maxImages - paths.length;
    if (sources.length > remaining) {
      throw AiNotesException(
        remaining <= 0
            ? 'Remove an image before adding another'
            : remaining == 1
            ? 'Choose one more image'
            : 'Choose up to $remaining images',
      );
    }
    var total = 0;
    for (final path in [...paths, ...sources]) {
      final size = await File(path).length();
      if (size == 0 || size > AiNotesConfig.maxImageBytes) {
        throw const AiNotesException('Choose images smaller than 25 MB');
      }
      total += size;
    }
    if (total > AiNotesConfig.maxBatchBytes) {
      throw const AiNotesException(
        'These images are too large for one batch\nChoose fewer images',
      );
    }
    _directory ??= await _createWorkspace();
    final added = <String>[];
    try {
      for (final path in sources) {
        final destination = p.join(
          _directory!.path,
          '${const Uuid().v4()}${p.extension(path)}',
        );
        await File(path).copy(destination);
        added.add(destination);
      }
      paths.addAll(added);
      for (final path in added) {
        _origins[path] = (kind: source, at: DateTime.now().toUtc());
      }
    } catch (_) {
      for (final path in added) {
        try {
          await File(path).delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<void> remove(int index) async {
    final path = paths.removeAt(index);
    _origins.remove(path);
    try {
      await File(path).delete();
    } on FileSystemException {
      /* Already removed */
    }
  }

  Future<List<String>> recognize({
    required bool Function() cancelled,
    List<String>? imagePaths,
  }) async {
    final recognizer = TextRecognizer(script: appOcrScript);
    final sources = <String>[];
    var totalLength = 0;
    try {
      for (final path in imagePaths ?? paths) {
        final number = paths.indexOf(path) + 1;
        if (cancelled()) throw const AiNotesCancelled();
        String text;
        try {
          text = await recognizeMlKitText(
            recognizer,
            path,
            usePageLayout: true,
          );
        } catch (_) {
          if (cancelled()) throw const AiNotesCancelled();
          throw AiNotesException(
            'Could not read image $number\nRetake it or choose a clearer image',
          );
        }
        if (cancelled()) throw const AiNotesCancelled();
        if (text.trim().isEmpty) {
          throw AiNotesException(
            'No readable text found in image $number\nRetake it or remove it',
          );
        }
        if (text.length > 40000) {
          throw AiNotesException(
            'Image $number contains too much text\nUse a smaller section',
          );
        }
        totalLength += text.length;
        if (totalLength > 180000) {
          throw const AiNotesException(
            'There is too much text in this batch\nChoose fewer images',
          );
        }
        sources.add(text);
      }
      return sources;
    } finally {
      await recognizer.close();
    }
  }

  Future<void> dispose() async {
    final directory = _directory;
    _directory = null;
    paths.clear();
    _origins.clear();
    if (directory != null) {
      try {
        await directory.delete(recursive: true);
      } on FileSystemException {
        /* Cache already gone */
      }
    }
  }
}
