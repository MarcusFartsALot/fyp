import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';

import '../../data/page_model.dart';
import '../../data/quicknote_model.dart';
import '../../data/text_document_model.dart';
import '../../providers/providers.dart';
import '../../theme/app_theme.dart';

const _tableEmbedType = 'jm_notes_table';

Map<String, dynamic>? _tableDataFromDeltaInsert(Object? insert) {
  if (insert is! Map) return null;
  try {
    final insertMap = Map<String, dynamic>.from(insert);
    final directData = insertMap[_tableEmbedType];
    if (directData is String) {
      return Map<String, dynamic>.from(jsonDecode(directData) as Map);
    }

    final customData = insertMap[quill.BlockEmbed.customType];
    if (customData is! String) return null;
    final customMap = Map<String, dynamic>.from(jsonDecode(customData) as Map);
    final tableData = customMap[_tableEmbedType];
    if (tableData is! String) return null;
    return Map<String, dynamic>.from(jsonDecode(tableData) as Map);
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> _deltaInsertWithTableData(
  Map<dynamic, dynamic> insert,
  Map<String, dynamic> tableData,
) {
  final insertMap = Map<String, dynamic>.from(insert);
  if (insertMap[_tableEmbedType] is String) {
    return <String, dynamic>{
      ...insertMap,
      _tableEmbedType: jsonEncode(tableData),
    };
  }

  final customData = insertMap[quill.BlockEmbed.customType];
  final customMap = customData is String
      ? Map<String, dynamic>.from(jsonDecode(customData) as Map)
      : <String, dynamic>{};
  customMap[_tableEmbedType] = jsonEncode(tableData);
  return <String, dynamic>{
    ...insertMap,
    quill.BlockEmbed.customType: jsonEncode(customMap),
  };
}

class _InitialEditorContent {
  _InitialEditorContent.textDocument(TextDocument document)
      : delta = document.contentDelta,
        plainText = document.plainText;

  _InitialEditorContent.quickNote(QuickNote quickNote)
      : delta = null,
        plainText = quickNote.contentText;

  final List<dynamic>? delta;
  final String plainText;
}

class _EditorSnapshot {
  const _EditorSnapshot.textDocument({
    required this.delta,
    required this.plainText,
  });

  const _EditorSnapshot.quickNote(this.plainText) : delta = null;

  final List<dynamic>? delta;
  final String plainText;

  String get cacheKey =>
      delta == null ? 'quicknote:$plainText' : 'textdoc:${jsonEncode(delta)}';
}

class PageEditorScreen extends ConsumerStatefulWidget {
  const PageEditorScreen({super.key, required this.page});

  final NotePage page;

  @override
  ConsumerState<PageEditorScreen> createState() => _PageEditorScreenState();
}

class _PageEditorScreenState extends ConsumerState<PageEditorScreen> {
  late quill.QuillController _controller;
  final FocusNode _editorFocusNode = FocusNode();
  final ScrollController _editorScrollController = ScrollController();
  Timer? _debounce;
  Timer? _recentTableExitTimer;
  Future<void> _saveQueue = Future.value();
  String? _lastQueuedContent;
  final Map<String, List<List<String>>> _pendingTableRows = {};
  final Set<String> _focusedTableIds = {};
  String? _recentlyExitedTableId;
  bool _loaded = false;

  bool get _isTextDoc => widget.page.pageType == PageType.textdoc;

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  bool _dismissKeyboardOnPullDown(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical ||
        MediaQuery.viewInsetsOf(context).bottom == 0) {
      return false;
    }

    final isPullingDown = switch (notification) {
      ScrollUpdateNotification(:final dragDetails, :final scrollDelta) =>
        dragDetails != null && (scrollDelta ?? 0) < -2,
      OverscrollNotification(:final dragDetails, :final overscroll) =>
        dragDetails != null && overscroll < 0,
      _ => false,
    };
    if (isPullingDown) _dismissKeyboard();
    return false;
  }

  @override
  void initState() {
    super.initState();
    _controller = quill.QuillController.basic();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _recentTableExitTimer?.cancel();
    _controller.dispose();
    _editorFocusNode.dispose();
    _editorScrollController.dispose();
    super.dispose();
  }

  quill.Document _documentFromInitialContent(_InitialEditorContent content) {
    final delta = content.delta;
    if (delta != null) {
      try {
        return quill.Document.fromJson(delta);
      } catch (_) {
        return quill.Document()..insert(0, content.plainText);
      }
    }
    if (content.plainText.isEmpty) return quill.Document();
    return quill.Document()..insert(0, content.plainText);
  }

  _EditorSnapshot get _currentSnapshot {
    if (!_isTextDoc) {
      var contentText = _controller.document.toPlainText();
      if (contentText.endsWith('\n')) {
        contentText = contentText.substring(0, contentText.length - 1);
      }
      return _EditorSnapshot.quickNote(contentText);
    }

    // Cell edits live in their TextEditingControllers until focus leaves the
    // table. Overlay staged rows while autosaving so a focused cell is saved
    // without replacing (and rebuilding) the embed underneath its cursor.
    final operations =
        _controller.document.toDelta().toJson().map((rawOperation) {
      final operation = Map<String, dynamic>.from(rawOperation as Map);
      final insert = operation['insert'];
      final data = _tableDataFromDeltaInsert(insert);
      if (data == null || insert is! Map) return operation;
      final tableId = data['id'] as String?;
      final stagedRows = tableId == null ? null : _pendingTableRows[tableId];
      if (stagedRows == null) return operation;

      data['rows'] = stagedRows
          .map((row) => List<String>.from(row))
          .toList(growable: false);
      operation['insert'] = _deltaInsertWithTableData(insert, data);
      return operation;
    }).toList(growable: false);
    return _EditorSnapshot.textDocument(
      delta: operations,
      plainText: _plainTextFromOperations(operations),
    );
  }

  String _plainTextFromOperations(List<dynamic> operations) {
    final buffer = StringBuffer();
    for (final rawOperation in operations) {
      if (rawOperation is! Map) continue;
      final insert = rawOperation['insert'];
      if (insert is String) {
        buffer.write(insert);
        continue;
      }
      final tableData = _tableDataFromDeltaInsert(insert);
      final rows = tableData?['rows'];
      if (rows is! List) continue;
      for (final row in rows) {
        if (row is List) buffer.writeln(row.join('\t'));
      }
    }
    return buffer.toString();
  }

  void _onChanged() {
    if (!_loaded) return;
    _scheduleSave();
  }

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _saveCurrentContent);
  }

  void _saveCurrentContent({bool force = false}) =>
      _enqueueSave(_currentSnapshot, force: force);

  void _enqueueSave(_EditorSnapshot snapshot, {bool force = false}) {
    if (!_loaded || (!force && snapshot.cacheKey == _lastQueuedContent)) {
      return;
    }
    _lastQueuedContent = snapshot.cacheKey;
    _saveQueue = _saveQueue.then(
      (_) => _persistSnapshot(snapshot),
      onError: (_, __) => _persistSnapshot(snapshot),
    );
  }

  Future<void> _persistSnapshot(_EditorSnapshot snapshot) {
    final repository = ref.read(textDocRepositoryProvider);
    if (_isTextDoc) {
      return repository.updateTextDocument(
        pageId: widget.page.id,
        userId: widget.page.userId,
        contentDelta: snapshot.delta!,
        plainText: snapshot.plainText,
      );
    }
    return repository.updateQuickNote(
      pageId: widget.page.id,
      userId: widget.page.userId,
      contentText: snapshot.plainText,
    );
  }

  Future<void> _saveBeforeLeaving() async {
    if (!_loaded) return;
    _debounce?.cancel();
    _flushPendingTableEdits();
    _debounce?.cancel();
    final snapshot = _currentSnapshot;
    _enqueueSave(snapshot, force: true);
    await _saveQueue;
    // A final direct write makes Back deterministic even if the debounce or
    // an earlier queued write was interrupted by navigation.
    await _persistSnapshot(snapshot);
    _lastQueuedContent = snapshot.cacheKey;
    if (_isTextDoc) {
      ref.invalidate(textDocumentProvider(widget.page.id));
    } else {
      ref.invalidate(quickNoteProvider(widget.page.id));
    }
  }

  Future<void> _renamePage() async {
    final titleController =
        TextEditingController(text: widget.page.pageTitle ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename page'),
        content: TextField(controller: titleController, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, titleController.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (title != null) {
      await ref
          .read(textDocRepositoryProvider)
          .editPage(widget.page, pageTitle: title);
    }
    WidgetsBinding.instance
        .addPostFrameCallback((_) => titleController.dispose());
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

  Future<void> _insertVideo() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.video);
    final path = result?.files.single.path;
    if (path == null) return;
    final selection = _controller.selection;
    final index = selection.baseOffset < 0
        ? _controller.document.length
        : selection.start;
    _controller.replaceText(
      index,
      selection.isValid ? selection.end - selection.start : 0,
      quill.BlockEmbed.video(path),
      TextSelection.collapsed(offset: index + 1),
    );
  }

  Future<void> _showMediaMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Center(
            child: Material(
              color: const Color(0xFF171719),
              borderRadius: BorderRadius.circular(30),
              child: SizedBox(
                width: 260,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        leading: const Icon(Icons.image_outlined,
                            color: Colors.white),
                        title: const Text('Image',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                        onTap: () async {
                          Navigator.pop(sheetContext);
                          await _insertImage();
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.video_library_outlined,
                            color: Colors.white),
                        title: const Text('Video',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                        onTap: () async {
                          Navigator.pop(sheetContext);
                          await _insertVideo();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _insertTable() async {
    final dimensions = await showDialog<({int rows, int columns})>(
      context: context,
      builder: (dialogContext) => const _TableSizeDialog(),
    );
    if (dimensions == null) return;

    final table = <String, dynamic>{
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'rows': List.generate(
        dimensions.rows,
        (_) => List.filled(dimensions.columns, ''),
      ),
    };
    final selection = _controller.selection;
    final index = selection.baseOffset < 0
        ? _controller.document.length
        : selection.start;
    _controller.replaceText(
      index,
      0,
      quill.BlockEmbed.custom(
        quill.CustomBlockEmbed(_tableEmbedType, jsonEncode(table)),
      ),
      TextSelection.collapsed(offset: index + 1),
    );
  }

  void _stageTableCell(String tableId, int row, int column, String value) {
    final rows = _pendingTableRows.putIfAbsent(
      tableId,
      () => _tableRowsFromDocument(tableId) ?? <List<String>>[],
    );
    if (row < rows.length) {
      while (rows[row].length <= column) {
        rows[row].add('');
      }
      rows[row][column] = value;
      _scheduleSave();
    }
  }

  void _setTableFocus(String tableId, bool hasFocus) {
    if (!mounted) return;
    final changed = hasFocus
        ? _focusedTableIds.add(tableId)
        : _focusedTableIds.remove(tableId);
    _recentTableExitTimer?.cancel();
    if (hasFocus) {
      _recentlyExitedTableId = null;
    } else {
      _recentlyExitedTableId = tableId;
      _recentTableExitTimer = Timer(const Duration(milliseconds: 500), () {
        if (_recentlyExitedTableId == tableId) {
          _recentlyExitedTableId = null;
        }
      });
    }
    _controller.readOnly = _focusedTableIds.isNotEmpty;
    if (changed) setState(() {});
  }

  int? _tableOffset(String tableId) {
    var offset = 0;
    for (final rawOperation in _controller.document.toDelta().toJson()) {
      final operation = Map<String, dynamic>.from(rawOperation as Map);
      final insert = operation['insert'];
      if (_tableDataFromDeltaInsert(insert)?['id'] == tableId) return offset;
      offset += insert is String ? insert.length : 1;
    }
    return null;
  }

  bool _handleEditorTapUp(
    TapUpDetails details,
    TextPosition Function(Offset offset) getPositionForOffset,
  ) {
    final tableId = _recentlyExitedTableId ??
        (_focusedTableIds.isEmpty ? null : _focusedTableIds.first);
    if (tableId == null) return false;

    var offset = getPositionForOffset(details.localPosition).offset;
    final tableOffset = _tableOffset(tableId);
    final maximumOffset = math.max(0, _controller.document.length - 1);
    offset = offset.clamp(0, maximumOffset);
    if (tableOffset != null && offset == tableOffset) {
      offset = math.min(tableOffset + 1, maximumOffset);
    }

    _recentlyExitedTableId = null;
    _recentTableExitTimer?.cancel();
    _focusedTableIds.remove(tableId);
    _controller.readOnly = _focusedTableIds.isNotEmpty;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _focusedTableIds.isNotEmpty) return;
      _controller.updateSelection(
        TextSelection.collapsed(offset: offset),
        quill.ChangeSource.local,
      );
      _editorFocusNode.requestFocus();
    });
    return true;
  }

  List<List<String>>? _tableRowsFromDocument(String tableId) {
    for (final rawOperation in _controller.document.toDelta().toJson()) {
      final operation = Map<String, dynamic>.from(rawOperation as Map);
      final insert = operation['insert'];
      final data = _tableDataFromDeltaInsert(insert);
      if (data?['id'] == tableId) {
        return (data!['rows'] as List)
            .map((cells) => List<String>.from(cells as List))
            .toList();
      }
    }
    return null;
  }

  void _flushPendingTableEdits([String? onlyTableId]) {
    final pending = Map<String, List<List<String>>>.from(_pendingTableRows);
    for (final entry in pending.entries) {
      if (onlyTableId != null && entry.key != onlyTableId) continue;
      _pendingTableRows.remove(entry.key);
      _replaceTableRows(entry.key, entry.value);
    }
  }

  void _replaceTableRows(String tableId, List<List<String>> rows) {
    var offset = 0;
    for (final rawOperation in _controller.document.toDelta().toJson()) {
      final operation = Map<String, dynamic>.from(rawOperation as Map);
      final insert = operation['insert'];
      if (insert is String) {
        offset += insert.length;
        continue;
      }
      final data = _tableDataFromDeltaInsert(insert);
      if (data?['id'] == tableId) {
        data!['rows'] = rows;
        _controller.replaceText(
          offset,
          1,
          quill.BlockEmbed.custom(
            quill.CustomBlockEmbed(_tableEmbedType, jsonEncode(data)),
          ),
          // Replacing the one-character embed does not change document
          // length, so preserve wherever the user most recently tapped.
          _controller.selection,
        );
        return;
      }
      offset += 1;
    }
  }

  Future<void> _showFormatSheet() async {
    _dismissKeyboard();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final size = MediaQuery.sizeOf(sheetContext);
        final isLandscape = size.width > size.height;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: size.height * (isLandscape ? 0.9 : 0.72),
          ),
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF1B1B1D),
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: EdgeInsets.fromLTRB(16, 10, 16, isLandscape ? 12 : 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    height: 4,
                    width: 48,
                    decoration: BoxDecoration(
                      color: Colors.white38,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                SizedBox(height: isLandscape ? 6 : 12),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Format & Styles',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(sheetContext),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Theme(
                  data: Theme.of(context).copyWith(
                    colorScheme: Theme.of(context).colorScheme.copyWith(
                          surface: const Color(0xFF1B1B1D),
                          onSurface: Colors.white,
                        ),
                    iconTheme: const IconThemeData(color: Colors.white),
                  ),
                  child: quill.QuillSimpleToolbar(
                    controller: _controller,
                    config: const quill.QuillSimpleToolbarConfig(
                      multiRowsDisplay: false,
                      toolbarSize: 48,
                      color: Color(0xFF1B1B1D),
                      sectionDividerColor: Colors.white24,
                      showFontFamily: true,
                      showFontSize: true,
                      showBoldButton: true,
                      showItalicButton: true,
                      showUnderLineButton: true,
                      showColorButton: true,
                      showBackgroundColorButton: true,
                      showHeaderStyle: true,
                      showListBullets: true,
                      showListCheck: true,
                      showAlignmentButtons: true,
                      showLineHeightButton: true,
                      showLink: true,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _TextDocInsertBar(
                  onImage: _insertImage,
                  onTable: _insertTable,
                  onHighlight: _setHighlight,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  AppBar _buildTextDocAppBar() {
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final isKeyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final hideActionRow = isLandscape && isKeyboardVisible;
    return AppBar(
      backgroundColor: AppColors.primaryLight,
      foregroundColor: Colors.white,
      elevation: 0,
      toolbarHeight: isLandscape ? 48 : kToolbarHeight,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: 'Save and go back',
        onPressed: () async {
          await _saveBeforeLeaving();
          if (mounted) Navigator.of(context).pop();
        },
      ),
      title: Container(
        padding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: isLandscape ? 6 : 9,
        ),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.page.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.keyboard_arrow_down, size: 18),
          ],
        ),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: 'Rename',
          onPressed: _renamePage,
        ),
      ],
      bottom: hideActionRow
          ? null
          : PreferredSize(
              preferredSize: Size.fromHeight(isLandscape ? 44 : 54),
              child: Container(
                color: AppColors.primaryLight,
                height: isLandscape ? 44 : 54,
                padding: EdgeInsets.symmetric(horizontal: isLandscape ? 6 : 12),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.article_outlined),
                      tooltip: 'Document',
                      onPressed: () {},
                    ),
                    IconButton(
                      icon: const Icon(Icons.text_fields),
                      tooltip: 'Format & Styles',
                      onPressed: _showFormatSheet,
                    ),
                    IconButton(
                      icon: const Icon(Icons.table_chart_outlined),
                      tooltip: 'Insert table',
                      onPressed: _insertTable,
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.more_horiz),
                      tooltip: 'More options',
                      onPressed: _showFormatSheet,
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Future<void> _setHighlight(Color color) async {
    final selection = _controller.selection;
    if (!selection.isValid || selection.isCollapsed) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select some text to highlight first.')),
        );
      }
      return;
    }

    final hex =
        '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    _controller
        .formatSelection(quill.Attribute.fromKeyValue('background', hex));

    final plainText = _controller.document.toPlainText();
    final start = selection.start.clamp(0, plainText.length);
    final end = selection.end.clamp(start, plainText.length);
    try {
      await ref.read(annotationRepositoryProvider).saveHighlight(
            userId: widget.page.userId,
            pageId: widget.page.id,
            start: start,
            end: end,
            content: plainText.substring(start, end),
            colorHex: hex,
          );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text('Highlight was applied but could not sync: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<_InitialEditorContent> contentAsync;
    if (_isTextDoc) {
      contentAsync = ref
          .watch(textDocumentProvider(widget.page.id))
          .whenData(_InitialEditorContent.textDocument);
    } else {
      contentAsync = ref
          .watch(quickNoteProvider(widget.page.id))
          .whenData(_InitialEditorContent.quickNote);
    }
    ref.watch(annotationsForPageProvider(widget.page.id));
    final mediaQuery = MediaQuery.of(context);
    final isLandscape = mediaQuery.orientation == Orientation.landscape;
    final isKeyboardVisible = mediaQuery.viewInsets.bottom > 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _saveBeforeLeaving();
        if (context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: _isTextDoc
            ? _buildTextDocAppBar()
            : AppBar(
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Save and go back',
                  onPressed: () async {
                    await _saveBeforeLeaving();
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
                title: Text(widget.page.displayTitle),
                actions: [
                  IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: 'Rename',
                      onPressed: _renamePage),
                ],
              ),
        bottomNavigationBar: _isTextDoc
            ? _MediaExpandBar(
                onPressed: _showMediaMenu,
                onDismissKeyboard: _dismissKeyboard,
                isKeyboardVisible: isKeyboardVisible,
                compact: isLandscape,
              )
            : null,
        body: contentAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) =>
              Center(child: Text('Could not load page: $error')),
          data: (content) {
            if (!_loaded) {
              _controller.dispose();
              _controller = quill.QuillController(
                document: _documentFromInitialContent(content),
                selection: const TextSelection.collapsed(offset: 0),
              );
              _lastQueuedContent = _currentSnapshot.cacheKey;
              _controller.addListener(_onChanged);
              _loaded = true;
            }
            return Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isLandscape ? 24 : 16,
                      vertical: isLandscape ? 8 : 16,
                    ),
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _dismissKeyboardOnPullDown,
                      child: quill.QuillEditor.basic(
                        controller: _controller,
                        focusNode: _editorFocusNode,
                        scrollController: _editorScrollController,
                        config: quill.QuillEditorConfig(
                          placeholder: _isTextDoc
                              ? 'Start writing your document...'
                              : 'Start writing...',
                          expands: true,
                          showCursor: _focusedTableIds.isEmpty,
                          onTapUp: _handleEditorTapUp,
                          padding: EdgeInsets.zero,
                          embedBuilders: [
                            const _LocalImageEmbedBuilder(),
                            const _LocalVideoEmbedBuilder(),
                            _TableEmbedBuilder(
                              onChanged: _stageTableCell,
                              onEditingComplete: _flushPendingTableEdits,
                              onFocusChanged: _setTableFocus,
                            ),
                          ],
                        ),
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
  const _TextDocInsertBar(
      {required this.onImage,
      required this.onTable,
      required this.onHighlight});

  final VoidCallback onImage;
  final VoidCallback onTable;
  final ValueChanged<Color> onHighlight;

  @override
  Widget build(BuildContext context) {
    const colors = [
      Color(0xFFFFF176),
      Color(0xFFA5D6A7),
      Color(0xFF81D4FA),
      Color(0xFFF8BBD0)
    ];
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          IconButton(
              icon: const Icon(Icons.image_outlined),
              tooltip: 'Insert image',
              onPressed: onImage),
          IconButton(
              icon: const Icon(Icons.table_chart_outlined),
              tooltip: 'Insert table',
              onPressed: onTable),
          const Center(
              child: Text('Highlight:', style: TextStyle(fontSize: 12))),
          ...colors.map((color) => IconButton(
                tooltip: 'Highlight selected text',
                onPressed: () => onHighlight(color),
                icon: Container(
                  width: 19,
                  height: 19,
                  decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: Colors.black26)),
                ),
              )),
        ],
      ),
    );
  }
}

