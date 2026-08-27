import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/textdoc_attachment_embed.dart';

typedef JMDirectoryProvider = Future<Directory> Function();
typedef JMIdGenerator = String Function();

class TextDocAttachmentStorage {
  TextDocAttachmentStorage({
    JMDirectoryProvider? documentsDirectory,
    JMIdGenerator? idGenerator,
  })  : _documentsDirectory =
            documentsDirectory ?? getApplicationDocumentsDirectory,
        _idGenerator = idGenerator ?? const Uuid().v4;

  final JMDirectoryProvider _documentsDirectory;
  final JMIdGenerator _idGenerator;

  Future<Directory> _pageDirectory(String pageId) async {
    final root = await _documentsDirectory();
    final safePageId = pageId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final directory = Directory(
      p.join(root.path, 'jm_notes', 'textdoc_attachments', safePageId),
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Future<File> persistPickedFile({
    required String pageId,
    required String sourcePath,
  }) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw FileSystemException(
          'The selected file is unavailable.', sourcePath);
    }
    final directory = await _pageDirectory(pageId);
    final extension = p.extension(sourcePath).toLowerCase();
    final target = File(p.join(directory.path, '${_idGenerator()}$extension'));
    return source.copy(target.path);
  }

  Future<String> createRecordingPath(String pageId) async {
    final directory = await _pageDirectory(pageId);
    return p.join(directory.path, '${_idGenerator()}.m4a');
  }

  Future<JMTextDocAttachmentData> describe({
    required File file,
    required String displayName,
    required JMTextDocAttachmentKind kind,
  }) async {
    final stat = await file.stat();
    return JMTextDocAttachmentData(
      id: _idGenerator(),
      kind: kind,
      path: file.path,
      fileName:
          displayName.trim().isEmpty ? p.basename(file.path) : displayName,
      sizeBytes: stat.size,
      mimeType: mimeTypeForPath(file.path),
    );
  }
}

bool isVideoPath(String path) {
  const extensions = <String>{
    '.3gp',
    '.avi',
    '.m4v',
    '.mkv',
    '.mov',
    '.mp4',
    '.webm',
  };
  return extensions.contains(p.extension(path).toLowerCase());
}

String? mimeTypeForPath(String path) {
  return switch (p.extension(path).toLowerCase()) {
    '.aac' => 'audio/aac',
    '.doc' => 'application/msword',
    '.docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    '.gif' => 'image/gif',
    '.heic' => 'image/heic',
    '.jpeg' || '.jpg' => 'image/jpeg',
    '.m4a' => 'audio/mp4',
    '.mov' => 'video/quicktime',
    '.mp3' => 'audio/mpeg',
    '.mp4' || '.m4v' => 'video/mp4',
    '.ogg' => 'audio/ogg',
    '.pdf' => 'application/pdf',
    '.png' => 'image/png',
    '.ppt' => 'application/vnd.ms-powerpoint',
    '.pptx' =>
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    '.txt' => 'text/plain',
    '.wav' => 'audio/wav',
    '.webm' => 'video/webm',
    '.webp' => 'image/webp',
    '.xls' => 'application/vnd.ms-excel',
    '.xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    _ => null,
  };
}
