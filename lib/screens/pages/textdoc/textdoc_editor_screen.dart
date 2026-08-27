import 'dart:async';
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
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../../../data/page_model.dart';
import '../../../data/annotation_model.dart';
import '../../../data/table_embed_model.dart';
import '../../../data/textdoc_attachment_embed.dart';
import '../../../data/textdoc_ocr_insert.dart';
import '../../../data/text_document_model.dart';
import '../../../providers/providers.dart';
import '../../../repositories/textdoc_repository.dart';
import '../../../services/note_export_service.dart';
import '../../../services/ocr_text_service.dart';
import '../../../services/textdoc_attachment_storage.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/jm_surface_card.dart';
import '../../../widgets/pages/editor_chrome.dart';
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
  });

  final List<dynamic> delta;
  final String plainText;

  String get cacheKey => 'textdoc:${jsonEncode(delta)}';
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
  final AudioRecorder _audioRecorder = AudioRecorder();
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
  JMEditorToolbarMode _toolbarMode = JMEditorToolbarMode.primary;
  Object? _saveError;
  bool _allowPop = false;
  bool _isExiting = false;
  bool _repairingTableIds = false;
  bool _tableRepairScheduled = false;
  bool _isHandlingAttachment = false;
  bool _isRecordingAudio = false;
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
    unawaited(_disposeAudioRecorder());
    super.dispose();
  }

  Future<void> _disposeAudioRecorder() async {
    try {
      if (_isRecordingAudio) await _audioRecorder.cancel();
    } catch (_) {
      // The recorder may already have been released by the platform.
    }
    await _audioRecorder.dispose();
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
    final operations =
        _controller.document.toDelta().toJson().map((rawOperation) {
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
    }).toList(growable: false);
    return _TextDocSnapshot(
      delta: operations,
      plainText: plainTextFromJMEditorDelta(operations),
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
      unawaited(_saveCurrentContent().catchError((Object error) {
        _saveError = error;
        if (mounted) setState(() {});
      }));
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
    final queued = _saveQueue.catchError((Object _) {}).then<void>(
      (_) async {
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
      },
    );
    _saveQueue = queued;
    return queued;
  }

  Future<void> _persistSnapshot(_TextDocSnapshot snapshot) {
    return _repository.updateTextDocument(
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
    final titleController =
        TextEditingController(text: _currentPage.pageTitle ?? '');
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
    WidgetsBinding.instance
        .addPostFrameCallback((_) => titleController.dispose());
    if (title != null && mounted) {
      try {
        final updated =
            await _repository.editPage(_currentPage, pageTitle: title);
        if (mounted) setState(() => _currentPage = updated);
      } catch (error) {
        _showEditorMessage('Could not rename this page: $error');
      }
    }
  }

  void _insertBlockEmbed(quill.BlockEmbed embed) {
    final selection = _controller.selection;
    final index = selection.isValid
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
      final denied = error.code.toLowerCase().contains('denied') ||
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
      builder: (sheetContext) => const _CompactChoiceSheet<_CapturedMediaKind>(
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
        _CapturedMediaKind.photo =>
          await _imagePicker.pickImage(source: ImageSource.camera),
        _CapturedMediaKind.video =>
          await _imagePicker.pickVideo(source: ImageSource.camera),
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
      builder: (sheetContext) => const _CompactChoiceSheet<ImageSource>(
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

    await _runAttachmentTask(() async {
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
        builder: (dialogContext) => _OcrPreviewDialog(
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
        includeErrorDetails: false);
  }

  Future<void> _recordAudio() async {
    await _runAttachmentTask(() async {
      if (!await _audioRecorder.hasPermission()) {
        _showEditorMessage(
            'Microphone permission is required to record audio.');
        return;
      }
      var recorderActive = false;
      try {
        final outputPath =
            await _attachmentStorage.createRecordingPath(widget.page.id);
        await _audioRecorder.start(
          const RecordConfig(encoder: AudioEncoder.aacLc),
          path: outputPath,
        );
        recorderActive = true;
        _isRecordingAudio = true;
        if (mounted) setState(() {});
        if (!mounted) return;

        final keep = await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (dialogContext) => const _AudioRecordingDialog(),
            ) ??
            false;
        final String? recordedPath;
        if (keep) {
          recordedPath = await _audioRecorder.stop();
        } else {
          await _audioRecorder.cancel();
          recordedPath = null;
        }
        recorderActive = false;
        if (recordedPath == null) return;

        final file = File(recordedPath);
        if (!await file.exists()) {
          throw const FileSystemException(
            'The audio recording was not saved.',
          );
        }
        final attachment = await _attachmentStorage.describe(
          file: file,
          displayName: 'Audio recording${p.extension(file.path)}',
          kind: JMTextDocAttachmentKind.audio,
        );
        insertJMTextDocAttachment(_controller, attachment);
        _editorFocusNode.requestFocus();
      } finally {
        if (recorderActive) {
          try {
            await _audioRecorder.cancel();
          } catch (_) {
            // Preserve the original recording error.
          }
        }
        _isRecordingAudio = false;
        if (mounted) setState(() {});
      }
    }, failureMessage: 'Could not record audio');
  }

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
      builder: (sheetContext) => AnimatedPadding(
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
    final dimensions = await showDialog<({int rows, int columns})>(
      context: context,
      builder: (dialogContext) => const _TableSizeDialog(),
    );
    if (dimensions == null) return;

    final table = JMTableEmbedData.empty(
      rowCount: dimensions.rows,
      columnCount: dimensions.columns,
    );
    insertJMTable(_controller, table);
    _editorFocusNode.requestFocus();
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
    _tableFocusExitTimers[tableId] =
        Timer(const Duration(milliseconds: 40), () {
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
    });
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
        replaceJMTableAt(
          _controller,
          offset: offset,
          table: table!.copyWith(rows: rows),
        );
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

  PreferredSizeWidget _buildTextDocAppBar(bool keyboardVisible) {
    return JMEditorTopBar(
      onBack: _exitEditor,
      onUndo: _undo,
      onRedo: _redo,
      onShare: _shareCurrentDocument,
      onMenuSelected: _handleEditorMenu,
      canUndo: _loaded &&
          (_controller.hasUndo || _pendingTableRows.isNotEmpty) &&
          !_isExiting,
      canRedo: _loaded && _controller.hasRedo && !_isExiting,
      enabled: _loaded && !_isExiting,
      keyboardVisible: keyboardVisible,
      onDoneEditing: _dismissKeyboard,
    );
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

  bool _hasAttribute(quill.Attribute<dynamic> attribute) {
    final selected =
        _controller.getSelectionStyle().attributes[attribute.key]?.value;
    return selected == attribute.value;
  }

  void _toggleAttribute(quill.Attribute<dynamic> attribute) {
    final active = _hasAttribute(attribute);
    _controller.formatSelection(
      quill.Attribute.fromKeyValue(
        attribute.key,
        active ? null : attribute.value,
      ),
    );
    _editorFocusNode.requestFocus();
    setState(() {});
  }

  void _setToolbarMode(JMEditorToolbarMode mode) {
    setState(() => _toolbarMode = mode);
    if (_focusedTableIds.isEmpty) _editorFocusNode.requestFocus();
  }

  Future<void> _showLinkDialog() async {
    if (!_controller.selection.isValid || _controller.selection.isCollapsed) {
      _showEditorMessage('Select text before adding a link.');
      return;
    }
    final linkController = TextEditingController(text: 'https://');
    final link = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add link'),
        content: TextField(
          controller: linkController,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'URL'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, linkController.text.trim()),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    linkController.dispose();
    if (link == null || link.isEmpty) return;
    _controller.formatSelection(
      quill.Attribute.fromKeyValue(quill.Attribute.link.key, link),
    );
    _editorFocusNode.requestFocus();
  }

  List<JMEditorToolbarAction> _toolbarActions(
    List<Annotation> annotations,
  ) {
    switch (_toolbarMode) {
      case JMEditorToolbarMode.primary:
        return [
          JMEditorToolbarAction(
            icon: Icons.text_format_rounded,
            tooltip: 'Formatting',
            semanticKey: const ValueKey('editor_format_tab'),
            onPressed: () => _setToolbarMode(JMEditorToolbarMode.formatting),
          ),
          JMEditorToolbarAction(
            icon: Icons.checklist_rounded,
            tooltip: 'Lists',
            semanticKey: const ValueKey('editor_lists_tab'),
            onPressed: () => _setToolbarMode(JMEditorToolbarMode.lists),
          ),
          JMEditorToolbarAction(
            icon: Icons.table_chart_outlined,
            tooltip: 'Insert table',
            semanticKey: const ValueKey('editor_table'),
            onPressed: _insertTable,
          ),
          JMEditorToolbarAction(
            icon: Icons.attach_file_rounded,
            tooltip: 'Attach media',
            semanticKey: const ValueKey('editor_attachment'),
            onPressed: _showMediaMenu,
          ),
          JMEditorToolbarAction(
            icon: Icons.edit_note_rounded,
            tooltip: 'Annotations (${annotations.length})',
            semanticKey: const ValueKey('editor_annotations_tab'),
            onPressed: () => _setToolbarMode(JMEditorToolbarMode.annotations),
          ),
        ];
      case JMEditorToolbarMode.formatting:
        return [
          _toolbarBackAction(),
          _formatAction(Icons.format_bold, 'Bold', quill.Attribute.bold),
          _formatAction(Icons.format_italic, 'Italic', quill.Attribute.italic),
          _formatAction(
            Icons.format_underline,
            'Underline',
            quill.Attribute.underline,
          ),
          _formatAction(
            Icons.format_strikethrough,
            'Strikethrough',
            quill.Attribute.strikeThrough,
          ),
          JMEditorToolbarAction(
            icon: Icons.link_rounded,
            tooltip: 'Link',
            onPressed: _showLinkDialog,
          ),
          JMEditorToolbarAction(
            icon: Icons.format_color_fill_rounded,
            tooltip: 'Highlight annotation',
            onPressed: () => _setToolbarMode(JMEditorToolbarMode.annotations),
          ),
        ];
      case JMEditorToolbarMode.lists:
        return [
          _toolbarBackAction(),
          JMEditorToolbarAction(
            icon: Icons.format_indent_decrease_rounded,
            tooltip: 'Decrease indent',
            onPressed: () {
              _controller.indentSelection(false);
              _editorFocusNode.requestFocus();
            },
          ),
          JMEditorToolbarAction(
            icon: Icons.format_indent_increase_rounded,
            tooltip: 'Increase indent',
            onPressed: () {
              _controller.indentSelection(true);
              _editorFocusNode.requestFocus();
            },
          ),
          _formatAction(
            Icons.format_list_bulleted_rounded,
            'Bulleted list',
            quill.Attribute.ul,
          ),
          _formatAction(
            Icons.format_list_numbered_rounded,
            'Numbered list',
            quill.Attribute.ol,
          ),
          _formatAction(
            Icons.checklist_rounded,
            'Checklist',
            quill.Attribute.unchecked,
          ),
          _formatAction(
            Icons.format_align_left_rounded,
            'Align left',
            quill.Attribute.leftAlignment,
          ),
        ];
      case JMEditorToolbarMode.annotations:
        return [
          _toolbarBackAction(),
          ..._highlightColors.map(
            (color) => JMEditorToolbarAction(
              icon: Icons.circle,
              iconColor: color,
              tooltip: 'Highlight selection',
              onPressed: () => _setHighlight(color),
            ),
          ),
          JMEditorToolbarAction(
            icon: Icons.add_comment_outlined,
            tooltip: 'Add comment',
            onPressed: _addComment,
          ),
          JMEditorToolbarAction(
            icon: Icons.bookmark_add_outlined,
            tooltip: 'Bookmark page',
            onPressed: () => _bookmarkPage(annotations),
          ),
          JMEditorToolbarAction(
            icon: Icons.view_list_outlined,
            tooltip: 'View annotations',
            onPressed: () => _showAnnotations(annotations),
          ),
        ];
    }
  }

  static const _highlightColors = [
    Color(0xFFFFF176),
    Color(0xFFA5D6A7),
    Color(0xFF81D4FA),
    Color(0xFFF8BBD0),
  ];

  JMEditorToolbarAction _toolbarBackAction() => JMEditorToolbarAction(
        icon: Icons.arrow_back_rounded,
        tooltip: 'Main toolbar',
        onPressed: () => _setToolbarMode(JMEditorToolbarMode.primary),
      );

  JMEditorToolbarAction _formatAction(
    IconData icon,
    String tooltip,
    quill.Attribute<dynamic> attribute,
  ) =>
      JMEditorToolbarAction(
        icon: icon,
        tooltip: tooltip,
        selected: _hasAttribute(attribute),
        onPressed: () => _toggleAttribute(attribute),
      );

  Future<void> _addComment() async {
    final commentController = TextEditingController();
    final comment = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add annotation comment'),
        content: TextField(
          controller: commentController,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Write a comment...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              commentController.text.trim(),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    commentController.dispose();
    if (comment == null || comment.isEmpty) return;
    final selection = _controller.selection;
    final operations = _currentSnapshot.delta;
    final range = selection.isValid && !selection.isCollapsed
        ? projectedJMTextRange(
            operations,
            start: selection.start,
            end: selection.end,
          )
        : null;
    await ref.read(annotationRepositoryProvider).createAnnotation(
          userId: widget.page.userId,
          pageId: widget.page.id,
          annotationType: AnnotationType.comment,
          content: comment,
          targetRange:
              range == null ? null : {'start': range.start, 'end': range.end},
        );
    _showEditorMessage('Comment annotation saved.');
  }

  Future<void> _bookmarkPage(List<Annotation> annotations) async {
    if (annotations.any(
      (annotation) => annotation.annotationType == AnnotationType.bookmark,
    )) {
      _showEditorMessage('This page is already bookmarked.');
      return;
    }
    await ref.read(annotationRepositoryProvider).createAnnotation(
          userId: widget.page.userId,
          pageId: widget.page.id,
          annotationType: AnnotationType.bookmark,
          content: _currentPage.displayTitle,
        );
    _showEditorMessage('Page bookmark added.');
  }

  Future<void> _showAnnotations(List<Annotation> annotations) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: annotations.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(28),
                child: Text('No annotations on this page yet.'),
              )
            : ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                itemCount: annotations.length,
                separatorBuilder: (_, __) => const Divider(),
                itemBuilder: (context, index) {
                  final annotation = annotations[index];
                  return ListTile(
                    leading: Icon(
                      annotation.annotationType == AnnotationType.highlight
                          ? Icons.format_color_fill_rounded
                          : annotation.annotationType == AnnotationType.bookmark
                              ? Icons.bookmark_outline
                              : Icons.comment_outlined,
                    ),
                    title: Text(
                      annotation.content?.trim().isNotEmpty == true
                          ? annotation.content!
                          : annotation.annotationType,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete annotation',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await ref
                            .read(annotationRepositoryProvider)
                            .deleteAnnotation(annotation);
                        if (sheetContext.mounted) {
                          Navigator.pop(sheetContext);
                        }
                      },
                    ),
                  );
                },
              ),
      ),
    );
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
    final snapshot = _currentSnapshot;
    try {
      await const NoteExportService().sharePlainText(
        title: _currentPage.displayTitle,
        plainText: snapshot.plainText,
        sharePositionOrigin: _sharePositionOrigin(),
      );
    } catch (error) {
      _showEditorMessage('Could not share this document: $error');
    }
  }

  Future<void> _handleEditorMenu(JMEditorMenuAction action) async {
    switch (action) {
      case JMEditorMenuAction.rename:
        await _renamePage();
        return;
      case JMEditorMenuAction.exportPdf:
        await _exportDocument(NoteExportFormat.pdf);
        return;
      case JMEditorMenuAction.exportText:
        await _exportDocument(NoteExportFormat.txt);
        return;
    }
  }

  Future<void> _exportDocument(NoteExportFormat format) async {
    final snapshot = _currentSnapshot;
    try {
      final file = await const NoteExportService().exportFile(
        title: _currentPage.displayTitle,
        plainText: snapshot.plainText,
        format: format,
      );
      _showEditorMessage('Exported to ${file.path}');
    } catch (error) {
      _showEditorMessage('Could not export this document: $error');
    }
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

    final snapshot = _currentSnapshot;
    final plainText = snapshot.plainText;
    final projectedRange = projectedJMTextRange(
      snapshot.delta,
      start: selection.start,
      end: selection.end,
    );
    final start = projectedRange.start.clamp(0, plainText.length);
    final end = projectedRange.end.clamp(start, plainText.length);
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
    final AsyncValue<_InitialTextDocContent> contentAsync = ref
        .watch(textDocumentProvider(widget.page.id))
        .whenData(_InitialTextDocContent.new);
    final annotations =
        ref.watch(annotationsForPageProvider(widget.page.id)).maybeWhen(
              data: (items) => items,
              orElse: () => const <Annotation>[],
            );
    final mediaQuery = MediaQuery.of(context);
    final isLandscape = mediaQuery.orientation == Orientation.landscape;
    final isKeyboardVisible = mediaQuery.viewInsets.bottom > 0;
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _exitEditor();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: _buildTextDocAppBar(isKeyboardVisible),
        body: Column(
          children: [
            Expanded(
              child: contentAsync.when(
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
                    _loaded = true;
                    _lastPersistedContent = _currentSnapshot.cacheKey;
                    _lastRequestedContent = _lastPersistedContent;
                    _controller.addListener(_onChanged);
                  }
                  return ColoredBox(
                    color: AppColors.surfaceOf(context),
                    child: Column(
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            isLandscape ? 24 : 20,
                            isLandscape ? 8 : 12,
                            isLandscape ? 24 : 20,
                            0,
                          ),
                          child: Column(
                            children: [
                              JMEditorTitle(
                                title: _currentPage.displayTitle,
                                onTap: _renamePage,
                              ),
                              if (_saveError != null)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Autosave failed — tap Back to retry.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: AppColors.error),
                                  ),
                                ),
                              if (_isHandlingAttachment)
                                const Padding(
                                  padding: EdgeInsets.only(top: 8),
                                  child: LinearProgressIndicator(
                                    minHeight: 2,
                                    borderRadius:
                                        BorderRadius.all(Radius.circular(2)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Divider(
                          height: 1,
                          color: AppColors.borderOf(context),
                        ),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: isLandscape ? 32 : 24,
                            ),
                            child: NotificationListener<ScrollNotification>(
                              onNotification: _dismissKeyboardOnPullDown,
                              child: quill.QuillEditor.basic(
                                controller: _controller,
                                focusNode: _editorFocusNode,
                                scrollController: _editorScrollController,
                                config: quill.QuillEditorConfig(
                                  placeholder: 'Start writing your document...',
                                  expands: true,
                                  showCursor: _focusedTableIds.isEmpty,
                                  onTapUp: _handleEditorTapUp,
                                  padding:
                                      const EdgeInsets.fromLTRB(0, 16, 0, 24),
                                  embedBuilders: [
                                    const _LocalImageEmbedBuilder(),
                                    const _LocalVideoEmbedBuilder(),
                                    const _TextDocAttachmentEmbedBuilder(),
                                    _TableEmbedBuilder(
                                      onChanged: _stageTableCell,
                                      onFocusChanged: _setTableFocus,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            JMEditorKeyboardToolbar(
              mode: _toolbarMode,
              actions: _toolbarActions(annotations),
              keyboardVisible: isKeyboardVisible,
              enabled: _loaded &&
                  !_isExiting &&
                  !_isHandlingAttachment &&
                  !_isRecordingAudio,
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
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
                for (final choice in choices)
                  ListTile(
                    leading: JMIconBadge(
                      icon: choice.icon,
                      size: 40,
                      iconSize: 20,
                    ),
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
  late final TextEditingController _textController =
      TextEditingController(text: widget.recognizedText);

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
                      errorBuilder: (_, __, ___) => const Center(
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
                  decoration: const InputDecoration(
                    hintText: 'Recognized text',
                  ),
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

class _AudioRecordingDialog extends StatefulWidget {
  const _AudioRecordingDialog();

  @override
  State<_AudioRecordingDialog> createState() => _AudioRecordingDialogState();
}

class _AudioRecordingDialogState extends State<_AudioRecordingDialog> {
  late final Timer _timer;
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  String get _elapsedLabel {
    final minutes = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Recording Audio'),
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const JMIconBadge(
                icon: Icons.mic_rounded,
                color: AppColors.error,
              ),
              const SizedBox(width: 16),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _elapsedLabel,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    'Microphone is active',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.secondaryTextOf(context),
                        ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.stop_rounded),
              label: const Text('Stop & Attach'),
            ),
          ],
        ),
      );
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
    required this.onFocusChanged,
  });

  final void Function(String tableId, int row, int column, String value)
      onChanged;
  final void Function(String tableId, bool hasFocus) onFocusChanged;

  @override
  String get key => jmNotesTableEmbedType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    try {
      final rawData = embedContext.node.value.data as String;
      final table = JMTableEmbedData.tryFromData(jsonDecode(rawData));
      if (table == null) throw const FormatException('Invalid table data.');

      return _InlineTableEditor(
        key: ValueKey(table.id),
        tableId: table.id,
        rows: table.rows,
        onChanged: onChanged,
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
    required this.onFocusChanged,
  });

  final String tableId;
  final List<List<String>> rows;
  final void Function(String tableId, int row, int column, String value)
      onChanged;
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
    final borderColor = AppColors.borderOf(context);
    final textColor = Theme.of(context).colorScheme.onSurface;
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
            final table = ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.control),
              child: SizedBox(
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
            icon: isAudio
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
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  available
                      ? _readableFileSize(attachment.sizeBytes)
                      : 'File unavailable on this device',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: available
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
            color: available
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
    final filename = File(path).uri.pathSegments.isEmpty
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
