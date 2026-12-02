import '../../widgets/notebook/notebook_tool_sheets.dart';
import '../../theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../../services/backup_controller.dart';
import '../../services/backup_selection.dart';
import '../../services/library_backup_archive.dart';

Future<void> showBackupSelection(
  BuildContext context,
  BackupController controller,
) async {
  final selection = await showNotebookSheet<BackupSelection>(
    context,
    BackupSelectionSheet(controller: controller),
    useRootNavigator: true,
  );
  if (selection != null) await controller.configure(items: selection);
}

class BackupSelectionSheet extends StatefulWidget {
  const BackupSelectionSheet({super.key, required this.controller});
  final BackupController controller;
  @override
  State<BackupSelectionSheet> createState() => _BackupSelectionSheetState();
}

class _BackupSelectionSheetState extends State<BackupSelectionSheet> {
  late BackupSelection selection = widget.controller.selection;
  late Future<BackupTables> loading = _load();
  String query = '';
  Future<BackupTables> _load() async => const BackupSelection().filter(
    await widget.controller.builder.snapshot(widget.controller.userId),
    widget.controller.userId,
  );

  void _toggle(
    BackupTables tables, {
    String? folder,
    String? page,
    required bool value,
  }) {
    final folders =
        selection.all
            ? tables['folders']!.map((r) => r['id'] as String).toSet()
            : {...selection.folderIds};
    final pages =
        selection.all
            ? tables['pages']!
                .where((r) => r['folder_id'] == null)
                .map((r) => r['id'] as String)
                .toSet()
            : {...selection.pageIds};
    if (folder != null) {
      value ? folders.add(folder) : folders.remove(folder);
      pages.removeAll(
        tables['pages']!
            .where((r) => r['folder_id'] == folder)
            .map((r) => r['id'] as String),
      );
    }
    if (page != null) {
      final parent =
          tables['pages']!.firstWhere((r) => r['id'] == page)['folder_id'];
      if (!value && folders.remove(parent)) {
        pages.addAll(
          tables['pages']!
              .where((r) => r['folder_id'] == parent)
              .map((r) => r['id'] as String),
        );
      }
      value ? pages.add(page) : pages.remove(page);
    }
    setState(
      () =>
          selection = BackupSelection(
            all: false,
            folderIds: folders,
            pageIds: pages,
          ),
    );
  }

  @override
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: 'Choose folders & documents',
    scrollBody: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search your library',
            ),
            onChanged:
                (value) => setState(() => query = value.trim().toLowerCase()),
          ),
        ),
        Flexible(
          child: FutureBuilder<BackupTables>(
            future: loading,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(() => loading = _load()),
                    child: const Text('Could not load library; Retry'),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final tables = snapshot.data!;
              final folders = tables['folders']!, pages = tables['pages']!;
              bool matches(Map<String, Object?> row, String key) =>
                  (row[key] as String? ?? 'Untitled').toLowerCase().contains(
                    query,
                  );
              Widget document(Map<String, Object?> row) {
                final id = row['id'] as String;
                return CheckboxListTile(
                  title: Text(row['page_title'] as String? ?? 'Untitled'),
                  subtitle: Text(switch (row['page_type']) {
                    'notebook' => 'Notebook',
                    'quicknote' => 'QuickNote',
                    _ => 'Text document',
                  }),
                  secondary: const Icon(Icons.description_outlined),
                  value:
                      selection.all ||
                      selection.pageIds.contains(id) ||
                      selection.folderIds.contains(row['folder_id']),
                  onChanged:
                      (value) =>
                          _toggle(tables, page: id, value: value ?? false),
                );
              }

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Material(
                  color: AppColors.sheetGroupOf(context),
                  borderRadius: BorderRadius.circular(22),
                  clipBehavior: Clip.antiAlias,
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [
                      CheckboxListTile(
                        title: const Text('All folders and documents'),
                        subtitle: const Text('Includes new items added later'),
                        value: selection.all,
                        onChanged:
                            (value) => setState(
                              () =>
                                  selection = BackupSelection(
                                    all: value ?? false,
                                  ),
                            ),
                      ),
                      if (folders.isEmpty && pages.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Your library is empty'),
                        ),
                      for (final folder in folders)
                        if (matches(folder, 'folder_name') ||
                            pages.any(
                              (r) =>
                                  r['folder_id'] == folder['id'] &&
                                  matches(r, 'page_title'),
                            ))
                          ExpansionTile(
                            key: ValueKey(folder['id']),
                            title: Text(
                              folder['folder_name'] as String? ?? 'Untitled',
                            ),
                            subtitle: Text(
                              '${pages.where((r) => r['folder_id'] == folder['id']).length} documents',
                            ),
                            leading: Checkbox(
                              tristate: true,
                              value:
                                  selection.all ||
                                          selection.folderIds.contains(
                                            folder['id'],
                                          )
                                      ? true
                                      : pages.any(
                                        (r) =>
                                            r['folder_id'] == folder['id'] &&
                                            selection.pageIds.contains(r['id']),
                                      )
                                      ? null
                                      : false,
                              onChanged:
                                  (value) => _toggle(
                                    tables,
                                    folder: folder['id'] as String,
                                    value:
                                        !(selection.all ||
                                            selection.folderIds.contains(
                                              folder['id'],
                                            )),
                                  ),
                            ),
                            children: [
                              for (final page in pages.where(
                                (r) => r['folder_id'] == folder['id'],
                              ))
                                document(page),
                            ],
                          ),
                      for (final page in pages.where(
                        (r) =>
                            r['folder_id'] == null && matches(r, 'page_title'),
                      ))
                        document(page),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
    footer: FilledButton(
      onPressed:
          selection.isEmpty ? null : () => Navigator.pop(context, selection),
      child: const Text('Use selection'),
    ),
  );
}
