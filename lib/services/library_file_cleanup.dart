import 'package:supabase_flutter/supabase_flutter.dart';
import 'capture_sync_lock.dart';

Future<void> deleteDocumentUploads(
  SupabaseClient client,
  String userId,
  String pageId,
) => CaptureSyncLock.run(
  pageId,
  () => _deleteDocumentUploads(client, userId, pageId),
);

Future<void> _deleteDocumentUploads(
  SupabaseClient client,
  String userId,
  String pageId,
) async {
  if (client.auth.currentUser?.id != userId) {
    throw StateError('Sign in to the document owner account');
  }
  for (final bucketId in [
    'notebook-files',
    'image-captures',
    'audio-captures',
  ]) {
    final bucket = client.storage.from(bucketId);
    final prefix = '$userId/$pageId';
    final paths = <String>[];
    Future<void> collect(String directory) async {
      var offset = 0;
      while (true) {
        final entries = await bucket.list(
          path: directory,
          searchOptions: SearchOptions(limit: 100, offset: offset),
        );
        for (final entry in entries) {
          if (entry.name == '.' ||
              entry.name == '..' ||
              entry.name.contains('/')) {
            continue;
          }
          final path = '$directory/${entry.name}';
          if (entry.id == null) {
            await collect(path);
          } else {
            paths.add(path);
          }
        }
        if (entries.length < 100) break;
        offset += entries.length;
      }
    }

    try {
      await collect(prefix);
    } on StorageException catch (error) {
      if (error.message.toLowerCase().contains('bucket not found')) continue;
      rethrow;
    }
    for (var start = 0; start < paths.length; start += 100) {
      if (client.auth.currentUser?.id != userId) {
        throw StateError('Sign in to the document owner account');
      }
      await bucket.remove(
        paths.sublist(start, (start + 100).clamp(0, paths.length)),
      );
    }
  }
}
