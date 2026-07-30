import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/page_model.dart';
import '../../providers/providers.dart';

class PageEditorScreen extends ConsumerStatefulWidget {
  const PageEditorScreen({super.key, required this.page});

  final NotePage page;

  @override
  ConsumerState<PageEditorScreen> createState() => _PageEditorScreenState();
}

class _PageEditorScreenState extends ConsumerState<PageEditorScreen> {
  late quill.QuillController _controller;
  Timer? _debounce;
  bool _loaded = false;
  bool _saving = false;

  bool get _isTextDoc => widget.page.pageType == PageType.textdoc;

  @override
  void initState() {
    super.initState();
    _controller = quill.QuillController.basic();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  quill.Document _documentFromStoredContent(String value) {
    if (value.trim().isEmpty) return quill.Document();
    try {
      final decoded = jsonDecode(value);
      if (decoded is List) return quill.Document.fromJson(decoded);
    } catch (_) {
      // Quicknotes and older text docs were saved as plain text.
    }
    return quill.Document()..insert(0, value);
  }

  String get _storedContent => _isTextDoc
      ? jsonEncode(_controller.document.toDelta().toJson())
      : _controller.document.toPlainText();

  void _onChanged() {
    if (!_loaded) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _saveNow);
  }

  Future<void> _saveNow() async {
    if (!_loaded || _saving) return;
    _debounce?.cancel();
    _saving = true;
    try {
      final user = ref.read(currentUserProvider);
      if (user == null) return;
      await ref.read(pageRepositoryProvider).updateDraftContent(
            pageId: widget.page.id,
            userId: user.id,
            contentText: _storedContent,
          );
    } finally {
      _saving = false;
    }
  }

  Future<bool> _saveBeforeLeaving() async {
    await _saveNow();
    return true;
  }

  Future<void> _renamePage() async {
    final controller = TextEditingController(text: widget.page.pageTitle ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename page'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final user = ref.read(currentUserProvider);
    if (title != null && user != null) {
      await ref.read(pageRepositoryProvider).editPage(widget.page, pageTitle: title);
    }
  }

  Future<void> _insertImage() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = result?.files.single.path;
    if (path == null) return;
    final selection = _controller.selection;
    final index = selection.baseOffset < 0
        ? _controller.document.length
        : selection.start;
    _controller.replaceText(
      index,
      selection.isValid ? selection.end - selection.start : 0,
      quill.BlockEmbed.image(path),
      TextSelection.collapsed(offset: index + 1),
    );
  }

  void _insertTable() {
    final selection = _controller.selection;
    final index = selection.baseOffset < 0
        ? _controller.document.length
        : selection.start;
    const table = '\n| Column 1 | Column 2 |\n|----------|----------|\n|          |          |\n';
    _controller.replaceText(index, 0, table, TextSelection.collapsed(offset: index + table.length));
  }

  void _setLineHeight(String height) {
    _controller.formatSelection(quill.Attribute.fromKeyValue('line-height', height));
  }

  @override
  Widget build(BuildContext context) {
    final draftAsync = ref.watch(pageDraftProvider(widget.page.id));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _saveBeforeLeaving() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Save and go back',
            onPressed: () async {
              if (await _saveBeforeLeaving() && context.mounted) Navigator.of(context).pop();
            },
          ),
          title: Text(widget.page.displayTitle),
          actions: [
            IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Rename', onPressed: _renamePage),
          ],
        ),
        body: draftAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('Could not load page: $error')),
          data: (draft) {
            if (!_loaded) {
              _controller.dispose();
              _controller = quill.QuillController(
                document: _documentFromStoredContent(draft.contentText),
                selection: const TextSelection.collapsed(offset: 0),
              );
              _controller.addListener(_onChanged);
              _loaded = true;
            }
            return Column(
              children: [
                if (_isTextDoc) ...[
                  quill.QuillSimpleToolbar(
                    controller: _controller,
                    config: const quill.QuillSimpleToolbarConfig(
                      showAlignmentButtons: true,
                      showLineHeightButton: true,
                    ),
                  ),
                  _TextDocInsertBar(onImage: _insertImage, onTable: _insertTable, onLineHeight: _setLineHeight),
                ],
                const Divider(height: 1),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: quill.QuillEditor.basic(
                      controller: _controller,
                      config: quill.QuillEditorConfig(
                        placeholder: _isTextDoc ? 'Start writing your document...' : 'Start writing...',
                        expands: true,
                        padding: EdgeInsets.zero,
                        embedBuilders: const [_LocalImageEmbedBuilder()],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TextDocInsertBar extends StatelessWidget {
  const _TextDocInsertBar({required this.onImage, required this.onTable, required this.onLineHeight});

  final VoidCallback onImage;
  final VoidCallback onTable;
  final ValueChanged<String> onLineHeight;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          IconButton(icon: const Icon(Icons.image_outlined), tooltip: 'Insert image', onPressed: onImage),
          IconButton(icon: const Icon(Icons.table_chart_outlined), tooltip: 'Insert table', onPressed: onTable),
          PopupMenuButton<String>(
            tooltip: 'Line height',
            icon: const Icon(Icons.format_line_spacing),
            onSelected: onLineHeight,
            itemBuilder: (context) => const [
              PopupMenuItem(value: '1.0', child: Text('Single')),
              PopupMenuItem(value: '1.5', child: Text('1.5 lines')),
              PopupMenuItem(value: '2.0', child: Text('Double')),
            ],
          ),
        ],
      ),
    );
  }
}

class _LocalImageEmbedBuilder extends quill.EmbedBuilder {
  const _LocalImageEmbedBuilder();

  @override
  String get key => quill.BlockEmbed.imageType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final path = embedContext.node.value.data as String;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Image.file(
        File(path),
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Text('Image file is unavailable.'),
      ),
    );
  }
}