class _TableSizeDialog extends StatefulWidget {
  const _TableSizeDialog();

  @override
  State<_TableSizeDialog> createState() => _TableSizeDialogState();
}

class _TableSizeDialogState extends State<_TableSizeDialog> {
  int rows = 2;
  int columns = 2;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Insert table'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _NumberPicker(
                label: 'Rows',
                value: rows,
                onChanged: (value) => setState(() => rows = value)),
            _NumberPicker(
                label: 'Columns',
                value: columns,
                onChanged: (value) => setState(() => columns = value)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () =>
                  Navigator.pop(context, (rows: rows, columns: columns)),
              child: const Text('Insert')),
        ],
      );
}

class _NumberPicker extends StatelessWidget {
  const _NumberPicker(
      {required this.label, required this.value, required this.onChanged});
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(label)),
          IconButton(
              onPressed: value > 1 ? () => onChanged(value - 1) : null,
              icon: const Icon(Icons.remove)),
          Text('$value'),
          IconButton(
              onPressed: value < 10 ? () => onChanged(value + 1) : null,
              icon: const Icon(Icons.add)),
        ],
      );
}

class _TableEmbedBuilder extends quill.EmbedBuilder {
  const _TableEmbedBuilder({
    required this.onChanged,
    required this.onEditingComplete,
    required this.onFocusChanged,
  });

