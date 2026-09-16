import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../local/local_database.dart';
import 'google_drive_backup.dart';
import 'backup_selection.dart';

typedef BackupTables = Map<String, List<Map<String, Object?>>>;

class LibraryBackupArchive {
  LibraryBackupArchive(
    this.directory,
    this.file,
    this.fingerprint,
    this.documentCount, {
    this.tables = const {},
    this.assetFiles = const {},
  });
  final Directory directory;
  final File file;
  final String fingerprint;
  final int documentCount;
  final BackupTables tables;
  final Map<String, String> assetFiles;
  Future<void> dispose() => directory.delete(recursive: true);
}

class LibraryBackupBuilder {
  LibraryBackupBuilder({
    Future<BackupTables> Function(String)? snapshot,
    Future<Directory> Function()? documents,
    Future<Directory> Function()? temporary,
    required this.download,
  }) : snapshot = snapshot ?? LocalDatabase.instance.backupSnapshot,
       documents = documents ?? getApplicationDocumentsDirectory,
       temporary = temporary ?? getTemporaryDirectory;
  final Future<BackupTables> Function(String) snapshot;
  final Future<Directory> Function() documents;
  final Future<Directory> Function() temporary;
  final Future<List<int>> Function(String storagePath) download;

  Future<LibraryBackupArchive> build(
    String userId, {
    String? unchangedFingerprint,
    BackupSelection selection = const BackupSelection(),
    void Function(String stage)? onStage,
  }) async {
    if (selection.isEmpty) {
      throw const BackupException('Choose at least one folder or document.');
    }
    onStage?.call('Reading selected documents');
    final tables = selection.filter(await snapshot(userId), userId);
    if (!selection.all &&
        tables['pages']!.isEmpty &&
        tables['folders']!.isEmpty) {
      throw const BackupException(
        'The selected items are no longer in your library. Choose items again.',
      );
    }
    final root = await documents();
    final work = await (await temporary()).createTemp('jm-backup-');
    try {
      final assets = <String, String>{};
      String localKey(String path) => p.normalize(
        path.startsWith('file:') ? Uri.parse(path).toFilePath() : path,
      );
      final sources = <String, String>{};
      final hashes = <String, String>{};
      final ids =
          (tables['pages'] ?? []).map((row) => row['id'] as String).toSet();
      for (final id in ids) {
        if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
          throw const BackupException('A document identifier is invalid.');
        }
        for (final category in [
          'notebooks',
          'notebook_audio',
          'textdoc_attachments',
          'quicknote_attachments',
        ]) {
          final directory = Directory(
            p.join(root.path, 'jm_notes', category, id),
          );
          if (!await directory.exists()) continue;
          await for (final entry in directory.list(
            recursive: true,
            followLinks: false,
          )) {
            if (entry is! File) continue;
            final relative = p
                .relative(entry.path, from: root.path)
                .replaceAll('\\', '/');
            final name = 'assets/$relative';
            assets[localKey(entry.path)] = name;
            sources[name] = entry.path;
          }
        }
      }
      // Download referenced cloud assets absent on this device; an incomplete
      // archive is a failure, never a successful backup with missing pictures.
      Future<void> visit(dynamic value) async {
        if (value is String &&
            (value.startsWith('{') || value.startsWith('['))) {
          dynamic decoded;
          try {
            decoded = jsonDecode(value);
          } on FormatException {
            return;
          }
          await visit(decoded);
        } else if (value is List) {
          for (final child in value) {
            await visit(child);
          }
        } else if (value is Map) {
          final remote =
              value['storagePath'] ??
              value['storage_path'] ??
              value['imported_pdf_path'];
          final local =
              value['localPath'] ??
              value['local_path'] ??
              value['local_pdf_path'] ??
              (value.containsKey('fileName') ? value['path'] : null) ??
              value['image'] ??
              value['video'];
          if (remote is String && remote.isNotEmpty) {
            if (!remote.startsWith('$userId/') ||
                remote.split('/').contains('..')) {
              throw const BackupException(
                'An attachment does not belong to this account.',
              );
            }
            if (local is String && assets.containsKey(localKey(local))) {
              assets[local] = assets[localKey(local)]!;
              assets[remote] = assets[local]!;
            } else if (!assets.containsKey(remote)) {
              final name =
                  'assets/cloud/${sha256.convert(utf8.encode(remote))}${p.extension(remote)}';
              final downloaded = File(
                p.join(work.path, 'cloud', p.basename(name)),
              );
              await downloaded.parent.create(recursive: true);
              await downloaded.writeAsBytes(
                await download(remote),
                flush: true,
              );
              sources[name] = downloaded.path;
              assets[remote] = name;
              if (local is String) assets[local] = name;
            }
          } else if (local is String &&
              local.isNotEmpty &&
              !local.startsWith('https://') &&
              !local.startsWith('http://') &&
              !assets.containsKey(localKey(local))) {
            throw const BackupException(
              'An attachment is missing from this device. Open the document and retry.',
            );
          }
          if (local is String && assets.containsKey(localKey(local))) {
            assets[local] = assets[localKey(local)]!;
          }
          for (final child in value.values) {
            await visit(child);
          }
        }
      }

      onStage?.call('Preparing attachments');
      await visit(tables);
      final names = sources.keys.toList()..sort();
      onStage?.call('Copying backup files');
      for (final name in names) {
        final staged = File(p.join(work.path, 'snapshot', name));
        await staged.parent.create(recursive: true);
        await File(sources[name]!).copy(staged.path);
        sources[name] = staged.path;
        hashes[name] =
            (await sha256.bind(File(sources[name]!).openRead()).first)
                .toString();
      }
      final cleanTables = {
        for (final entry in tables.entries)
          entry.key: [
            for (final row in entry.value)
              {
                for (final field in row.entries)
                  if (field.key != 'sync_status' &&
                      field.key != 'order_sync_pending')
                    field.key: field.value,
              },
          ],
      };
      final fingerprint =
          sha256
              .convert(
                utf8.encode(
                  jsonEncode({'tables': cleanTables, 'hashes': hashes}),
                ),
              )
              .toString();
      final file = File(p.join(work.path, 'library.zip'));
      if (fingerprint == unchangedFingerprint) {
        return LibraryBackupArchive(work, file, fingerprint, ids.length);
      }
      final manifest = {
        'format': 'jm-notes-backup',
        'version': 1,
        'userId': userId,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'tables': cleanTables,
        'assetPaths': assets,
        'sha256': hashes,
      };
      // Compression must not block drawing/typing on the Flutter UI isolate.
      onStage?.call('Creating ZIP archive');
      await _compressBackup((
        path: file.path,
        manifest: jsonEncode(manifest),
        files: [for (final name in names) (name: name, path: sources[name]!)],
      ));
      return LibraryBackupArchive(
        work,
        file,
        fingerprint,
        ids.length,
        tables: cleanTables,
        assetFiles: {
          for (final entry in assets.entries) entry.key: sources[entry.value]!,
        },
      );
    } catch (_) {
      await work.delete(recursive: true);
      rethrow;
    }
  }
}

// Keep the worker closure outside LibraryBackupBuilder.build. A closure made
// inside build can retain its entire context, including Supabase's native
// network objects, which cannot be sent to another isolate.
typedef _BackupZipJob =
    ({String path, String manifest, List<({String name, String path})> files});

Future<void> _compressBackup(_BackupZipJob job) =>
    Isolate.run(() => _writeBackupZip(job));

Future<void> _writeBackupZip(_BackupZipJob job) async {
  final encoder = ZipFileEncoder()..create(job.path);
  try {
    final bytes = utf8.encode(job.manifest);
    encoder.addArchiveFile(ArchiveFile('manifest.json', bytes.length, bytes));
    for (final asset in job.files) {
      await encoder.addFile(File(asset.path), asset.name);
    }
  } finally {
    await encoder.close();
  }
}
