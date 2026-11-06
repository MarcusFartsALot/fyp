import 'dart:io';
import 'dart:ui' as ui;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../data/ai_notes.dart';
import '../data/capture_history.dart';

/// Durable, app-private upload staging. It never deletes gallery/recording files.
class CaptureArchiveStore {
  CaptureArchiveStore({Future<Directory> Function()? root})
    : _root = root ?? getApplicationDocumentsDirectory;
  final Future<Directory> Function() _root;

  Future<Directory> _directory(String userId, String sessionId) async {
    final uuid = RegExp(r'^[a-fA-F0-9-]{36}$');
    if (!uuid.hasMatch(userId) || !uuid.hasMatch(sessionId)) {
      throw StateError('Invalid capture owner');
    }
    return Directory(
      p.join((await _root()).path, 'ai_capture_uploads', userId, sessionId),
    );
  }

  Future<CaptureHistory> stage(String userId, AiNotesResult result) async {
    final id = CaptureHistory.sessionId(
      userId,
      result.documentId,
      result.jobId,
    );
    final directory = await _directory(userId, id);
    await directory.create(recursive: true);
    final sources = <Map<String, dynamic>>[];
    try {
      for (var i = 0; i < result.sources.length; i++) {
        final source = result.sources[i];
        if (!{'camera', 'gallery', 'glasses', 'audio'}.contains(source.kind)) {
          throw StateError('Invalid capture source');
        }
        final captureId = const Uuid().v5(Namespace.url.value, '$id:$i');
        final ext = p.extension(source.path).toLowerCase();
        final mime = switch (ext) {
          '.png' => 'image/png',
          '.webp' => 'image/webp',
          '.heic' => 'image/heic',
          '.heif' => 'image/heif',
          '.wav' => 'audio/wav',
          '.mp3' => 'audio/mpeg',
          '.aac' => 'audio/aac',
          '.ogg' => 'audio/ogg',
          _ => source.isAudio ? 'audio/mp4' : 'image/jpeg',
        };
        final safeExtension =
            RegExp(r'^\.[a-z0-9]{1,6}$').hasMatch(ext)
                ? ext
                : source.isAudio
                ? '.m4a'
                : '.jpg';
        final file = await File(
          source.path,
        ).copy(p.join(directory.path, '$captureId$safeExtension'));
        final size = await file.length();
        if (size <= 0) throw StateError('The source file is empty');
        int? width, height;
        if (!source.isAudio) {
          try {
            final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
            try {
              final descriptor = await ui.ImageDescriptor.encoded(buffer);
              width = descriptor.width;
              height = descriptor.height;
              descriptor.dispose();
            } finally {
              buffer.dispose();
            }
          } catch (_) {
            // Dimensions are optional. A native OCR-supported format may not
            // have a Flutter codec, but its original can still be archived.
          }
        }
        sources.add({
          'id': captureId,
          'kind': source.kind,
          'local_path': file.path,
          'storage_path':
              '$userId/${result.documentId}/$id/$captureId$safeExtension',
          'file_size_bytes': size,
          'mime_type': mime,
          if (width != null) 'width_px': width,
          if (height != null) 'height_px': height,
          if (source.durationSeconds != null)
            'duration_seconds': source.durationSeconds,
          'text': source.text,
          'sequence_order': i + 1,
          'captured_at': source.capturedAt.toUtc().toIso8601String(),
        });
      }
      return CaptureHistory(
        id: id,
        userId: userId,
        pageId: result.documentId,
        payload: {
          'started_at':
              (result.sources.map((s) => s.capturedAt).toList()..sort()).first
                  .toUtc()
                  .toIso8601String(),
          'ended_at': DateTime.now().toUtc().toIso8601String(),
          'device_type':
              result.sources.every((s) => s.kind == 'glasses')
                  ? 'rayban_meta'
                  : 'phone',
          'sources': sources,
          'raw_ai_output': result.markdown,
          'rich_text_content': result.delta,
          'model_used': result.modelUsed,
          'prompt_version': result.promptVersion,
        },
      );
    } catch (_) {
      await remove(userId, id);
      rethrow;
    }
  }

  Future<void> remove(String userId, String sessionId) async {
    final directory = await _directory(userId, sessionId);
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}