  final void Function(String tableId, int row, int column, String value)
      onChanged;
  final void Function([String? onlyTableId]) onEditingComplete;
  final void Function(String tableId, bool hasFocus) onFocusChanged;

  @override
  String get key => _tableEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    try {
      final rawData = embedContext.node.value.data as String;
      final data = Map<String, dynamic>.from(jsonDecode(rawData) as Map);
      final tableId = data['id'] as String;
      final rawRows = data['rows'] as List;
      if (rawRows.isEmpty) throw const FormatException('Table has no rows.');

      final decodedRows = rawRows
          .map((cells) => (cells as List).map((cell) => '$cell').toList())
          .toList();
      final columnCount = decodedRows.fold<int>(
        0,
        (largest, row) => math.max(largest, row.length),
      );
      if (columnCount == 0) {
        throw const FormatException('Table has no columns.');
      }
      final rows = decodedRows
          .map((row) => <String>[
                ...row,
                ...List.filled(columnCount - row.length, ''),
              ])
          .toList(growable: false);

      return _InlineTableEditor(
        key: ValueKey(tableId),
        tableId: tableId,
        rows: rows,
        onChanged: onChanged,
        onEditingComplete: onEditingComplete,
        onFocusChanged: onFocusChanged,
      );
    } catch (_) {
      return const _InvalidTableEmbed();
    }
  }
}

