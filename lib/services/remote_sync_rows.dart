import 'package:supabase_flutter/supabase_flutter.dart';

/// Read every row using a unique, immutable key. A short response can be a
/// server-side row cap, so only an empty response ends the traversal.
Future<List<Map<String, dynamic>>> readAllSyncRows(
  PostgrestFilterBuilder<List<Map<String, dynamic>>> Function() query, {
  String key = 'id',
  required void Function() checkAccess,
}) async {
  final rows = <Map<String, dynamic>>[];
  final seen = <String>{};
  String? cursor;
  while (true) {
    checkAccess();
    final filter = query();
    final batch = await (cursor == null ? filter : filter.gt(key, cursor))
        .order(key, ascending: true)
        .limit(200);
    checkAccess();
    if (batch.isEmpty) return rows;
    for (final row in batch) {
      final id = row[key];
      if (id is! String || id.isEmpty || !seen.add(id)) {
        throw StateError('Incomplete sync response: invalid or repeated $key');
      }
    }
    rows.addAll(batch);
    cursor = batch.last[key] as String;
  }
}
