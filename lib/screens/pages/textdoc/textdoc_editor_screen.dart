import '../../../widgets/common/jm_bottom_sheet.dart';
import '../../../widgets/pages/glasses_recording_host.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../data/page_model.dart';

import '../../../data/table_embed_model.dart';
import '../../../data/textdoc_attachment_embed.dart';
import '../../../data/structured_ocr.dart';
import '../../../providers/ocr_provider.dart';
import '../../../providers/ai_notes_provider.dart';
import '../../../data/ai_notes.dart';
import '../../../data/text_document_model.dart';
import '../../../data/notebook_audio_recording.dart';
import '../../../providers/providers.dart';
import '../../../repositories/textdoc_repository.dart';
import '../../../search/search_controller.dart';
import '../../../search/search_models.dart';
import '../../../services/textdoc_export_service.dart';
import '../../../widgets/pages/textdoc_chrome.dart';
import '../../../widgets/pages/textdoc_grid_editor.dart';
import '../../../widgets/notebook/notebook_audio_sheet.dart';
import '../../../widgets/notebook/notebook_tool_sheets.dart';
import '../../../services/textdoc_attachment_storage.dart';
import '../../../services/document_media.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/textdoc_theme.dart';
import '../../../data/textdoc_content.dart';
import '../../../providers/library_preview_provider.dart';
import '../../../widgets/common/jm_surface_card.dart';