class _InvalidTableEmbed extends StatelessWidget {
  const _InvalidTableEmbed();

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(Icons.table_chart_outlined,
                color: Theme.of(context).colorScheme.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'This table could not be displayed.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      );
}

class _InlineTableEditor extends StatefulWidget {
  const _InlineTableEditor({
    super.key,
    required this.tableId,
    required this.rows,
    required this.onChanged,
    required this.onEditingComplete,
    required this.onFocusChanged,
  });

  final String tableId;
  final List<List<String>> rows;
  final void Function(String tableId, int row, int column, String value)
      onChanged;
  final void Function([String? onlyTableId]) onEditingComplete;
  final void Function(String tableId, bool hasFocus) onFocusChanged;

  @override
  State<_InlineTableEditor> createState() => _InlineTableEditorState();
}

class _InlineTableEditorState extends State<_InlineTableEditor> {
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, FocusNode> _focusNodes = {};
  final ScrollController _horizontalScrollController = ScrollController();
  bool _hasTableFocus = false;

  String _keyFor(int row, int column) => '$row:$column';

  FocusNode _focusNodeFor(String key) {
    return _focusNodes.putIfAbsent(key, () {
      final node = FocusNode();
      node.addListener(() {
        if (mounted) setState(() {});
      });
      return node;
    });
  }

