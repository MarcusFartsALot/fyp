import 'dart:async';
import '../../../widgets/pages/document_workspace.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../data/page_model.dart';

import '../../../data/table_embed_model.dart';
import '../../../data/textdoc_attachment_embed.dart';
import '../../../data/textdoc_ocr_insert.dart';
import '../../../data/text_document_model.dart';
import '../../../providers/providers.dart';
import '../../../repositories/textdoc_repository.dart';
import '../../../services/textdoc_export_service.dart';
import '../../../widgets/pages/textdoc_chrome.dart';
import '../../../widgets/pages/textdoc_grid_editor.dart';
import '../../../widgets/notebook/notebook_audio_sheet.dart';
import '../../../widgets/notebook/notebook_tool_sheets.dart';
import '../../../services/ocr_text_service.dart';
import '../../../services/textdoc_attachment_storage.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/jm_surface_card.dart';

import '../../../widgets/pages/textdoc_attachment_menu.dart';

class _InitialTextDocContent {
  _InitialTextDocContent(TextDocument document)
    : delta = document.contentDelta,
      plainText = document.plainText;

  final List<dynamic>? delta;
  final String plainText;
}

class _TextDocSnapshot {
  const _TextDocSnapshot({
    required this.delta,
    required this.plainText,
    required this.title,
  });

  final List<dynamic> delta;
  final String plainText;

  final String title;
  String get cacheKey => 'textdoc:$title:${jsonEncode(delta)}';
}

class TextDocEditorScreen extends ConsumerStatefulWidget {
  const TextDocEditorScreen({super.key, required this.page});

  final NotePage page;

  @override
  ConsumerState<TextDocEditorScreen> createState() =>
      _TextDocEditorScreenState();
}

