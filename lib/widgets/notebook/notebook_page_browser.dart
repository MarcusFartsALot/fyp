import 'dart:async';
import 'package:flutter/material.dart';
import '../../data/notebook_element.dart';
import '../../data/notebook_model.dart';
import '../../data/notebook_page_model.dart';
import '../../data/notebook_page_settings.dart';
import '../../services/notebook_pdf_cache.dart';
import 'notebook_tool_sheets.dart';

class NotebookPageBrowser extends StatefulWidget {
  const NotebookPageBrowser({
    super.key,
    required this.notebook,
    required this.pages,
    required this.onSelected,
    this.search = false,
  });
  final Notebook notebook;
  final List<NotebookPage> pages;
  final ValueChanged<String> onSelected;
  final bool search;
  @override
  State<NotebookPageBrowser> createState() => _NotebookPageBrowserState();
}

class _NotebookPageBrowserState extends State<NotebookPageBrowser> {
  final _query = TextEditingController();
  final _number = TextEditingController();
  final _text = <String, String>{};
  String _filter = 'all';
  bool _indexing = false;
  int _failed = 0;
  String? _numberError;
  @override
  void initState() {
    super.initState();
    for (final page in widget.pages) {
      _text[page.id] = [
        NotebookPageSettings.of(page.elements).outline,
        ...page.elements.whereType<TextElement>().map((e) => e.text),
      ].join('\n');
    }
    unawaited(_indexPdf());
  }

  Future<void> _indexPdf() async {
    final path = widget.notebook.localPdfPath;
    if (path == null) return;
    _indexing = true;
    for (final page in widget.pages) {
      if (!mounted) return;
      if (page.backgroundType != NotebookBackgroundType.pdf) continue;
      try {
        final text = await NotebookPdfCache.shared.pageText(
          path,
          page.pdfPageNumber!,
        );
        if (!mounted) return;
        setState(() => _text[page.id] = '${_text[page.id]}\n$text');
      } catch (_) {
        if (mounted) setState(() => _failed++);
      }
    }
    if (mounted) setState(() => _indexing = false);
  }

  @override
  void dispose() {
    _query.dispose();
    _number.dispose();
    super.dispose();
  }

  void _select(String id) {
    Navigator.pop(context);
    widget.onSelected(id);
  }

  void _go() {
    final number = int.tryParse(_number.text);
    if (number == null || number < 1 || number > widget.pages.length) {
      setState(() => _numberError = 'Enter 1 to ${widget.pages.length}');
      return;
    }
    _select(widget.pages[number - 1].id);
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.text.trim().toLowerCase();
    final results =
        widget.pages.where((page) {
          final settings = NotebookPageSettings.of(page.elements);
          if (_filter == 'favorites' && !settings.favorite) return false;
          if (_filter == 'outline' && settings.outline.isEmpty) return false;
          return query.isEmpty || _text[page.id]!.toLowerCase().contains(query);
        }).toList();
    return NotebookSettingsSheet(
      title: widget.search ? 'Search' : 'Go to Page',
      children: [
        TextField(
          key: const ValueKey('notebook_page_search'),
          controller: _query,
          autofocus: widget.search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search text and PDF content',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('notebook_page_number'),
                controller: _number,
                keyboardType: TextInputType.number,
                onSubmitted: (_) => _go(),
                decoration: InputDecoration(
                  labelText: 'Page number',
                  errorText: _numberError,
                ),
              ),
            ),
            TextButton(onPressed: _go, child: const Text('Go')),
          ],
        ),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'all', label: Text('All')),
            ButtonSegment(value: 'favorites', label: Text('Favorites')),
            ButtonSegment(value: 'outline', label: Text('Outline')),
          ],
          selected: {_filter},
          onSelectionChanged: (value) => setState(() => _filter = value.first),
        ),
        if (_indexing) const LinearProgressIndicator(),
        if (_failed > 0)
          const Text(
            'Some PDF text could not be loaded. Annotation text is still searchable.',
          ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('Search includes typed text and selectable PDF text.'),
        ),
        if (results.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No matching pages.'),
          ),
        for (final page in results.take(100))
          ListTile(
            key: ValueKey('notebook_search_result_${page.id}'),
            leading: Icon(
              NotebookPageSettings.of(page.elements).favorite
                  ? Icons.bookmark
                  : Icons.description_outlined,
            ),
            title: Text('Page ${page.pageNumber}'),
            subtitle: Text(
              _snippet(page.id, query),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => _select(page.id),
          ),
        if (results.length > 100)
          const Text(
            'Showing the first 100 matches. Refine your search or enter a page number.',
          ),
      ],
    );
  }

  String _snippet(String id, String query) {
    final text = _text[id]!.trim();
    final match = query.isEmpty ? 0 : text.toLowerCase().indexOf(query);
    final start = match > 30 ? match - 30 : 0;
    return text.substring(start).replaceAll('\n', ' ');
  }
}
