import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/library_item.dart';
import '../../data/page_model.dart';
import '../../search/search_controller.dart';
import '../../search/search_models.dart';
import '../../widgets/library/library_preview.dart';
import '../../widgets/search/search_match_widgets.dart';

class LibrarySearchScreen extends ConsumerStatefulWidget {
  const LibrarySearchScreen({super.key, required this.userId});
  final String userId;
  @override
  ConsumerState<LibrarySearchScreen> createState() =>
      _LibrarySearchScreenState();
}

class _LibrarySearchScreenState extends ConsumerState<LibrarySearchScreen> {
  final _input = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String? _type;
  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _query = value.trim());
    });
    setState(() {});
  }

  Future<void> _open(LibraryItem item, [SearchUnit? unit]) async {
    FocusScope.of(context).unfocus();
    if (unit?.sheet != null) {
      ref.read(searchDestinationProvider.notifier).state = SearchDestination(
        item.id,
        unit!.sheet!.id,
      );
    }
    await context.push(
      item.folder != null
          ? '/folders/${item.id}'
          : '/pages/${item.type}/${item.id}',
    );
    if (mounted) {
      ref.invalidate(searchPreviewProvider);
      unawaited(ref.read(librarySearchProvider(widget.userId)).refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(librarySearchProvider(widget.userId));
    final results = searchLibrary(state.library, _query, type: _type);
    final all = searchLibrary(state.library, _query);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('library-search-input'),
                      controller: _input,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: _changed,
                      onSubmitted: (v) {
                        _debounce?.cancel();
                        setState(() => _query = v.trim());
                        FocusScope.of(context).unfocus();
                      },
                      decoration: InputDecoration(
                        hintText: 'Search all notes',
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: colors.surfaceContainerHighest,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(32),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(32),
                          borderSide: BorderSide.none,
                        ),
                        suffixIcon:
                            _input.text.isEmpty
                                ? null
                                : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.cancel),
                                  onPressed: () {
                                    _input.clear();
                                    _changed('');
                                  },
                                ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close search',
                    onPressed:
                        () =>
                            context.canPop()
                                ? context.pop()
                                : context.go('/home'),
                    icon: const Icon(Icons.close, size: 28),
                  ),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  for (final entry
                      in <String?, String>{
                        null: 'All',
                        PageType.quicknote: 'Quicknotes',
                        PageType.notebook: 'Notebooks',
                        PageType.textdoc: 'Text Docs',
                        'folder': 'Folders',
                      }.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(
                          '${entry.value}${_query.isEmpty ? '' : ' (${entry.key == null ? all.totalCount : searchLibrary(state.library, _query, type: entry.key).totalCount})'}',
                        ),
                        selected: _type == entry.key,
                        onSelected: (_) => setState(() => _type = entry.key),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                children: [
                  if (state.loading || state.indexing)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Column(
                        children: [
                          LinearProgressIndicator(
                            value:
                                state.loading || state.total == 0
                                    ? null
                                    : state.done / state.total,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            state.loading
                                ? 'Loading your library…'
                                : 'Indexing ${state.done} of ${state.total} pages for search…',
                            style: TextStyle(color: colors.onSurfaceVariant),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  if (state.error != null) _notice(state.error!, retry: true),
                  if (!state.indexing && state.incomplete > 0)
                    _indexingNotice(state),
                  if (_query.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 60),
                      child: Column(
                        children: [
                          Icon(
                            Icons.find_in_page_outlined,
                            size: 56,
                            color: colors.primary,
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Find anything in your notes',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Search titles, folders, typed text, handwriting and text in images across your library.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    Text(
                      '${results.totalCount} ${results.totalCount == 1 ? 'result' : 'results'} · ${results.pageCount} matching ${results.pageCount == 1 ? 'page' : 'pages'}',
                      key: const ValueKey('search-total'),
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    if (results.totalCount == 0 && !state.loading)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Text(
                          state.indexing
                              ? 'No matches yet. More results may appear as indexing finishes.'
                              : 'No matches for “$_query”. Try a different word.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (results.titles.isNotEmpty) ...[
                      _heading('Titles', results.titles.length),
                      _horizontalTitles(results.titles),
                    ],
                    if (results.folders.isNotEmpty) ...[
                      _heading('Folders', results.folders.length),
                      for (final folder in results.folders)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.folder_rounded,
                            color: folder.folder!.displayColor,
                            size: 34,
                          ),
                          title: SearchHighlightedText(folder.name, _query),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _open(folder),
                        ),
                    ],
                    if (results.documents.isNotEmpty) ...[
                      _heading('Written Notes', results.pageCount),
                      for (final doc in results.documents) _document(doc),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _indexingNotice(LibrarySearchController state) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Search needs attention on ${state.incomplete} ${state.incomplete == 1 ? 'page' : 'pages'}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text(
              'Some text or previews are unavailable. Other results are still searchable.',
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed:
                      () => _showIndexingDetails(List.of(state.problems)),
                  child: const Text('See details'),
                ),
                if (state.problems.any((p) => p.issues.any((i) => i.canRetry)))
                  TextButton(
                    onPressed: () => ref.invalidate(searchRecognizerProvider),
                    child: const Text('Retry indexing'),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _showIndexingDetails(List<SearchPageProblem> problems) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder:
            (sheetContext) => FractionallySizedBox(
              heightFactor: .8,
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 8, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Search details',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close details',
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                        itemCount: problems.length,
                        separatorBuilder: (_, __) => const Divider(height: 28),
                        itemBuilder: (_, index) {
                          final problem = problems[index];
                          final unit = problem.unit;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                unit.item.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                unit.sheet == null
                                    ? 'Document text'
                                    : 'Page ${unit.number}',
                              ),
                              for (final issue in problem.issues)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(issue.message),
                                ),
                              TextButton.icon(
                                onPressed: () {
                                  Navigator.pop(sheetContext);
                                  unawaited(_open(unit.item, unit));
                                },
                                icon: const Icon(Icons.open_in_new),
                                label: const Text('Open note'),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
      );

  Widget _notice(String text, {required bool retry}) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text),
            if (retry)
              TextButton(
                onPressed: () {
                  ref.invalidate(searchRecognizerProvider);
                },
                child: const Text('Retry indexing'),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _heading(String title, int count) => Padding(
    padding: const EdgeInsets.only(top: 30, bottom: 16),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        Text(
          '$count',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );

  Widget _horizontalTitles(List<LibraryItem> items) => SizedBox(
    height: 191 + 3 * _searchLineHeight(context),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(width: 16),
      itemBuilder: (_, i) {
        final item = items[i];
        return SizedBox(
          width: 148,
          child: InkWell(
            onTap: () => _open(item),
            borderRadius: BorderRadius.circular(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: 175, child: LibraryPreview(item: item)),
                const SizedBox(height: 10),
                SearchHighlightedText(
                  item.name,
                  _query,
                  maxLines: 2,
                  bold: true,
                ),
                const SizedBox(height: 5),
                Text(
                  _typeLabel(item.type),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _document(SearchDocumentMatch doc) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => _open(doc.item, doc.pages.first.unit),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(
                  doc.item.type == PageType.notebook
                      ? Icons.menu_book_outlined
                      : Icons.description_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SearchHighlightedText(doc.item.name, _query, bold: true),
                      Text(
                        '${_typeLabel(doc.item.type)} · ${doc.pages.length} matching ${doc.pages.length == 1 ? 'page' : 'pages'}',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 188 + 3 * _searchLineHeight(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: doc.pages.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (_, i) {
              final match = doc.pages[i];
              return SizedBox(
                width: 210,
                child: InkWell(
                  onTap: () => _open(doc.item, match.unit),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 174,
                        width: 210,
                        child: SearchMatchPreview(match: match),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        match.unit.sheet == null
                            ? 'Document text'
                            : 'p. ${match.unit.number}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 5),
                      SearchHighlightedText(
                        searchSnippet(match.matches.first.text, _query),
                        _query,
                        maxLines: 2,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const Divider(height: 28),
      ],
    ),
  );
}

String _typeLabel(String type) => switch (type) {
  PageType.notebook => 'Notebook',
  PageType.quicknote => 'Quicknote',
  PageType.textdoc => 'Text Doc',
  _ => 'Folder',
};

// Match the actual font metrics and the user's scaler rather than assuming a
// fixed card height. This also supports nonlinear system text scaling.
double _searchLineHeight(BuildContext context) {
  final painter = TextPainter(
    text: TextSpan(text: 'Ay', style: Theme.of(context).textTheme.bodyMedium),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final height = painter.height.ceilToDouble();
  painter.dispose();
  return height;
}