class _TextDocEditorScreenState extends ConsumerState<TextDocEditorScreen>
    with WidgetsBindingObserver {
  late quill.QuillController _controller;
  late NotePage _currentPage;
  late final TextDocRepository _repository;
  final FocusNode _editorFocusNode = FocusNode();
  final ScrollController _editorScrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();
  late final TextEditingController _titleController;
  final FocusNode _titleFocus = FocusNode();
  final ScrollController _quillScrollController = ScrollController();
  final _quillKey = GlobalKey<quill.EditorState>();
  final ValueNotifier<String?> _selectedGridId = ValueNotifier(null);
  Offset? _gridPointerDown;
  final TextDocAttachmentStorage _attachmentStorage =
      TextDocAttachmentStorage();
  final JMOcrTextService _ocrTextService = const GoogleMlKitOcrTextService();
  Timer? _debounce;
  Timer? _recentTableExitTimer;
  final Map<String, Timer> _tableFocusExitTimers = {};
  Future<void> _saveQueue = Future.value();
  String? _lastPersistedContent;
  String? _lastRequestedContent;
  final Map<String, List<List<String>>> _pendingTableRows = {};
  final Set<String> _focusedTableIds = {};
  String? _recentlyExitedTableId;
  Object? _saveError;
  bool _allowPop = false;
  bool _isExiting = false;
  bool _repairingTableIds = false;
  bool _tableRepairScheduled = false;
  bool _isHandlingAttachment = false;
  bool _loaded = false;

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
    WidgetsBinding.instance.addObserver(this);
    _currentPage = widget.page;
    _titleController = TextEditingController(text: widget.page.pageTitle ?? '');
    _repository = ref.read(textDocRepositoryProvider);
    _controller = quill.QuillController.basic();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_loaded ||
        (state != AppLifecycleState.inactive &&
            state != AppLifecycleState.paused &&
            state != AppLifecycleState.detached)) {
      return;
    }
    _debounce?.cancel();
    unawaited(
      _enqueueSave(_currentSnapshot).catchError((Object error) {
        _saveError = error;
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    if (_loaded) {
      unawaited(_enqueueSave(_currentSnapshot).catchError((Object _) {}));
    }
    _recentTableExitTimer?.cancel();
    for (final timer in _tableFocusExitTimers.values) {
      timer.cancel();
    }
    _tableFocusExitTimers.clear();
    _controller.dispose();
    _editorFocusNode.dispose();
    _editorScrollController.dispose();
    _titleController.dispose();
    _titleFocus.dispose();
    _quillScrollController.dispose();
    _selectedGridId.dispose();
    super.dispose();
  }

  quill.Document _documentFromInitialContent(_InitialTextDocContent content) {
    final delta = content.delta;
    if (delta != null) {
      try {
        return quill.Document.fromJson(normalizeJMTableDelta(delta));
      } catch (_) {
        return quill.Document()..insert(0, content.plainText);
      }
    }
    if (content.plainText.isEmpty) return quill.Document();
    return quill.Document()..insert(0, content.plainText);
  }

  _TextDocSnapshot get _currentSnapshot {
    // Cell edits live in their TextEditingControllers until focus leaves the
    // table. Overlay staged rows while autosaving so a focused cell is saved
    // without replacing (and rebuilding) the embed underneath its cursor.
    final operations = _controller.document
        .toDelta()
        .toJson()
        .map((rawOperation) {
          final operation = Map<String, dynamic>.from(rawOperation as Map);
          final insert = operation['insert'];
          final table = JMTableEmbedData.tryFromDeltaInsert(insert);
          if (table == null || insert is! Map) return operation;
          final stagedRows = _pendingTableRows[table.id];
          if (stagedRows == null) return operation;

          operation['insert'] = deltaInsertWithJMTableData(
            insert,
            table.copyWith(rows: stagedRows),
          );
          return operation;
        })
        .toList(growable: false);
    return _TextDocSnapshot(
      delta: operations,
      plainText: plainTextFromJMEditorDelta(operations),
      title: _titleController.text.trim(),
    );
  }

  void _onChanged() {
    if (!_loaded) return;
    _scheduleTableIdRepair();
    _scheduleSave();
    if (mounted) setState(() {});
  }

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(
        _saveCurrentContent().catchError((Object error) {
          _saveError = error;
          if (mounted) setState(() {});
        }),
      );
    });
  }

  Future<void> _saveCurrentContent() => _enqueueSave(_currentSnapshot);

  Future<void> _enqueueSave(_TextDocSnapshot snapshot) {
    final cacheKey = snapshot.cacheKey;
    if (!_loaded || cacheKey == _lastRequestedContent) {
      return _saveQueue;
    }
    // Compare against the most recently requested snapshot, rather than every
    // pending snapshot. This preserves an A -> B -> A edit sequence while
    // still deduplicating identical lifecycle/back-button saves.
    _lastRequestedContent = cacheKey;
    final queued = _saveQueue.catchError((Object _) {}).then<void>((_) async {
      try {
        await _persistSnapshot(snapshot);
        _lastPersistedContent = cacheKey;
        _saveError = null;
      } catch (error) {
        _saveError = error;
        if (_lastRequestedContent == cacheKey) {
          _lastRequestedContent = _lastPersistedContent;
        }
        rethrow;
      } finally {
        if (mounted) setState(() {});
      }
    });
    _saveQueue = queued;
    return queued;
  }

  Future<void> _persistSnapshot(_TextDocSnapshot snapshot) async {
    if ((_currentPage.pageTitle ?? '') != snapshot.title) {
      _currentPage = await _repository.editPage(
        _currentPage,
        pageTitle: snapshot.title,
      );
    }
    await _repository.updateTextDocument(
      pageId: widget.page.id,
      userId: widget.page.userId,
      contentDelta: snapshot.delta,
      plainText: snapshot.plainText,
    );
  }

  Future<void> _saveBeforeLeaving() async {
    if (!_loaded) return;
    _debounce?.cancel();
    _flushPendingTableEdits();
    _debounce?.cancel();
    final snapshot = _currentSnapshot;
    await _enqueueSave(snapshot);
    ref.invalidate(textDocumentProvider(widget.page.id));
  }

  Future<void> _exitEditor() async {
    final workspace = DocumentWorkspaceScope.maybeOf(context);
    if (workspace != null) {
      await workspace.goHome();
      return;
    }
    if (_isExiting) return;
    _isExiting = true;
    if (mounted) setState(() {});
    try {
      await _saveBeforeLeaving();
      if (!mounted) return;
      setState(() => _allowPop = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
    } catch (error) {
      _isExiting = false;
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save this document: $error')),
      );
    }
  }

  Future<void> _renamePage() async {
    final titleController = TextEditingController(text: _titleController.text);
    final title = await showDialog<String>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Rename page'),
            content: TextField(controller: titleController, autofocus: true),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed:
                    () => Navigator.pop(
                      dialogContext,
                      titleController.text.trim(),
                    ),
                child: const Text('Save'),
              ),
            ],
          ),
    );
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => titleController.dispose(),
    );
    if (title != null && mounted) {
      try {
        _titleController.text = title;
        _onChanged();
        await _saveCurrentContent();
      } catch (error) {
        _showEditorMessage('Could not rename this page: $error');
      }
    }
  }

  void _insertBlockEmbed(quill.BlockEmbed embed) {
    final selection = _controller.selection;
    final index =
        selection.isValid
            ? selection.start
            : math.max(0, _controller.document.length - 1);
    _controller.replaceText(
      index,
      selection.isValid ? selection.end - selection.start : 0,
      embed,
      TextSelection.collapsed(offset: index + 1),
    );
    _editorFocusNode.requestFocus();
  }

  Future<void> _runAttachmentTask(
    Future<void> Function() action, {
    required String failureMessage,
    bool includeErrorDetails = true,
  }) async {
    if (_isHandlingAttachment) return;
    setState(() => _isHandlingAttachment = true);
    try {
      await action();
    } on PlatformException catch (error) {
      final denied =
          error.code.toLowerCase().contains('denied') ||
          error.code.toLowerCase().contains('permission');
      _showEditorMessage(
        denied
            ? 'Permission is required to use this attachment option.'
            : includeErrorDetails
            ? '$failureMessage: ${error.message ?? error.code}'
            : failureMessage,
      );
    } catch (error) {
      _showEditorMessage(
        includeErrorDetails ? '$failureMessage: $error' : failureMessage,
      );
    } finally {
      if (mounted) setState(() => _isHandlingAttachment = false);
    }
  }

  Future<void> _persistAndInsertMedia({
    required String sourcePath,
    required bool isVideo,
  }) async {
    final file = await _attachmentStorage.persistPickedFile(
      pageId: widget.page.id,
      sourcePath: sourcePath,
    );
    _insertBlockEmbed(
      isVideo
          ? quill.BlockEmbed.video(file.path)
          : quill.BlockEmbed.image(file.path),
    );
  }

  Future<bool> _requestCameraPermission() async {
    final status = await Permission.camera.request();
    if (status.isGranted) return true;
    _showEditorMessage(
      status.isPermanentlyDenied
          ? 'Camera permission is disabled. Enable it in system settings to scan or capture media.'
          : 'Camera permission is required to scan or capture media.',
    );
    return false;
  }

  Future<void> _takePhotoOrVideo() async {
    final kind = await showModalBottomSheet<_CapturedMediaKind>(
      context: context,
      backgroundColor: Colors.transparent,
      builder:
          (sheetContext) => const _CompactChoiceSheet<_CapturedMediaKind>(
            title: 'Take Photo or Video',
            choices: [
              _SheetChoice(
                value: _CapturedMediaKind.photo,
                icon: Icons.photo_camera_outlined,
                label: 'Take Photo',
              ),
              _SheetChoice(
                value: _CapturedMediaKind.video,
                icon: Icons.videocam_outlined,
                label: 'Record Video',
              ),
            ],
          ),
    );
    if (kind == null || !mounted) return;

    await _runAttachmentTask(() async {
      if (!await _requestCameraPermission()) return;
      final picked = switch (kind) {
        _CapturedMediaKind.photo => await _imagePicker.pickImage(
          source: ImageSource.camera,
        ),
        _CapturedMediaKind.video => await _imagePicker.pickVideo(
          source: ImageSource.camera,
        ),
      };
      if (picked == null) return;
      await _persistAndInsertMedia(
        sourcePath: picked.path,
        isVideo: kind == _CapturedMediaKind.video,
      );
    }, failureMessage: 'Could not capture media');
  }

  Future<void> _choosePhotoOrVideo() async {
    await _runAttachmentTask(() async {
      final result = await FilePicker.platform.pickFiles(type: FileType.media);
      final path = result?.files.single.path;
      if (path == null) return;
      await _persistAndInsertMedia(
        sourcePath: path,
        isVideo: isVideoPath(path),
      );
    }, failureMessage: 'Could not attach the selected media');
  }

  Future<ImageSource?> _chooseOcrImageSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder:
          (sheetContext) => const _CompactChoiceSheet<ImageSource>(
            title: 'Scan Document Using OCR',
            choices: [
              _SheetChoice(
                value: ImageSource.camera,
                icon: Icons.document_scanner_outlined,
                label: 'Scan with Camera',
              ),
              _SheetChoice(
                value: ImageSource.gallery,
                icon: Icons.photo_library_outlined,
                label: 'Choose Existing Image',
              ),
            ],
          ),
    );
  }

  Future<void> _scanText({required bool documentMode}) async {
    final source =
        documentMode ? await _chooseOcrImageSource() : ImageSource.camera;
    if (source == null || !mounted) return;

    await _runAttachmentTask(
      () async {
        if (source == ImageSource.camera && !await _requestCameraPermission()) {
          return;
        }
        final image = await _imagePicker.pickImage(source: source);
        if (image == null) return;

        final text = await _ocrTextService.recognizeImage(image.path);
        if (text.trim().isEmpty) {
          _showEditorMessage(
            'No readable text detected in the selected image regions.',
          );
          return;
        }
        if (!mounted) return;
        final editedText = await showDialog<String>(
          context: context,
          builder:
              (dialogContext) => _OcrPreviewDialog(
                title: documentMode ? 'Scanned Document' : 'Scanned Text',
                imagePath: image.path,
                recognizedText: text,
              ),
        );
        if (editedText == null || editedText.trim().isEmpty) return;
        insertRecognizedText(_controller, editedText);
        _editorFocusNode.requestFocus();
        _showEditorMessage('Text successfully extracted from image.');
      },
      failureMessage:
          'Text recognition engine failed to load. Please try again.',
      includeErrorDetails: false,
    );
  }

  Future<void> _recordAudio() => _showAudio(startRecording: true);

  Future<void> _attachFile() async {
    await _runAttachmentTask(() async {
      final result = await FilePicker.platform.pickFiles(type: FileType.any);
      final picked = result?.files.single;
      final sourcePath = picked?.path;
      if (picked == null || sourcePath == null) return;
      final file = await _attachmentStorage.persistPickedFile(
        pageId: widget.page.id,
        sourcePath: sourcePath,
      );
      final attachment = await _attachmentStorage.describe(
        file: file,
        displayName: picked.name,
        kind: JMTextDocAttachmentKind.file,
      );
      insertJMTextDocAttachment(_controller, attachment);
      _editorFocusNode.requestFocus();
    }, failureMessage: 'Could not attach the selected file');
  }

  Future<void> _showMediaMenu() async {
    final action = await showModalBottomSheet<JMTextDocAttachmentAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (sheetContext) => AnimatedPadding(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              MediaQuery.viewInsetsOf(sheetContext).bottom + 16,
            ),
            child: JMTextDocAttachmentMenu(
              onSelected: (selected) => Navigator.pop(sheetContext, selected),
            ),
          ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case JMTextDocAttachmentAction.scanText:
        await _scanText(documentMode: false);
        break;
      case JMTextDocAttachmentAction.scanDocument:
        await _scanText(documentMode: true);
        break;
      case JMTextDocAttachmentAction.captureMedia:
        await _takePhotoOrVideo();
        break;
      case JMTextDocAttachmentAction.chooseMedia:
        await _choosePhotoOrVideo();
        break;
      case JMTextDocAttachmentAction.recordAudio:
        await _recordAudio();
        break;
      case JMTextDocAttachmentAction.attachFile:
        await _attachFile();
        break;
    }
  }

  Future<void> _insertTable() async {
    _flushPendingTableEdits();
    final table = JMTableEmbedData.empty(rowCount: 2, columnCount: 2);
    insertJMTable(_controller, table);
    _dismissKeyboard();
    _selectedGridId.value = table.id;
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
      if (mounted) setState(() {});
    }
  }

  void _setTableFocus(String tableId, bool hasFocus) {
    if (!mounted) return;
    _tableFocusExitTimers.remove(tableId)?.cancel();
    _recentTableExitTimer?.cancel();
    if (hasFocus) {
      final changed = _focusedTableIds.add(tableId);
      _recentlyExitedTableId = null;
      _controller.readOnly = true;
      if (changed) setState(() {});
      return;
    }

    // A cell-to-cell tap can briefly report that the table lost focus. Wait
    // one frame so that transition does not rebuild the embed or drop input.
    _tableFocusExitTimers[tableId] = Timer(
      const Duration(milliseconds: 40),
      () {
        _tableFocusExitTimers.remove(tableId);
        if (!mounted || !_focusedTableIds.remove(tableId)) return;
        _flushPendingTableEdits(tableId);
        _recentlyExitedTableId = tableId;
        _controller.readOnly = _focusedTableIds.isNotEmpty;
        _recentTableExitTimer = Timer(const Duration(milliseconds: 500), () {
          if (_recentlyExitedTableId == tableId) {
            _recentlyExitedTableId = null;
          }
        });
        setState(() {});
      },
    );
  }

  int? _tableOffset(String tableId) {
    var offset = 0;
    for (final rawOperation in _controller.document.toDelta().toJson()) {
      final operation = Map<String, dynamic>.from(rawOperation as Map);
      final insert = operation['insert'];
      if (JMTableEmbedData.tryFromDeltaInsert(insert)?.id == tableId) {
        return offset;
      }
      offset += insert is String ? insert.length : 1;
    }
    return null;
  }

  bool _handleEditorTapUp(
    TapUpDetails details,
    TextPosition Function(Offset offset) getPositionForOffset,
  ) {
    final tableId =
        _recentlyExitedTableId ??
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
    _tableFocusExitTimers.remove(tableId)?.cancel();
    _flushPendingTableEdits(tableId);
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
      final table = JMTableEmbedData.tryFromDeltaInsert(insert);
      if (table?.id == tableId) {
        return table!.rows.map(List<String>.from).toList();
      }
    }
    return null;
  }

  void _flushPendingTableEdits([String? onlyTableId]) {
    final pending = Map<String, List<List<String>>>.from(_pendingTableRows);
    for (final entry in pending.entries) {
      if (onlyTableId != null && entry.key != onlyTableId) continue;
      if (_replaceTableRows(entry.key, entry.value)) {
        _pendingTableRows.remove(entry.key);
      }
    }
  }

  bool _replaceTableRows(String tableId, List<List<String>> rows) {
    var offset = 0;
    for (final rawOperation in _controller.document.toDelta().toJson()) {
      final operation = Map<String, dynamic>.from(rawOperation as Map);
      final insert = operation['insert'];
      if (insert is String) {
        offset += insert.length;
        continue;
      }
      final table = JMTableEmbedData.tryFromDeltaInsert(insert);
      if (table?.id == tableId) {
        _controller.document.history.lastRecorded = 0;
        replaceJMTableAt(
          _controller,
          offset: offset,
          table: table!.copyWith(rows: rows),
        );
        _controller.document.history.lastRecorded = 0;
        return true;
      }
      offset += 1;
    }
    return false;
  }

  void _scheduleTableIdRepair() {
    if (_repairingTableIds || _tableRepairScheduled) return;
    _tableRepairScheduled = true;
    scheduleMicrotask(() {
      _tableRepairScheduled = false;
      if (!mounted || !_loaded || _repairingTableIds) return;
      _repairDuplicateTableIds();
    });
  }

  void _repairDuplicateTableIds() {
    _repairingTableIds = true;
    try {
      repairJMTableIdsInController(_controller);
    } finally {
      _repairingTableIds = false;
    }
  }

  Future<void> _prepareForHistoryCommand() async {
    if (_focusedTableIds.isNotEmpty) {
      for (final timer in _tableFocusExitTimers.values) {
        timer.cancel();
      }
      _tableFocusExitTimers.clear();
      final tableIds = List<String>.from(_focusedTableIds);
      FocusManager.instance.primaryFocus?.unfocus();
      for (final tableId in tableIds) {
        _flushPendingTableEdits(tableId);
      }
      _focusedTableIds.clear();
      _controller.readOnly = false;
      await Future<void>.delayed(Duration.zero);
      if (mounted) _editorFocusNode.requestFocus();
    }
  }

  Future<void> _undo() async {
    await _prepareForHistoryCommand();
    if (_controller.hasUndo) _controller.undo();
  }

  Future<void> _redo() async {
    await _prepareForHistoryCommand();
    if (_controller.hasRedo) _controller.redo();
  }

  void _showEditorMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Rect? _sharePositionOrigin() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _shareCurrentDocument() async {
    try {
      await TextDocExportService().share(
        title: _documentTitle,
        delta: _currentSnapshot.delta,
        sharePositionOrigin: _sharePositionOrigin(),
      );
    } catch (error) {
      _showEditorMessage('Could not share this document: $error');
    }
  }

  Future<void> _exportDocument() async {
    try {
      final path = await TextDocExportService().save(
        title: _documentTitle,
        delta: _currentSnapshot.delta,
      );
      if (path != null) _showEditorMessage('PDF exported.');
    } catch (error) {
      _showEditorMessage('Could not export this document: $error');
    }
  }

  String get _documentTitle =>
      _titleController.text.trim().isEmpty
          ? 'Untitled'
          : _titleController.text.trim();

  void _showFormat() {
    _dismissKeyboard();
    showNotebookSheet<void>(
      context,
      TextDocFormatSheet(controller: _controller, onColumns: _insertColumns),
    );
  }

  void _insertColumns() {
    final table = JMTableEmbedData.empty(
      rowCount: 1,
      columnCount: 3,
    ).copyWith(isColumns: true);
    insertJMTable(_controller, table);
    _dismissKeyboard();
    _selectedGridId.value = table.id;
  }

  void _showOutlines() {
    _dismissKeyboard();
    showNotebookSheet<void>(
      context,
      TextDocOutlineSheet(
        title: _documentTitle,
        entries: textDocOutline(_controller.document.toDelta().toJson()),
        onAudio: _showAudio,
        onJump: (offset) {
          if (offset < 0) {
            _editorScrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
            );
            _titleFocus.requestFocus();
          } else {
            _controller.updateSelection(
              TextSelection.collapsed(offset: offset),
              quill.ChangeSource.local,
            );
            _editorFocusNode.requestFocus();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final render = _quillKey.currentState?.renderEditor;
              if (render == null || !mounted) return;
              final caret = render.getLocalRectForCaret(
                TextPosition(offset: offset),
              );
              final box = _quillKey.currentContext?.findRenderObject();
              if (box is RenderBox && _editorScrollController.hasClients) {
                final target =
                    _editorScrollController.offset +
                    box.localToGlobal(caret.topLeft).dy -
                    MediaQuery.paddingOf(context).top -
                    120;
                _editorScrollController.animateTo(
                  target.clamp(
                    0,
                    _editorScrollController.position.maxScrollExtent,
                  ),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                );
              }
            });
          }
        },
      ),
    );
  }

  Future<void> _showAudio({bool startRecording = false}) async {
    _dismissKeyboard();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder:
          (context) => Theme(
            data: ThemeData.dark(useMaterial3: true),
            child: NotebookAudioSheet(
              notebookId: 'textdoc_${widget.page.id}',
              isTextDocument: true,
              startRecording: startRecording,
              initialTranscriptionLanguage: widget.page.language,
              onPagesPressed: _showOutlines,
            ),
          ),
    );
  }

  void _showShare() {
    _dismissKeyboard();
    showNotebookSheet<void>(
      context,
      TextDocShareSheet(
        onShare: _shareCurrentDocument,
        onExport: _exportDocument,
      ),
    );
  }

  void _updateGrid(JMTableEmbedData table) {
    _flushPendingTableEdits(table.id);
    final offset = _tableOffset(table.id);
    if (offset == null) return;
    // A structural command is its own undo step, even when tapped quickly
    // after committing a focused cell.
    _controller.document.history.lastRecorded = 0;
    replaceJMTableAt(_controller, offset: offset, table: table);
    _controller.document.history.lastRecorded = 0;
  }

  void _deleteGrid(String id) {
    _flushPendingTableEdits(id);
    final offset = _tableOffset(id);
    if (offset == null) return;
    _focusedTableIds.remove(id);
    _controller.readOnly = false;
    _controller.document.history.lastRecorded = 0;
    _controller.replaceText(
      offset,
      1,
      '',
      TextSelection.collapsed(offset: offset),
    );
    _controller.document.history.lastRecorded = 0;
    _selectedGridId.value = null;
  }

  Future<void> _showInsertMedia() async {
    _dismissKeyboard();
    final video = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder:
          (context) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(64, 8, 64, 20),
              child: Material(
                color: const Color(0xFF1C1D1F),
                borderRadius: BorderRadius.circular(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      leading: const Icon(
                        Icons.image_outlined,
                        color: Colors.white,
                      ),
                      title: const Text(
                        'Image',
                        style: TextStyle(color: Colors.white),
                      ),
                      onTap: () => Navigator.pop(context, false),
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.movie_outlined,
                        color: Colors.white,
                      ),
                      title: const Text(
                        'Video',
                        style: TextStyle(color: Colors.white),
                      ),
                      onTap: () => Navigator.pop(context, true),
                    ),
                  ],
                ),
              ),
            ),
          ),
    );
    if (video == null || !mounted) return;
    await _runAttachmentTask(() async {
      final result = await FilePicker.platform.pickFiles(
        type: video ? FileType.video : FileType.image,
      );
      final path = result?.files.single.path;
      if (path != null) {
        await _persistAndInsertMedia(sourcePath: path, isVideo: video);
      }
    }, failureMessage: 'Could not insert media');
  }

  void _indent(int change) {
    final current =
        _controller.getSelectionStyle().attributes['indent']?.value as int? ??
        0;
    final next = (current + change).clamp(0, 8);
    _controller.formatSelection(
      quill.Attribute.fromKeyValue('indent', next == 0 ? null : next),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspace = DocumentWorkspaceScope.maybeOf(context);
    workspace?.register(
      widget.page.id,
      () async {
        await _saveBeforeLeaving();
        _selectedGridId.value = null;
        if (mounted) {
          workspace.updateTitle(widget.page.id, _titleController.text.trim());
        }
        return true;
      },
      onMetadata: (page) {
        if (_titleController.text.trim() ==
            (_currentPage.pageTitle ?? '').trim()) {
          _titleController.text = page.pageTitle ?? '';
          _currentPage = page;
          if (mounted) setState(() {});
        }
      },
    );
    final contentAsync = ref
        .watch(textDocumentProvider(widget.page.id))
        .whenData(_InitialTextDocContent.new);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      canPop: DocumentWorkspaceScope.maybeOf(context) != null || _allowPop,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && DocumentWorkspaceScope.maybeOf(context) == null) {
          await _exitEditor();
        }
      },
      child: Scaffold(
        backgroundColor: dark ? const Color(0xFF090909) : Colors.white,
        body: Column(
          children: [
            TextDocNavigation(
              pageId: widget.page.id,
              title: _documentTitle,
              onBack: _exitEditor,
              onTitle: _renamePage,
              onOutlines: _showOutlines,
              onFormat: _showFormat,
              onTable: _insertTable,
              onAudio: _recordAudio,
              onShare: _showShare,
              enabled: _loaded && !_isExiting,
            ),
            if (_isHandlingAttachment)
              const LinearProgressIndicator(minHeight: 2),
            if (_saveError != null)
              TextButton(
                onPressed: _saveCurrentContent,
                child: const Text('Autosave failed · tap to retry'),
              ),
            Expanded(
              child: contentAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error:
                    (error, _) =>
                        Center(child: Text('Could not load page: $error')),
                data: (content) {
                  if (!_loaded) {
                    _controller.dispose();
                    _controller = quill.QuillController(
                      document: _documentFromInitialContent(content),
                      selection: const TextSelection.collapsed(offset: 0),
                    );
                    _loaded = true;
                    _lastPersistedContent = _currentSnapshot.cacheKey;
                    _lastRequestedContent = _lastPersistedContent;
                    _controller.addListener(_onChanged);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() {});
                    });
                  }
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final margin = (constraints.maxWidth * .12).clamp(
                        24.0,
                        80.0,
                      );
                      return NotificationListener<ScrollNotification>(
                        onNotification: (notification) {
                          if (notification is ScrollStartNotification &&
                              notification.dragDetails != null) {
                            _selectedGridId.value = null;
                          }
                          return _dismissKeyboardOnPullDown(notification);
                        },
                        child: SingleChildScrollView(
                          controller: _editorScrollController,
                          padding: EdgeInsets.fromLTRB(
                            margin,
                            keyboard ? 36 : 72,
                            margin,
                            100,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextField(
                                key: const ValueKey('textdoc_title'),
                                controller: _titleController,
                                focusNode: _titleFocus,
                                maxLines: null,
                                style: TextStyle(
                                  fontSize: 38,
                                  fontWeight: FontWeight.bold,
                                  color: dark ? Colors.white : Colors.black87,
                                ),
                                decoration: const InputDecoration(
                                  hintText: 'Untitled',
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                ),
                                onChanged: (_) => _onChanged(),
                                onTap: () => _selectedGridId.value = null,
                              ),
                              const SizedBox(height: 20),
                              quill.QuillEditor(
                                key: const ValueKey('textdoc_body'),
                                controller: _controller,
                                focusNode: _editorFocusNode,
                                scrollController: _quillScrollController,
                                config: quill.QuillEditorConfig(
                                  editorKey: _quillKey,
                                  placeholder: 'Type a paragraph',
                                  scrollable: false,
                                  minHeight: math.max(
                                    120,
                                    constraints.maxHeight - 230,
                                  ),
                                  textSelectionThemeData:
                                      const TextSelectionThemeData(
                                        cursorColor: textDocBlue,
                                        selectionColor: Color(0x55168FE5),
                                        selectionHandleColor: textDocBlue,
                                      ),
                                  showCursor: _focusedTableIds.isEmpty,
                                  onTapUp: (details, getPosition) {
                                    final gridPointer = _gridPointerDown;
                                    _gridPointerDown = null;
                                    if (gridPointer != null &&
                                        (gridPointer - details.globalPosition)
                                                .distance <
                                            24) {
                                      return true;
                                    }
                                    _selectedGridId.value = null;
                                    return _handleEditorTapUp(
                                      details,
                                      getPosition,
                                    );
                                  },
                                  padding: EdgeInsets.zero,
                                  embedBuilders: [
                                    const _LocalImageEmbedBuilder(),
                                    const _LocalVideoEmbedBuilder(),
                                    const _TextDocAttachmentEmbedBuilder(),
                                    _TableEmbedBuilder(
                                      onChanged: _stageTableCell,
                                      onFocusChanged: _setTableFocus,
                                      selectedId: _selectedGridId,
                                      onPointerDown:
                                          (position) =>
                                              _gridPointerDown = position,
                                      onSelect:
                                          (id) => _selectedGridId.value = id,
                                      onUpdate: _updateGrid,
                                      onDelete: _deleteGrid,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Material(
              color: dark ? const Color(0xFF171819) : const Color(0xFFF6F7FA),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: 48,
                  child:
                      keyboard
                          ? Row(
                            children: [
                              IconButton(
                                tooltip: 'Undo',
                                onPressed: _undo,
                                icon: const Icon(Icons.undo),
                              ),
                              IconButton(
                                tooltip: 'Redo',
                                onPressed: _redo,
                                icon: const Icon(Icons.redo),
                              ),
                              TextButton(
                                onPressed: _showFormat,
                                child: const Text('Aa'),
                              ),
                              IconButton(
                                tooltip: 'Indent',
                                onPressed: () => _indent(1),
                                icon: const Icon(Icons.format_indent_increase),
                              ),
                              IconButton(
                                tooltip: 'Outdent',
                                onPressed: () => _indent(-1),
                                icon: const Icon(Icons.format_indent_decrease),
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: 'Hide keyboard',
                                onPressed: _dismissKeyboard,
                                icon: const Icon(Icons.keyboard_hide),
                              ),
                            ],
                          )
                          : Center(
                            child: GestureDetector(
                              onLongPress: _showMediaMenu,
                              child: TextButton(
                                key: const ValueKey('textdoc_media'),
                                style: TextButton.styleFrom(
                                  foregroundColor:
                                      dark ? Colors.white : textDocNavy,
                                ),
                                onPressed: _loaded ? _showInsertMedia : null,
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.image_outlined),
                                    Icon(Icons.keyboard_arrow_up, size: 18),
                                  ],
                                ),
                              ),
                            ),
                          ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _CapturedMediaKind { photo, video }

class _SheetChoice<T> {
  const _SheetChoice({
    required this.value,
    required this.icon,
    required this.label,
  });

  final T value;
  final IconData icon;
  final String label;
}

class _CompactChoiceSheet<T> extends StatelessWidget {
  const _CompactChoiceSheet({required this.title, required this.choices});

  final String title;
  final List<_SheetChoice<T>> choices;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: JMSurfaceCard(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            for (final choice in choices)
              ListTile(
                leading: JMIconBadge(icon: choice.icon, size: 40, iconSize: 20),
                title: Text(choice.label),
                onTap: () => Navigator.pop(context, choice.value),
              ),
          ],
        ),
      ),
    ),
  );
}

class _OcrPreviewDialog extends StatefulWidget {
  const _OcrPreviewDialog({
    required this.title,
    required this.imagePath,
    required this.recognizedText,
  });

  final String title;
  final String imagePath;
  final String recognizedText;

  @override
  State<_OcrPreviewDialog> createState() => _OcrPreviewDialogState();
}

class _OcrPreviewDialogState extends State<_OcrPreviewDialog> {
  late final TextEditingController _textController = TextEditingController(
    text: widget.recognizedText,
  );

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            JMSurfaceCard(
              padding: EdgeInsets.zero,
              child: SizedBox(
                height: 150,
                width: double.infinity,
                child: Image.file(
                  File(widget.imagePath),
                  fit: BoxFit.cover,
                  errorBuilder:
                      (_, __, ___) => const Center(
                        child: Icon(Icons.image_not_supported_outlined),
                      ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Review the extracted text',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _textController,
              minLines: 5,
              maxLines: 10,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Recognized text'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: () => Navigator.pop(context, _textController.text),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Insert Text'),
      ),
    ],
  );
}

class _TableEmbedBuilder extends quill.EmbedBuilder {
  const _TableEmbedBuilder({
    required this.onChanged,
    required this.onFocusChanged,
    required this.selectedId,
    required this.onPointerDown,
    required this.onSelect,
    required this.onUpdate,
    required this.onDelete,
  });
  final void Function(String, int, int, String) onChanged;
  final void Function(String, bool) onFocusChanged;
  final ValueNotifier<String?> selectedId;
  final ValueChanged<Offset> onPointerDown;
  final ValueChanged<String> onSelect, onDelete;
  final ValueChanged<JMTableEmbedData> onUpdate;
  @override
  String get key => jmNotesTableEmbedType;
  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final table = JMTableEmbedData.tryFromData(
      jsonDecode(embedContext.node.value.data as String),
    );
    if (table == null) return const Text('This table could not be displayed.');
    return Listener(
      onPointerDown: (event) => onPointerDown(event.position),
      child: ValueListenableBuilder<String?>(
        valueListenable: selectedId,
        builder:
            (context, selected, _) => TextDocGridEditor(
              key: ValueKey(table.id),
              data: table,
              selected: selected == table.id,
              onSelect: () => onSelect(table.id),
              onDelete: () => onDelete(table.id),
              onUpdate: onUpdate,
              onCellChanged: (r, c, value) => onChanged(table.id, r, c, value),
              onFocusChanged: (focus) => onFocusChanged(table.id, focus),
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

class _TextDocAttachmentEmbedBuilder extends quill.EmbedBuilder {
  const _TextDocAttachmentEmbedBuilder();

  @override
  String get key => jmTextDocAttachmentEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final attachment = JMTextDocAttachmentData.tryFromData(
      embedContext.node.value.data,
    );
    if (attachment == null) {
      return const _UnavailableAttachmentCard(
        message: 'This attachment could not be displayed.',
      );
    }

    final available = File(attachment.path).existsSync();
    final isAudio = attachment.kind == JMTextDocAttachmentKind.audio;
    return JMSurfaceCard(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      color: AppColors.subtleSurfaceOf(context),
      onTap: available ? () => OpenFilex.open(attachment.path) : null,
      child: Row(
        children: [
          JMIconBadge(
            icon:
                isAudio
                    ? Icons.audio_file_outlined
                    : Icons.insert_drive_file_outlined,
            size: 42,
            iconSize: 21,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  attachment.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  available
                      ? _readableFileSize(attachment.sizeBytes)
                      : 'File unavailable on this device',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color:
                        available
                            ? AppColors.secondaryTextOf(context)
                            : Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            available ? Icons.open_in_new_rounded : Icons.error_outline_rounded,
            size: 20,
            color:
                available
                    ? AppColors.secondaryTextOf(context)
                    : Theme.of(context).colorScheme.error,
          ),
        ],
      ),
    );
  }
}

class _UnavailableAttachmentCard extends StatelessWidget {
  const _UnavailableAttachmentCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => JMSurfaceCard(
    margin: const EdgeInsets.symmetric(vertical: 8),
    color: Theme.of(context).colorScheme.errorContainer,
    child: Row(
      children: [
        Icon(
          Icons.error_outline_rounded,
          color: Theme.of(context).colorScheme.onErrorContainer,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
          ),
        ),
      ],
    ),
  );
}

String _readableFileSize(int sizeBytes) {
  if (sizeBytes < 1024) return '$sizeBytes B';
  final kilobytes = sizeBytes / 1024;
  if (kilobytes < 1024) return '${kilobytes.toStringAsFixed(1)} KB';
  final megabytes = kilobytes / 1024;
  return '${megabytes.toStringAsFixed(1)} MB';
}

class _LocalVideoEmbedBuilder extends quill.EmbedBuilder {
  const _LocalVideoEmbedBuilder();

  @override
  String get key => quill.BlockEmbed.videoType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final path = embedContext.node.value.data as String;
    final filename =
        File(path).uri.pathSegments.isEmpty
            ? 'Video'
            : File(path).uri.pathSegments.last;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Material(
        color: AppColors.subtleSurfaceOf(context),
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
