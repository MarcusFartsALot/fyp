import 'dart:convert';

enum BackupFormat { archive, pdf, both }

/// Folder selections include current and future documents in that folder.
class BackupSelection {
  const BackupSelection({
    this.all = true,
    this.folderIds = const {},
    this.pageIds = const {},
  });
  final bool all;
  final Set<String> folderIds;
  final Set<String> pageIds;
  bool get isEmpty => !all && folderIds.isEmpty && pageIds.isEmpty;
  String get label =>
      all
          ? 'All folders and documents'
          : [
            if (folderIds.isNotEmpty)
              '${folderIds.length} folder${folderIds.length == 1 ? '' : 's'} (all contents)',
            if (pageIds.isNotEmpty || folderIds.isEmpty)
              '${pageIds.length} document${pageIds.length == 1 ? '' : 's'}',
          ].join(', ');
  String encode() => jsonEncode({
    'all': all,
    'folders': folderIds.toList()..sort(),
    'pages': pageIds.toList()..sort(),
  });
  factory BackupSelection.decode(String source) {
    final value = jsonDecode(source) as Map<String, dynamic>;
    return BackupSelection(
      all: value['all'] == true,
      folderIds: (value['folders'] as List).cast<String>().toSet(),
      pageIds: (value['pages'] as List).cast<String>().toSet(),
    );
  }

  Map<String, List<Map<String, Object?>>> filter(
    Map<String, List<Map<String, Object?>>> source,
    String userId,
  ) {
    final folders =
        (source['folders'] ?? [])
            .where((r) => r['user_id'] == userId && r['deleted_at'] == null)
            .toList();
    final activeFolders = folders.map((r) => r['id']).toSet();
    final pages =
        (source['pages'] ?? [])
            .where(
              (r) =>
                  r['user_id'] == userId &&
                  r['deleted_at'] == null &&
                  (r['folder_id'] == null ||
                      activeFolders.contains(r['folder_id'])) &&
                  (all ||
                      pageIds.contains(r['id']) ||
                      folderIds.contains(r['folder_id'])),
            )
            .toList();
    final ids = pages.map((r) => r['id']).toSet();
    final parents = pages.map((r) => r['folder_id']).toSet();
    return {
      'folders':
          folders
              .where(
                (r) =>
                    all ||
                    folderIds.contains(r['id']) ||
                    parents.contains(r['id']),
              )
              .toList(),
      'pages': pages,
      for (final table in [
        'text_documents',
        'quicknotes',
        'notebooks',
        'annotations',
        'notebook_pages',
      ])
        table:
            (source[table] ?? [])
                .where(
                  (r) =>
                      ids.contains(
                        r[table == 'notebook_pages'
                            ? 'notebook_id'
                            : 'page_id'],
                      ) &&
                      r['deleted_at'] == null &&
                      (r['user_id'] == null || r['user_id'] == userId),
                )
                .toList(),
    };
  }
}
