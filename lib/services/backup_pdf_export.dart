import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../data/notebook_model.dart';
import '../data/notebook_page_model.dart';
import 'google_drive_backup.dart';
import 'library_backup_archive.dart';
import 'notebook_export_service.dart';
import 'textdoc_export_service.dart';

class BackupPdf {
  const BackupPdf(
    this.documentId,
    this.name,
    this.file, {
    this.folderId,
    this.folderName,
  });
  final String documentId, name;
  final File file;
  final String? folderId, folderName;
}

/// Use the same staged snapshot as the ZIP, including downloaded images.
class BackupPdfExporter {
  Future<List<BackupPdf>> build(LibraryBackupArchive archive) async {
    final assets = archive.assetFiles;
    dynamic hydrate(dynamic value) {
      if (value is String) {
        if (assets.containsKey(value)) return assets[value];
        if (value.startsWith('{') || value.startsWith('[')) {
          try {
            return jsonEncode(hydrate(jsonDecode(value)));
          } on FormatException {
            /* Plain text. */
          }
        }
      }
      if (value is List) return value.map(hydrate).toList();
      if (value is Map) {
        final result = <String, dynamic>{
          for (final entry in value.entries)
            entry.key as String: hydrate(entry.value),
        };
        final remote = value['storagePath'] ?? value['storage_path'];
        if (remote is String && assets.containsKey(remote)) {
          result['localPath'] = assets[remote];
          result['local_path'] = assets[remote];
        }
        final pdf = value['imported_pdf_path'];
        if (pdf is String && assets.containsKey(pdf)) {
          result['local_pdf_path'] = assets[pdf];
        }
        return result;
      }
      return value;
    }

    final tables = archive.tables;
    final output = <BackupPdf>[];
    for (final row in tables['pages'] ?? <Map<String, Object?>>[]) {
      final id = row['id'] as String;
      final title = (row['page_title'] as String?)?.trim();
      final name = title == null || title.isEmpty ? 'Untitled' : title;
      List<int> bytes;
      if (row['page_type'] == 'textdoc') {
        final text =
            (tables['text_documents'] ?? [])
                .where((r) => r['page_id'] == id)
                .firstOrNull;
        if (text == null) {
          throw BackupException(
            'Open “$name” to download its content, then retry.',
          );
        }
        final raw = hydrate(text['content_delta']);
        final delta = raw is String ? jsonDecode(raw) as List : raw as List;
        bytes = await TextDocExportService().buildPdf(
          title: name,
          delta: delta,
        );
      } else {
        final book =
            (tables['notebooks'] ?? [])
                .where((r) => r['page_id'] == id)
                .firstOrNull;
        final pages =
            (tables['notebook_pages'] ?? [])
                .where((r) => r['notebook_id'] == id)
                .toList()
              ..sort(
                (a, b) => (a['page_number'] as int).compareTo(
                  b['page_number'] as int,
                ),
              );
        if (book == null || pages.isEmpty) {
          final legacy =
              (tables['quicknotes'] ?? [])
                  .where((r) => r['page_id'] == id)
                  .firstOrNull;
          if (legacy == null) {
            throw BackupException(
              'Open “$name” to download its pages, then retry.',
            );
          }
          bytes = await TextDocExportService().buildPdf(
            title: name,
            delta: [
              {'insert': '${legacy['content_text'] ?? ''}\n'},
            ],
          );
        } else {
          bytes = await NotebookExportService().buildPdf(
            title: name,
            notebook: Notebook.fromLocalMap(
              hydrate(book) as Map<String, dynamic>,
            ),
            pages:
                pages
                    .map(
                      (r) => NotebookPage.fromLocalMap(
                        hydrate(r) as Map<String, dynamic>,
                      ),
                    )
                    .toList(),
          );
        }
      }
      final file = File(p.join(archive.directory.path, 'pdfs', '$id.pdf'));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      final safeName = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_');
      final folder =
          (tables['folders'] ?? [])
              .where((r) => r['id'] == row['folder_id'])
              .firstOrNull;
      output.add(
        BackupPdf(
          id,
          '$safeName.pdf',
          file,
          folderId: folder?['id'] as String?,
          folderName: folder?['folder_name'] as String?,
        ),
      );
    }
    if (output.isEmpty) {
      throw const BackupException(
        'Select at least one document to export as PDF.',
      );
    }
    return output;
  }
}
