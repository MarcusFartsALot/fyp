import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/library_item.dart';
import '../../providers/providers.dart';
import '../../services/manual_sync_selection.dart';
import '../../theme/app_theme.dart';
import '../../theme/document_type_presentation.dart';
import '../../widgets/notebook/notebook_tool_sheets.dart';

class ManualSyncSheet extends ConsumerWidget {
  const ManualSyncSheet({
    super.key,
    required this.userId,
    required this.initial,
  });

  final String userId;
  final ManualSyncSelection initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const title = 'Choose data to sync';
    if (ref.watch(currentUserProvider)?.id != userId) {
      return const NotebookSettingsSheet(
        title: title,
        children: [Text('Your account has changed.')],
      );
    }
    final folders = ref.watch(foldersProvider);
    final pages = ref.watch(libraryPagesProvider);
    if (folders.hasError || pages.hasError) {
      return NotebookSettingsSheet(
        title: title,
        children: [
          const Text('Could not load your library.'),
          TextButton(
            onPressed: () {
              if (folders.hasError) ref.invalidate(foldersProvider);
              if (pages.hasError) ref.invalidate(libraryPagesProvider);
            },
            child: const Text('Retry'),
          ),
        ],
      );
    }
    if (!folders.hasValue || !pages.hasValue) {
      return const NotebookSettingsSheet(
        title: title,
        children: [Center(child: CircularProgressIndicator())],
      );
    }
    final folderItems = [
      for (final folder in folders.requireValue)
        if (folder.userId == userId && folder.deletedAt == null)
          LibraryItem.folder(folder),
    ];
    final pageItems = [
      for (final page in pages.requireValue)
        if (page.userId == userId && page.deletedAt == null)
          LibraryItem.page(page),
    ];
    if (folderItems.isEmpty && pageItems.isEmpty) {
      return const NotebookSettingsSheet(
        title: title,
        children: [Center(child: Text('Nothing to sync'))],
      );
    }
    return _LibraryPicker(
      title: title,
      folders: folderItems,
      pages: pageItems,
      initial: initial,
    );
  }
}

class _LibraryPicker extends StatefulWidget {
  const _LibraryPicker({
    required this.title,
    required this.folders,
    required this.pages,
    required this.initial,
  });
  final String title;
  final List<LibraryItem> folders;
  final List<LibraryItem> pages;
  Iterable<LibraryItem> get items => folders.followedBy(pages);
  final ManualSyncSelection initial;

  @override
  State<_LibraryPicker> createState() => _LibraryPickerState();
}

class _LibraryPickerState extends State<_LibraryPicker> {
  // A folder key selects its contents, including pages added while this is open.
  late final Set<String> _picked;

  @override
  void initState() {
    super.initState();
    final scope = widget.initial;
    if (scope.itemKeys != null) {
      _picked = {...scope.itemKeys!};
      return;
    }
    // A partial legacy type filter must not become a whole-folder selection.
    final wholeFolders = scope.pageTypes.containsAll(
      ManualSyncSelection.allPageTypes,
    );
    _picked = {
      for (final item in widget.folders)
        if (wholeFolders && scope.includesFolderId(item.id)) item.key,
    };
    for (final item in widget.pages) {
      final page = item.page!;
      final folderId = page.folderId;
      if (scope.includesPage(page) &&
          (folderId == null || !_picked.contains('folder:$folderId'))) {
        _picked.add(item.key);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final byKey = {for (final item in widget.items) item.key: item};
    final contents = <String, List<LibraryItem>>{};
    for (final item in widget.pages) {
      final folderId = item.page!.folderId;
      if (folderId != null) (contents[folderId] ??= []).add(item);
    }
    final selected = _picked.where(byKey.containsKey).toSet();
    bool isChecked(LibraryItem item) =>
        selected.contains(item.key) ||
        (item.page?.folderId != null &&
            selected.contains('folder:${item.page!.folderId}'));

    void toggle(LibraryItem item) {
      setState(() {
        if (item.folder != null) {
          final wasSelected = _picked.remove(item.key);
          for (final page in contents[item.id] ?? const <LibraryItem>[]) {
            _picked.remove(page.key);
          }
          if (!wasSelected) _picked.add(item.key);
          return;
        }
        final folderId = item.page!.folderId;
        if (folderId != null && _picked.remove('folder:$folderId')) {
          _picked.addAll(contents[folderId]!.map((page) => page.key));
          _picked.remove(item.key);
          return;
        }
        if (!_picked.remove(item.key)) _picked.add(item.key);
      });
    }

    final allSelected = widget.items.every(isChecked);
    void toggleAll() {
      setState(() {
        _picked.clear();
        if (allSelected) return;
        _picked.addAll(widget.folders.map((folder) => folder.key));
        for (final item in widget.pages) {
          final folderId = item.page!.folderId;
          if (folderId == null || !_picked.contains('folder:$folderId')) {
            _picked.add(item.key);
          }
        }
      });
    }

    Widget itemRow(LibraryItem item) {
      final folderName = byKey['folder:${item.page?.folderId}']?.name;
      final count = contents[item.id]?.length ?? 0;
      final subtitle =
          item.folder != null
              ? '$count ${count == 1 ? 'document' : 'documents'}'
              : [
                labelForPageType(item.type),
                if (folderName != null) folderName,
              ].join(' · ');
      return CheckboxListTile(
        key: ValueKey(item.key),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        checkboxShape: const CircleBorder(),
        checkboxScaleFactor: 1.25,
        activeColor: AppColors.primarySoftOf(context),
        checkColor: Theme.of(context).colorScheme.onSurface,
        side: BorderSide(color: AppColors.strongBorderOf(context), width: 2),
        value: isChecked(item),
        onChanged: (_) => toggle(item),
        title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      );
    }

    return NotebookSettingsSheet(
      title: widget.title,
      scrollBody: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        child: CustomScrollView(
          shrinkWrap: true,
          slivers: [
            SliverToBoxAdapter(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: toggleAll,
                  child: Text(allSelected ? 'Deselect all' : 'Select all'),
                ),
              ),
            ),
            for (final (label, items) in [
              ('Folders', widget.folders),
              ('Page types', widget.pages),
            ]) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 4),
                  child: Semantics(
                    header: true,
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ),
              ),
              if (items.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Nothing to sync'),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: items.length,
                  itemBuilder: (_, index) => itemRow(items[index]),
                ),
            ],
          ],
        ),
      ),
      footer: FilledButton(
        key: const ValueKey('manual_sync_submit'),
        onPressed:
            selected.isEmpty
                ? null
                : () => Navigator.pop(
                  context,
                  ManualSyncSelection.items(
                    selected,
                    parentFolderIds:
                        selected
                            .map((key) => byKey[key]?.page?.folderId)
                            .whereType<String>(),
                  ),
                ),
        child: const Text('Sync now'),
      ),
    );
  }
}
