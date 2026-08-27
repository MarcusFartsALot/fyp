import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/textdoc_attachment_embed.dart';
import 'textdoc_attachment_storage.dart';

typedef QuickNoteDirectoryProvider = Future<Directory> Function();
typedef QuickNoteAttachmentIdGenerator = String Function();

/// Device-local attachment storage for Quick Notes.
///
/// Quick Notes deliberately keep their existing plain `content_text` backend
/// contract. A small manifest next to the copied files makes attachments
/// durable on this device without adding hidden metadata to the note text.
class QuickNoteAttachmentStorage {
  QuickNoteAttachmentStorage({
    QuickNoteDirectoryProvider? documentsDirectory,
    QuickNoteAttachmentIdGenerator? idGenerator,
  }) : _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory,
       _idGenerator = idGenerator ?? const Uuid().v4;

  static const _manifestName = 'attachments.json';

  final QuickNoteDirectoryProvider _documentsDirectory;
  final QuickNoteAttachmentIdGenerator _idGenerator;

  Future<Directory> _pageDirectory(String pageId) async {
    final documents = await _documentsDirectory();
    final safePageId = pageId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final directory = Directory(
      p.join(documents.path, 'jm_notes', 'quicknote_attachments', safePageId),
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Future<List<JMTextDocAttachmentData>> load(String pageId) async {
    final directory = await _pageDirectory(pageId);
    final manifest = File(p.join(directory.path, _manifestName));
    if (!await manifest.exists()) return const [];
    try {
      final decoded = jsonDecode(await manifest.readAsString());
      if (decoded is! List) return const [];
      return decoded
          .map(JMTextDocAttachmentData.tryFromData)
          .whereType<JMTextDocAttachmentData>()
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<JMTextDocAttachmentData> persistPickedFile({
    required String pageId,
    required String sourcePath,
    required String displayName,
    required JMTextDocAttachmentKind kind,
  }) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw FileSystemException(
        'The selected file is unavailable.',
        sourcePath,
      );
    }
    final directory = await _pageDirectory(pageId);
    final extension = p.extension(sourcePath).toLowerCase();
    final copied = await source.copy(
      p.join(directory.path, '${_idGenerator()}$extension'),
    );
    final stat = await copied.stat();
    final normalizedDisplayName = displayName.trim();
    final attachment = JMTextDocAttachmentData(
      id: _idGenerator(),
      kind: kind,
      path: copied.path,
      fileName: normalizedDisplayName.isEmpty
          ? p.basename(sourcePath)
          : normalizedDisplayName,
      sizeBytes: stat.size,
      mimeType: mimeTypeForPath(copied.path),
    );
    try {
      await _append(pageId, attachment);
    } catch (_) {
      try {
        if (await copied.exists()) await copied.delete();
      } catch (_) {
        // Preserve the manifest error that made the attachment unavailable.
      }
      rethrow;
    }
    return attachment;
  }

  Future<String> createRecordingPath(String pageId) async {
    final directory = await _pageDirectory(pageId);
    return p.join(directory.path, '${_idGenerator()}.m4a');
  }

  Future<JMTextDocAttachmentData> registerRecording({
    required String pageId,
    required String path,
  }) async {
    final file = File(path);
    if (!await file.exists()) {
      throw FileSystemException('The audio recording is unavailable.', path);
    }
    final stat = await file.stat();
    final attachment = JMTextDocAttachmentData(
      id: _idGenerator(),
      kind: JMTextDocAttachmentKind.audio,
      path: path,
      fileName: 'Audio recording${p.extension(path)}',
      sizeBytes: stat.size,
      mimeType: mimeTypeForPath(path),
    );
    await _append(pageId, attachment);
    return attachment;
  }

  Future<void> remove({
    required String pageId,
    required String attachmentId,
  }) async {
    final attachments = await load(pageId);
    final removed = attachments
        .where((attachment) => attachment.id == attachmentId)
        .toList(growable: false);
    final remaining = attachments
        .where((attachment) => attachment.id != attachmentId)
        .toList(growable: false);
    await _write(pageId, remaining);
    if (removed.isEmpty) return;

    // Treat manifest paths as untrusted input. A damaged or manually edited
    // manifest must never make removal delete a file outside this page's
    // app-owned attachment directory.
    final directory = await _pageDirectory(pageId);
    final directoryPath = p.normalize(p.absolute(directory.path));
    for (final attachment in removed) {
      final attachmentPath = p.normalize(p.absolute(attachment.path));
      if (!p.isWithin(directoryPath, attachmentPath)) continue;
      final file = File(attachmentPath);
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _append(
    String pageId,
    JMTextDocAttachmentData attachment,
  ) async {
    final attachments = await load(pageId);
    await _write(pageId, [...attachments, attachment]);
  }

  Future<void> _write(
    String pageId,
    List<JMTextDocAttachmentData> attachments,
  ) async {
    final directory = await _pageDirectory(pageId);
    final manifest = File(p.join(directory.path, _manifestName));
    await manifest.writeAsString(
      jsonEncode(
        attachments.map((attachment) => attachment.toJson()).toList(),
      ),
      flush: true,
    );
  }
}
