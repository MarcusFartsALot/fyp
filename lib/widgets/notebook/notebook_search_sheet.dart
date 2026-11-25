import 'dart:async';
import 'package:flutter/material.dart';
import '../common/jm_bottom_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../search/notebook_search.dart';
import '../../search/search_controller.dart';
import '../../search/search_models.dart';
import '../../theme/app_theme.dart';
import '../search/search_match_widgets.dart';

/// Notes-only search for both Quick Notes and Notebooks. Returns the selected
/// sheet ID to the editor; indexing never navigates or changes the active page.
class NotebookSearchSheet extends ConsumerStatefulWidget {
  const NotebookSearchSheet({super.key, required this.request});
  final NotebookSearchRequest request;

  @override
  ConsumerState<NotebookSearchSheet> createState() =>
      _NotebookSearchSheetState();
}

class _NotebookSearchSheetState extends ConsumerState<NotebookSearchSheet> {
  final _input = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _changed(String value) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  void _submit(String value) {
    _debounce?.cancel();
    setState(() => _query = value.trim());
  }

  void _select(String pageId) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(pageId);
  }

  void _retry() {
    // Recreate the recognizer too: a failed model download is remembered for
    // the current indexing run, but an explicit retry should try again.
    ref.invalidate(searchRecognizerProvider);
    ref.invalidate(notebookSearchProvider(widget.request));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(notebookSearchProvider(widget.request));
    final matches =
        searchLibrary(
          state.library,
          _query,
        ).documents.expand((document) => document.pages).toList();
    final colors = Theme.of(context).colorScheme;
    final busy = state.loading || state.indexing;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .98,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Material(
              color: AppColors.secondaryToolbarOf(context),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              clipBehavior: Clip.antiAlias,
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    const NotebookSheetHandle(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 16, 6, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey('notebook_page_search'),
                              controller: _input,
                              autofocus: true,
                              textInputAction: TextInputAction.search,
                              onChanged: _changed,
                              onSubmitted: (value) {
                                _submit(value);
                                FocusScope.of(context).unfocus();
                              },
                              decoration: InputDecoration(
                                hintText: 'Search notes',
                                filled: true,
                                fillColor: AppColors.sheetGroupOf(context),
                                prefixIconColor: IconTheme.of(context).color,
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon:
                                    _input.text.isEmpty
                                        ? null
                                        : IconButton(
                                          tooltip: 'Clear search',
                                          icon: const Icon(
                                            Icons.cancel,
                                            size: 21,
                                          ),
                                          onPressed: () {
                                            _input.clear();
                                            _submit('');
                                          },
                                        ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Notes',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              _query.isEmpty
                                  ? 'Search this document'
                                  : _pageCount(matches.length),
                              textAlign: TextAlign.end,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (busy) ...[
                      LinearProgressIndicator(
                        minHeight: 2,
                        value:
                            state.loading || state.total == 0
                                ? null
                                : state.done / state.total,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            state.loading
                                ? 'Preparing search…'
                                : 'Reading pages ${state.done} of ${state.total}…',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ] else
                      const Divider(height: 1),
                    Expanded(
                      child: ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: matches.length + 1,
                        itemBuilder: (context, index) {
                          if (index > 0) {
                            final match = matches[index - 1];
                            return _PageResult(
                              key: ValueKey(
                                'notebook_search_result_${match.unit.id}',
                              ),
                              match: match,
                              query: _query,
                              onTap: () => _select(match.unit.sheet!.id),
                            );
                          }
                          return Column(
                            children: [
                              if (state.error != null)
                                Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(state.error!),
                                      TextButton(
                                        onPressed: _retry,
                                        child: const Text('Retry search'),
                                      ),
                                    ],
                                  ),
                                ),
                              if (state.problems.isNotEmpty)
                                _Problems(
                                  problems: state.problems,
                                  onRetry: busy ? null : _retry,
                                  onSelected: _select,
                                ),
                              if (_query.isEmpty)
                                const _SearchHint(
                                  icon: Icons.manage_search,
                                  title: 'Find a word or phrase',
                                  message:
                                      'Search typed text, handwriting, and text '
                                      'in images or PDFs in this document',
                                )
                              else if (matches.isEmpty && state.error == null)
                                _SearchHint(
                                  icon:
                                      busy
                                          ? Icons.document_scanner_outlined
                                          : Icons.search_off,
                                  title:
                                      busy
                                          ? 'Looking through your pages…'
                                          : 'No matching pages',
                                  message:
                                      busy
                                          ? 'Results appear as pages are read'
                                          : 'Try another word or a shorter phrase',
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
          ),
        ),
      ),
    );
  }

  String _pageCount(int count) =>
      '$count ${count == 1 ? 'matching page' : 'matching pages'}';
}

class _PageResult extends StatelessWidget {
  const _PageResult({
    super.key,
    required this.match,
    required this.query,
    required this.onTap,
  });
  final SearchPageMatch match;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final previewWidth = (constraints.maxWidth * .27).clamp(76.0, 116.0);
      return Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Page ${match.unit.number}',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 12),
                            SearchHighlightedText(
                              notebookSearchExcerpt(match, query),
                              query,
                              maxLines: 5,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      SizedBox(
                        width: previewWidth,
                        height: previewWidth * 1.38,
                        child: ExcludeSemantics(
                          child: SearchMatchPreview(match: match),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _SearchHint extends StatelessWidget {
  const _SearchHint({
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title, message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 36),
    child: Column(
      children: [
        Icon(icon, size: 36),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

class _Problems extends StatelessWidget {
  const _Problems({
    required this.problems,
    required this.onRetry,
    required this.onSelected,
  });
  final List<SearchPageProblem> problems;
  final VoidCallback? onRetry;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Text(
      problems.length == 1
          ? '1 page needs attention'
          : '${problems.length} pages need attention',
      style: Theme.of(context).textTheme.bodyMedium,
    ),
    subtitle: Text(
      'Available text is still searchable',
      style: Theme.of(context).textTheme.bodySmall,
    ),
    children: [
      for (final problem in problems)
        ListTile(
          title: Text('Page ${problem.unit.number}'),
          subtitle: Text(
            problem.issues.map((issue) => issue.message).join('\n'),
          ),
          trailing: IconButton(
            tooltip: 'Open page ${problem.unit.number}',
            icon: const Icon(Icons.arrow_forward),
            onPressed: () => onSelected(problem.unit.sheet!.id),
          ),
        ),
      if (problems.any(
        (problem) => problem.issues.any((issue) => issue.canRetry),
      ))
        TextButton(onPressed: onRetry, child: const Text('Retry indexing')),
    ],
  );
}