  void _handleTableFocusChanged(bool hasFocus) {
    if (_hasTableFocus == hasFocus) return;
    _hasTableFocus = hasFocus;
    widget.onFocusChanged(widget.tableId, hasFocus);
    if (!hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_hasTableFocus) {
          widget.onEditingComplete(widget.tableId);
        }
      });
    }
  }

  KeyEventResult _isolateTableKeyEvents(FocusNode _, KeyEvent __) {
    return _hasTableFocus
        ? KeyEventResult.skipRemainingHandlers
        : KeyEventResult.ignored;
  }

  @override
  void didUpdateWidget(covariant _InlineTableEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (var row = 0; row < widget.rows.length; row++) {
      for (var column = 0; column < widget.rows[row].length; column++) {
        final oldValue =
            row < oldWidget.rows.length && column < oldWidget.rows[row].length
                ? oldWidget.rows[row][column]
                : null;
        final newValue = widget.rows[row][column];
        if (newValue == oldValue) continue;

        final key = _keyFor(row, column);
        final controller = _controllers[key];
        final focusNode = _focusNodes[key];
        if (controller != null && focusNode?.hasFocus != true) {
          controller.value = TextEditingValue(
            text: newValue,
            selection: TextSelection.collapsed(offset: newValue.length),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    if (_hasTableFocus) {
      final tableId = widget.tableId;
      final onFocusChanged = widget.onFocusChanged;
      scheduleMicrotask(() => onFocusChanged(tableId, false));
    }
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final focusNode in _focusNodes.values) {
      focusNode.dispose();
    }
    _horizontalScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark ? Colors.white70 : const Color(0xFF9AA0A6);
    final textColor = isDark ? Colors.white : AppColors.textPrimary;
    final activeColor = Theme.of(context).colorScheme.primary;
    return Focus(
      onFocusChange: _handleTableFocusChanged,
      onKeyEvent: _isolateTableKeyEvents,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availableWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            final isLandscape =
                MediaQuery.orientationOf(context) == Orientation.landscape;
            final columnCount = widget.rows.first.length;
            final minimumColumnWidth = isLandscape ? 150.0 : 120.0;
            final tableWidth = math.max(
              availableWidth,
              columnCount * minimumColumnWidth,
            );
            final table = SizedBox(
              width: tableWidth,
              child: Table(
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: TableBorder.all(color: borderColor, width: 1),
                children: List.generate(
                  widget.rows.length,
                  (rowIndex) => TableRow(
                    children: List.generate(
                      widget.rows[rowIndex].length,
                      (columnIndex) {
                        final key = _keyFor(rowIndex, columnIndex);
                        final value = widget.rows[rowIndex][columnIndex];
                        final controller = _controllers.putIfAbsent(
                          key,
                          () => TextEditingController(text: value),
                        );
                        final focusNode = _focusNodeFor(key);
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          constraints: const BoxConstraints(minHeight: 52),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: focusNode.hasFocus
                                ? activeColor.withValues(alpha: 0.08)
                                : Colors.transparent,
                            border: focusNode.hasFocus
                                ? Border.all(color: activeColor, width: 1.5)
                                : null,
                          ),
                          child: TextField(
                            controller: controller,
                            focusNode: focusNode,
                            minLines: 1,
                            maxLines: null,
                            cursorColor: activeColor,
                            scrollPadding:
                                const EdgeInsets.only(bottom: 120, top: 24),
                            style: TextStyle(color: textColor),
                            decoration: const InputDecoration(
                              filled: false,
                              isDense: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 8,
                              ),
                            ),
                            onTapOutside: (_) => focusNode.unfocus(),
                            onChanged: (text) => widget.onChanged(
                              widget.tableId,
                              rowIndex,
                              columnIndex,
                              text,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
            if (tableWidth <= availableWidth) return table;
            return Scrollbar(
              controller: _horizontalScrollController,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _horizontalScrollController,
                scrollDirection: Axis.horizontal,
                child: table,
              ),
            );
          },
        ),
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

class _LocalVideoEmbedBuilder extends quill.EmbedBuilder {
  const _LocalVideoEmbedBuilder();

  @override
  String get key => quill.BlockEmbed.videoType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final path = embedContext.node.value.data as String;
    final filename = File(path).uri.pathSegments.isEmpty
        ? 'Video'
        : File(path).uri.pathSegments.last;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Material(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => OpenFilex.open(path),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Icon(Icons.play_circle_outline, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    filename,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaExpandBar extends StatelessWidget {
  const _MediaExpandBar({
    required this.onPressed,
    required this.onDismissKeyboard,
    required this.isKeyboardVisible,
    required this.compact,
  });

  final VoidCallback onPressed;
  final VoidCallback onDismissKeyboard;
  final bool isKeyboardVisible;
  final bool compact;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Material(
          color: Colors.black,
          child: SizedBox(
            height: compact ? 48 : 60,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (isKeyboardVisible) ...[
                  IconButton(
                    tooltip: 'Hide keyboard',
                    icon: const Icon(Icons.keyboard_hide_outlined,
                        color: Colors.white),
                    onPressed: onDismissKeyboard,
                  ),
                  const SizedBox(width: 12),
                ],
                IconButton(
                  tooltip: 'Add image or video',
                  icon: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.image_outlined, color: Colors.white),
                      Icon(Icons.keyboard_arrow_up,
                          color: Colors.white, size: 18),
                    ],
                  ),
                  onPressed: onPressed,
                ),
              ],
            ),
          ),
        ),
      );
}