import '../../../widgets/pages/textdoc_attachment_menu.dart';
import '../../../widgets/pages/document_workspace.dart';
import '../../../widgets/search/search_match_widgets.dart';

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
  late final SearchHighlightEditingController _titleController;
  final FocusNode _titleFocus = FocusNode();
  final ScrollController _quillScrollController = ScrollController();
  final _quillKey = GlobalKey<quill.EditorState>();
  final ValueNotifier<String?> _selectedGridId = ValueNotifier(null);
  Offset? _gridPointerDown;
  final TextDocAttachmentStorage _attachmentStorage =
      TextDocAttachmentStorage();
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
  bool _aiBusy = false;
  final Set<String> _insertedAiJobs = {};
  SearchDestination? _scheduledSearch;
  TextRange? _searchTextRange;
  int? _searchEmbedOffset;
  SearchDestination? _searchHighlight;
  StreamSubscription<quill.DocChange>? _searchDocumentChanges;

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
    _titleController = SearchHighlightEditingController(
      text: widget.page.pageTitle ?? '',
    );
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
    _searchDocumentChanges?.cancel();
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
    return decodeTextDocContent(content.delta, content.plainText);
  }

  void _scheduleSearchDestination(SearchDestination? destination) {
    if (destination == null ||
        destination.documentId != widget.page.id ||
        identical(destination, _scheduledSearch)) {
      return;
    }
    _scheduledSearch = destination;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(ref.read(searchDestinationProvider), destination)) {
        return;
      }
      ref.read(searchDestinationProvider.notifier).state = null;
      _showSearchMatch(destination);
    });
  }

  void _showSearchMatch(SearchDestination destination) {
    final pattern = searchPattern(destination.query);
    final text = StringBuffer();
    int? embedOffset;
    var imageIndex = 0;
    var tableIndex = 0;
    if (destination.query.isNotEmpty && !destination.title) {
      for (final op in _controller.document.toDelta().toList()) {
        final insert = op.data;
        if (insert is String) {
          text.write(insert);
          continue;
        }
        if (embedOffset == null && insert is Map) {
          final table = JMTableEmbedData.tryFromDeltaInsert(insert);
          final isImage = insert['image'] is String;
          final imageMatches =
              isImage &&
              destination.imagePath == insert['image'] &&
              (destination.imageIndex == null ||
                  destination.imageIndex == imageIndex);
          final tableMatches =
              table != null &&
              destination.imagePath == null &&
              (destination.tableIndex == null ||
                  destination.tableIndex == tableIndex) &&
              pattern.hasMatch(
                table.rows.map((row) => row.join(' ')).join('\n'),
              );
          if (imageMatches || tableMatches) {
            embedOffset = text.length;
          }
          if (isImage) imageIndex++;
          if (table != null) tableIndex++;
        }
        text.write('\uFFFC');
      }
    }
    final match =
        destination.title ||
                destination.query.isEmpty ||
                destination.imagePath != null ||
                destination.tableIndex != null
            ? null
            : pattern
                .allMatches(text.toString())
                .skip(destination.occurrenceIndex)
                .firstOrNull;
    _titleController.searchQuery = destination.title ? destination.query : '';
    setState(() {
      _searchHighlight = destination;
      _searchTextRange =
          match == null ? null : TextRange(start: match.start, end: match.end);
      _searchEmbedOffset = match == null ? embedOffset : null;
    });
    final offset = match?.start ?? embedOffset;
    if (destination.title) {
      if (_editorScrollController.hasClients) _editorScrollController.jumpTo(0);
    } else if (offset != null) {
      final editor = _quillKey.currentState?.renderEditor;
      if (editor != null && editor.hasSize) {
        final target = editor.getLocalRectForCaret(
          TextPosition(offset: offset),
        );
        editor.showOnScreen(
          rect: target.inflate(24),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  void _clearSearchMatch() {
    if (_searchHighlight == null) return;
    _titleController.searchQuery = '';
    setState(() {
      _searchHighlight = null;
      _searchTextRange = null;
      _searchEmbedOffset = null;
    });
  }

  InlineSpan _searchTextSpan(
    BuildContext context,
    quill.Node node,
    int nodeOffset,
    String text,
    TextStyle? style,
    GestureRecognizer? recognizer,
  ) {
    final range = _searchTextRange;
    if (range != null) {
      final start = node.documentOffset + nodeOffset;
      final from = math.max(0, range.start - start);
      final to = math.min(text.length, range.end - start);
      if (from < to) {
        TextSpan span(String value, TextStyle? spanStyle) => TextSpan(
          text: value,
          style: spanStyle,
          recognizer: recognizer,
          mouseCursor: recognizer != null ? SystemMouseCursors.click : null,
        );
        return TextSpan(
          style: style,
          children: [
            span(text.substring(0, from), null),
            span(text.substring(from, to), searchHighlightTextStyle),
            span(text.substring(to), null),
          ],
        );
      }
    }
    return quill.defaultSpanBuilder(
      context,
      node,
      nodeOffset,
      text,
      style,
      recognizer,
    );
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

  Future<void> _saveCurrentContent({AiNotesResult? aiResult}) =>
      _enqueueSave(_currentSnapshot, aiResult: aiResult);

  Future<void> _enqueueSave(
    _TextDocSnapshot snapshot, {
    AiNotesResult? aiResult,
  }) {
    final cacheKey = snapshot.cacheKey;
    if (!_loaded || (cacheKey == _lastRequestedContent && aiResult == null)) {
      return _saveQueue;
    }
    // Compare against the most recently requested snapshot, rather than every
    // pending snapshot. This preserves an A -> B -> A edit sequence while
    // still deduplicating identical lifecycle/back-button saves.
    _lastRequestedContent = cacheKey;
    final queued = _saveQueue.catchError((Object _) {}).then<void>((_) async {
      try {
        await _persistSnapshot(snapshot, aiResult: aiResult);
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

  Future<void> _persistSnapshot(
    _TextDocSnapshot snapshot, {
    AiNotesResult? aiResult,
  }) async {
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
      aiResult: aiResult,
    );
    // Home can stay mounted behind the workspace; its autoDispose cache may
    // otherwise survive content-only edits with unchanged page metadata.
    if (!mounted) return;
    ref.invalidate(
      libraryPreviewProvider((
        userId: widget.page.userId,
        pageId: widget.page.id,
        type: widget.page.pageType,
        updatedAt: _currentPage.updatedAt,
      )),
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
    final lastOffset = math.max(0, _controller.document.length - 1);
    final index =
        selection.isValid ? math.min(selection.start, lastOffset) : lastOffset;
    final end = selection.isValid ? math.min(selection.end, lastOffset) : index;
    _controller.replaceText(
      index,
      end - index,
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
            ? 'Permission is required to use this attachment option'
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
    if (!mounted || _isExiting || !_loaded) return;
    if (!isVideo) {
      try {
        await checkDocumentImage(sourcePath);
      } catch (_) {
        _showEditorMessage('Could not read this image. Try another photo.');
        return;
      }
    }
    if (!mounted || _isExiting) return;
    final file = await _attachmentStorage.persistPickedFile(
      pageId: widget.page.id,
      sourcePath: sourcePath,
    );
    if (!mounted || _isExiting) {
      await file.delete();
      return;
    }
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
          ? 'Camera permission is disabled; enable it in system settings to scan or capture media'
          : 'Camera permission is required to scan or capture media',
    );
    return false;
  }

  Future<void> _takePhotoOrVideo() async {
    final kind = await showJMBottomSheet<_CapturedMediaKind>(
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

  Future<void> _scanText({required bool documentMode}) async {
    await _runAttachmentTask(
      () async {
        final reviewed = await ref
            .read(imageToTextFlowProvider)
            .run(context, source: documentMode ? null : ImageSource.camera);
        if (!mounted || reviewed == null) return;
        final added = appendRecognizedDocument(
          _controller,
          quill.Document.fromJson(reviewed),
        );
        if (!added) {
          _showEditorMessage(
            'No text was added because the reviewed text is empty',
          );
          return;
        }
        _editorFocusNode.unfocus();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _editorScrollController.hasClients) {
            _editorScrollController.animateTo(
              _editorScrollController.position.maxScrollExtent,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            );
          }
        });
        _showEditorMessage('Extracted text added below your existing content');
      },
      failureMessage:
          'Could not read this image; try a clearer photo or another image',
      includeErrorDetails: false,
    );
  }

  Future<void> _recordAudio() => _showAudio(startRecording: true);

  Future<void> _showAiNotes() async {
    if (_aiBusy || !_loaded || _isHandlingAttachment) return;
    _dismissKeyboard();
    setState(() => _aiBusy = true);
    try {
      await ref
          .read(aiNotesFlowProvider)
          .run(
            context,
            documentId: widget.page.id,
            isTextDocument: true,
            userId: widget.page.userId,
            title: _documentTitle,
            onSave: (_, result) async {
              if (!mounted ||
                  ref.read(currentUserProvider)?.id != widget.page.userId ||
                  result.documentId != widget.page.id) {
                throw const AiNotesException(
                  'This document or account is no longer open',
                );
              }
              if (!_insertedAiJobs.contains(result.jobId)) {
                final previousIgnoreFocus = _controller.ignoreFocusOnTextChange;
                _controller.ignoreFocusOnTextChange = true;
                final bool added;
                try {
                  added = appendRecognizedDocument(
                    _controller,
                    quill.Document.fromJson(result.delta),
                  );
                } finally {
                  _controller.ignoreFocusOnTextChange = previousIgnoreFocus;
                }
                if (!added) {
                  throw const AiNotesException(
                    'The AI returned no notes to add',
                  );
                }
                _insertedAiJobs.add(result.jobId);
              }
              _debounce?.cancel();
              await _saveCurrentContent(aiResult: result);
              if (result.sources.isNotEmpty) {
                unawaited(
                  ref
                      .read(syncCoordinatorProvider)
                      .synchronizeNow(widget.page.userId, manual: false),
                );
              }
              if (mounted && _editorScrollController.hasClients) {
                unawaited(
                  _editorScrollController.animateTo(
                    _editorScrollController.position.maxScrollExtent,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  ),
                );
              }
            },
          );
    } catch (error) {
      if (mounted) {
        _showEditorMessage(
          error is AiNotesException
              ? error.message
              : 'Could not open AI study notes',
        );
      }
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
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
    final action = await showJMBottomSheet<JMTextDocAttachmentAction>(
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
    final title = _documentTitle;
    try {
      await TextDocExportService().share(
        title: title,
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
      if (path != null) {
        _showEditorMessage('PDF saved');
      }
    } catch (_) {
      _showEditorMessage('Could not save the PDF. Please try again.');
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
    await GlassesRecordingHost.openAudioPanel(context, (connection) async {
      if (!mounted) return;
      await showJMBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder:
            (context) => Theme(
              data: Theme.of(context),
              child: NotebookAudioSheet(
                notebookId: documentAudioId(
                  widget.page.id,
                  isTextDocument: true,
                ),
                isTextDocument: true,
                startRecording: startRecording,
                connection: connection,
              ),
            ),
      );
    });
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
    final video = await showJMBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder:
          (_) => const _CompactChoiceSheet<bool>(
            title: 'Insert media',
            choices: [
              _SheetChoice(
                value: false,
                icon: Icons.image_outlined,
                label: 'Image',
              ),
              _SheetChoice(
                value: true,
                icon: Icons.videocam_outlined,
                label: 'Video',
              ),
            ],
          ),
    );
    if (video == null || !mounted) return;
    await _runAttachmentTask(
      () async {
        final path =
            video
                ? (await FilePicker.platform.pickFiles(
                  type: FileType.video,
                ))?.files.single.path
                : (await pickDocumentImage())?.path;
        if (path != null) {
          await _persistAndInsertMedia(sourcePath: path, isVideo: video);
        }
      },
      failureMessage: 'Could not insert the selected media',
      includeErrorDetails: false,
    );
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
    final searchDestination = ref.watch(searchDestinationProvider);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      canPop: workspace != null || _allowPop,
      onPopInvokedWithResult: (didPop, _) async {
        // Resolve inherited state during build, never while Back deactivates it.
        if (mounted && !didPop && workspace == null) {
          await _exitEditor();
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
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
              onAudio: _showAudio,
              onImageToText: () => _scanText(documentMode: true),
              onAskAi: _showAiNotes,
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
                    _searchDocumentChanges = _controller.changes.listen((_) {
                      if (mounted) _clearSearchMatch();
                    });
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() {});
                    });
                  }
                  _scheduleSearchDestination(searchDestination);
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
                                style: textDocTitleStyle(context),
                                decoration: const InputDecoration(
                                  hintText: 'Untitled',
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                ),
                                onChanged: (_) {
                                  _clearSearchMatch();
                                  _onChanged();
                                },
                                onTap: () {
                                  _clearSearchMatch();
                                  _selectedGridId.value = null;
                                },
                              ),
                              const SizedBox(height: 20),
                              quill.QuillEditor(
                                key: const ValueKey('textdoc_body'),
                                controller: _controller,
                                focusNode: _editorFocusNode,
                                scrollController: _quillScrollController,
                                config: quill.QuillEditorConfig(
                                  editorKey: _quillKey,
                                  textSpanBuilder: _searchTextSpan,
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
                                    _clearSearchMatch();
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
                                    _LocalImageEmbedBuilder(
                                      matchOffset: _searchEmbedOffset,
                                      bounds:
                                          _searchHighlight?.bounds ?? const [],
                                    ),
                                    const _LocalVideoEmbedBuilder(),
                                    const _TextDocAttachmentEmbedBuilder(),
                                    _TableEmbedBuilder(
                                      matchOffset: _searchEmbedOffset,
                                      searchQuery:
                                          _searchHighlight?.query ?? '',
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
              color: Theme.of(context).colorScheme.surface,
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
  Widget build(BuildContext context) => NotebookSettingsSheet(
    title: title,
    children: [
      for (final choice in choices)
        ListTile(
          leading: JMIconBadge(icon: choice.icon, size: 40, iconSize: 20),
          title: Text(choice.label),
          onTap: () => Navigator.pop(context, choice.value),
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
    required this.matchOffset,
    required this.searchQuery,
  });
  final void Function(String, int, int, String) onChanged;
  final void Function(String, bool) onFocusChanged;
  final ValueNotifier<String?> selectedId;
  final ValueChanged<Offset> onPointerDown;
  final ValueChanged<String> onSelect, onDelete;
  final ValueChanged<JMTableEmbedData> onUpdate;
  final int? matchOffset;
  final String searchQuery;
  @override
  String get key => jmNotesTableEmbedType;
  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final table = JMTableEmbedData.tryFromData(
      jsonDecode(embedContext.node.value.data as String),
    );
    if (table == null) return const Text('This table could not be displayed');
    return Listener(
      onPointerDown: (event) => onPointerDown(event.position),
      child: ValueListenableBuilder<String?>(
        valueListenable: selectedId,
        builder:
            (context, selected, _) => TextDocGridEditor(
              key: ValueKey(table.id),
              data: table,
              searchQuery:
                  embedContext.node.documentOffset == matchOffset
                      ? searchQuery
                      : '',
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
  const _LocalImageEmbedBuilder({
    required this.matchOffset,
    required this.bounds,
  });

  final int? matchOffset;
  final List<Rect> bounds;

  @override
  String get key => quill.BlockEmbed.imageType;

  @override
  Widget build(BuildContext context, quill.EmbedContext embedContext) {
    final path = localDocumentMediaPath(embedContext.node.value.data);
    if (path == null || path.isEmpty) {
      return const Text('Image file is unavailable');
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Image(
        image: documentImage(path),
        fit: BoxFit.contain,
        frameBuilder:
            (context, child, frame, _) =>
                frame != null && embedContext.node.documentOffset == matchOffset
                    ? SearchRegionHighlight(bounds: bounds, child: child)
                    : child,
        errorBuilder: (_, __, ___) => const Text('Image file is unavailable'),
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
        message: 'This attachment could not be displayed',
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
    final path = localDocumentMediaPath(embedContext.node.value.data);
    if (path == null || path.isEmpty) {
      return const _UnavailableAttachmentCard(
        message: 'Video file is unavailable',
      );
    }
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
