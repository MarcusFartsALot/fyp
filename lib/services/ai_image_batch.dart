import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../config/ai_notes_config.dart';
import '../config/ocr_config.dart';
import '../data/ai_notes.dart';
import '../data/capture_history.dart';

/// Only copies owned by this batch are removed. Gallery originals are untouched.
class AiImageBatch {
  final List<String> paths = [];
  final Map<String, ({String kind, DateTime at})> _origins = {};

  List<CaptureSource> captureSources(List<String> text) {
    if (text.length != paths.length) {
      throw StateError('Capture source mismatch');
    }
    return [
      for (var i = 0; i < paths.length; i++)
        CaptureSource(
          path: paths[i],
          text: text[i],
          kind: _origins[paths[i]]?.kind ?? 'gallery',
          capturedAt: _origins[paths[i]]?.at ?? DateTime.now().toUtc(),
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
    if (paths.length + sources.length > AiNotesConfig.maxImages) {
      throw const AiNotesException('Choose up to 20 images in one batch');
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
    required void Function(int, int) onProgress,
  }) async {
    final recognizer = TextRecognizer(script: appOcrScript);
    final sources = <String>[];
    try {
      for (var i = 0; i < paths.length; i++) {
        if (cancelled()) throw const AiNotesCancelled();
        onProgress(i, paths.length);
        String text;
        try {
          final recognized = await recognizer.processImage(
            InputImage.fromFilePath(paths[i]),
          );
          text = recognized.blocks
              .map((block) => block.text.trim())
              .where((s) => s.isNotEmpty)
              .join('\n\n');
        } catch (_) {
          if (cancelled()) throw const AiNotesCancelled();
          throw AiNotesException(
            'Could not read image ${i + 1}\nRetake it or choose a clearer image',
          );
        }
        if (cancelled()) throw const AiNotesCancelled();
        if (text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length < 8) {
          throw AiNotesException(
            'Image ${i + 1} has too little readable text\nRetake it or remove it',
          );
        }
        if (text.length > 40000) {
          throw AiNotesException(
            'Image ${i + 1} contains too much text\nUse a smaller section',
          );
        }
        sources.add(text);
        if (sources.fold<int>(0, (n, s) => n + s.length) > 180000) {
          throw const AiNotesException(
            'There is too much text in this batch\nChoose fewer images',
          );
        }
        onProgress(i + 1, paths.length);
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
