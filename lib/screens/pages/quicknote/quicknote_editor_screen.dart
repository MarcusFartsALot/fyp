import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../../../data/annotation_model.dart';
import '../../../data/page_model.dart';
import '../../../data/textdoc_attachment_embed.dart';
import '../../../providers/providers.dart';
import '../../../repositories/textdoc_repository.dart';
import '../../../services/note_export_service.dart';
import '../../../services/ocr_text_service.dart';
import '../../../services/quicknote_attachment_storage.dart';
import '../../../services/textdoc_attachment_storage.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/jm_surface_card.dart';
import '../../../widgets/pages/editor_chrome.dart';
import '../../../widgets/pages/textdoc_attachment_menu.dart';

class QuickNoteEditorScreen extends ConsumerStatefulWidget {
  const QuickNoteEditorScreen({super.key, required this.page});

  final NotePage page;

  @override
  ConsumerState<QuickNoteEditorScreen> createState() =>
      _QuickNoteEditorScreenState();
}

class _QuickNoteEditorScreenState extends ConsumerState<QuickNoteEditorScreen>
    with WidgetsBindingObserver {
  final _AnnotatedQuickNoteController _controller =
      _AnnotatedQuickNoteController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();
  final AudioRecorder _audioRecorder = AudioRecorder();
  final QuickNoteAttachmentStorage _attachmentStorage =
      QuickNoteAttachmentStorage();
  final JMOcrTextService _ocrTextService = const GoogleMlKitOcrTextService();
  final List<TextEditingValue> _undoHistory = [];
  final List<TextEditingValue> _redoHistory = [];
  List<JMTextDocAttachmentData> _attachments = const [];

  late NotePage _currentPage;
  late final TextDocRepository _repository;
  Timer? _debounce;
  Future<void> _saveQueue = Future<void>.value();
  String? _lastPersistedContent;
  String? _lastRequestedContent;
  Object? _saveError;
  JMEditorToolbarMode _toolbarMode = JMEditorToolbarMode.primary;
  bool _applyingHistory = false;
  bool _allowPop = false;
  bool _isExiting = false;
  bool _isHandlingAttachment = false;
  bool _isRecordingAudio = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentPage = widget.page;
    _repository = ref.read(textDocRepositoryProvider);
    _controller.addListener(_handleControllerChanged);
    unawaited(_loadAttachments());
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
      _enqueueSave(_controller.text).catchError((Object error) {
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
      unawaited(_enqueueSave(_controller.text).catchError((Object _) {}));
    }
    _controller.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    unawaited(_disposeAudioRecorder());
    super.dispose();
  }

  Future<void> _loadAttachments() async {
    try {
      final attachments = await _attachmentStorage.load(widget.page.id);
      if (mounted) setState(() => _attachments = attachments);
    } catch (_) {
      // Attachment storage is supplementary to the plain-text note. A local
      // filesystem failure must never prevent the editor itself from opening.
    }
  }

  Future<void> _disposeAudioRecorder() async {
    try {
      if (_isRecordingAudio) await _audioRecorder.cancel();
      await _audioRecorder.dispose();
    } catch (_) {
      // The recorder can already be released during lifecycle shutdown.
    }
  }

  void _handleControllerChanged() {
    if (!_loaded) return;
    if (!_applyingHistory &&
        (_undoHistory.isEmpty ||
            _undoHistory.last.text != _controller.value.text)) {
      _undoHistory.add(_controller.value);
      if (_undoHistory.length > 100) _undoHistory.removeAt(0);
      _redoHistory.clear();
    }
    _scheduleSave();
    if (mounted) setState(() {});
  }

  void _scheduleSave() {
    if (!_loaded) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(_enqueueSave(_controller.text).catchError((Object error) {
        _saveError = error;
        if (mounted) setState(() {});
      }));
    });
  }

  Future<void> _enqueueSave(String content) {
    if (!_loaded || content == _lastRequestedContent) {
      return _saveQueue;
    }
    // Comparing with only the latest request lets a rapid A -> B -> A edit
    // finish by persisting A, while duplicate exit/lifecycle saves still join
    // the existing queue.
    _lastRequestedContent = content;
    final queued = _saveQueue.catchError((Object _) {}).then<void>((_) async {
      try {
        await _persistContent(content);
        _lastPersistedContent = content;
        _saveError = null;
      } catch (error) {
        _saveError = error;
        if (_lastRequestedContent == content) {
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

  Future<void> _persistContent(String content) => _repository.updateQuickNote(
        pageId: widget.page.id,
        userId: widget.page.userId,
        contentText: content,
      );

  Future<void> _saveBeforeLeaving() async {
    if (!_loaded) return;
    _debounce?.cancel();
    await _enqueueSave(_controller.text);
    ref.invalidate(quickNoteProvider(widget.page.id));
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
      _showMessage('Could not save this quick note: $error');
    }
  }

  Future<void> _renamePage() async {
    final titleController =
        TextEditingController(text: _currentPage.pageTitle ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename quick note'),
        content: TextField(controller: titleController, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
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
    if (title == null || !mounted) return;
    try {
      final updated =
          await _repository.editPage(_currentPage, pageTitle: title);
      if (mounted) setState(() => _currentPage = updated);
    } catch (error) {
      _showMessage('Could not rename this quick note: $error');
    }
  }

  void _undo() {
    if (_undoHistory.length <= 1) return;
    final current = _undoHistory.removeLast();
    _redoHistory.add(current);
    _applyHistoryValue(_undoHistory.last);
  }

  void _redo() {
    if (_redoHistory.isEmpty) return;
    final value = _redoHistory.removeLast();
    _undoHistory.add(value);
    _applyHistoryValue(value);
  }

  void _applyHistoryValue(TextEditingValue value) {
    _applyingHistory = true;
    _controller.value = value.copyWith(
      selection: TextSelection.collapsed(offset: value.text.length),
      composing: TextRange.empty,
    );
    _applyingHistory = false;
    _scheduleSave();
    _focusNode.requestFocus();
    setState(() {});
  }

  void _insertAtSelection(String text) {
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : _controller.text.length;
    final end = selection.isValid ? selection.end : start;
    final nextText = _controller.text.replaceRange(start, end, text);
    _controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    _focusNode.requestFocus();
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
      _showMessage(
        denied
            ? 'Permission is required to use this attachment option.'
            : includeErrorDetails
                ? '$failureMessage: ${error.message ?? error.code}'
                : failureMessage,
      );
    } catch (error) {
      _showMessage(
        includeErrorDetails ? '$failureMessage: $error' : failureMessage,
      );
    } finally {
      if (mounted) setState(() => _isHandlingAttachment = false);
    }
  }

  Future<bool> _requestCameraPermission() async {
    final status = await Permission.camera.request();
    if (status.isGranted) return true;
    _showMessage(
      status.isPermanentlyDenied
          ? 'Camera permission is disabled. Enable it in system settings to scan or capture media.'
          : 'Camera permission is required to scan or capture media.',
    );
    return false;
  }

  void _addAttachment(JMTextDocAttachmentData attachment) {
    if (!mounted) return;
    setState(() => _attachments = [..._attachments, attachment]);
  }

  Future<void> _persistMedia({
    required String sourcePath,
    required String displayName,
    required JMTextDocAttachmentKind kind,
  }) async {
    final attachment = await _attachmentStorage.persistPickedFile(
      pageId: widget.page.id,
      sourcePath: sourcePath,
      displayName: displayName,
      kind: kind,
    );
    _addAttachment(attachment);
  }

  Future<void> _takePhotoOrVideo() async {
    final kind = await showModalBottomSheet<_QuickNoteCapturedMediaKind>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) =>
          const _QuickNoteChoiceSheet<_QuickNoteCapturedMediaKind>(
        title: 'Take Photo or Video',
        choices: [
          _QuickNoteSheetChoice(
            value: _QuickNoteCapturedMediaKind.photo,
            icon: Icons.photo_camera_outlined,
            label: 'Take Photo',
          ),
          _QuickNoteSheetChoice(
            value: _QuickNoteCapturedMediaKind.video,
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
        _QuickNoteCapturedMediaKind.photo =>
          await _imagePicker.pickImage(source: ImageSource.camera),
        _QuickNoteCapturedMediaKind.video =>
          await _imagePicker.pickVideo(source: ImageSource.camera),
      };
      if (picked == null) return;
      final isVideo = kind == _QuickNoteCapturedMediaKind.video;
      await _persistMedia(
        sourcePath: picked.path,
        displayName:
            '${isVideo ? 'Captured video' : 'Captured photo'}${p.extension(picked.path)}',
        kind: isVideo
            ? JMTextDocAttachmentKind.video
            : JMTextDocAttachmentKind.image,
      );
    }, failureMessage: 'Could not capture media');
  }

  Future<void> _choosePhotoOrVideo() async {
    await _runAttachmentTask(() async {
      final result = await FilePicker.platform.pickFiles(type: FileType.media);
      final picked = result?.files.single;
      final path = picked?.path;
      if (picked == null || path == null) return;
      await _persistMedia(
        sourcePath: path,
        displayName: picked.name,
        kind: isVideoPath(path)
            ? JMTextDocAttachmentKind.video
            : JMTextDocAttachmentKind.image,
      );
    }, failureMessage: 'Could not attach the selected media');
  }

  Future<ImageSource?> _chooseOcrImageSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => const _QuickNoteChoiceSheet<ImageSource>(
        title: 'Scan Document Using OCR',
        choices: [
          _QuickNoteSheetChoice(
            value: ImageSource.camera,
            icon: Icons.document_scanner_outlined,
            label: 'Scan with Camera',
          ),
          _QuickNoteSheetChoice(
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
        _showMessage(
          'No readable text detected in the selected image regions.',
        );
        return;
      }
      if (!mounted) return;
      final editedText = await showDialog<String>(
        context: context,
        builder: (dialogContext) => _QuickNoteOcrPreviewDialog(
          title: documentMode ? 'Scanned Document' : 'Scanned Text',
          imagePath: image.path,
          recognizedText: text,
        ),
      );
      if (editedText == null || editedText.trim().isEmpty) return;
      _insertAtSelection(editedText.trim());
      _showMessage('Text successfully extracted from image.');
    },
        failureMessage:
            'Text recognition engine failed to load. Please try again.',
        includeErrorDetails: false);
  }

  Future<void> _recordAudio() async {
    await _runAttachmentTask(() async {
      if (!await _audioRecorder.hasPermission()) {
        _showMessage('Microphone permission is required to record audio.');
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
              builder: (dialogContext) =>
                  const _QuickNoteAudioRecordingDialog(),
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
        final attachment = await _attachmentStorage.registerRecording(
          pageId: widget.page.id,
          path: recordedPath,
        );
        _addAttachment(attachment);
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
      final path = picked?.path;
      if (picked == null || path == null) return;
      final attachment = await _attachmentStorage.persistPickedFile(
        pageId: widget.page.id,
        sourcePath: path,
        displayName: picked.name,
        kind: JMTextDocAttachmentKind.file,
      );
      _addAttachment(attachment);
    }, failureMessage: 'Could not attach the selected file');
  }

  Future<void> _removeAttachment(JMTextDocAttachmentData attachment) async {
    try {
      await _attachmentStorage.remove(
        pageId: widget.page.id,
        attachmentId: attachment.id,
      );
      if (mounted) {
        setState(
          () => _attachments = _attachments
              .where((item) => item.id != attachment.id)
              .toList(growable: false),
        );
      }
    } catch (error) {
      _showMessage('Could not remove the attachment: $error');
    }
  }

  Future<void> _showAttachmentMenu() async {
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
    if (isPullingDown) FocusManager.instance.primaryFocus?.unfocus();
    return false;
  }

  List<JMEditorToolbarAction> _toolbarActions(
    List<Annotation> annotations,
  ) {
    switch (_toolbarMode) {
      case JMEditorToolbarMode.primary:
      case JMEditorToolbarMode.formatting:
        return [
          JMEditorToolbarAction(
            icon: Icons.text_fields_rounded,
            tooltip: 'Plain text quick note',
            semanticKey: const ValueKey('editor_plain_text'),
            onPressed: _focusNode.requestFocus,
          ),
          JMEditorToolbarAction(
            icon: Icons.checklist_rounded,
            tooltip: 'Lists',
            semanticKey: const ValueKey('editor_lists_tab'),
            onPressed: () =>
                setState(() => _toolbarMode = JMEditorToolbarMode.lists),
          ),
          JMEditorToolbarAction(
            icon: Icons.attach_file_rounded,
            tooltip: 'Attach media or file',
            semanticKey: const ValueKey('editor_attachment'),
            onPressed: _showAttachmentMenu,
          ),
          JMEditorToolbarAction(
            icon: Icons.edit_note_rounded,
            tooltip: 'Annotations (${annotations.length})',
            semanticKey: const ValueKey('editor_annotations_tab'),
            onPressed: () => setState(
              () => _toolbarMode = JMEditorToolbarMode.annotations,
            ),
          ),
        ];
      case JMEditorToolbarMode.lists:
        return [
          _toolbarBackAction(),
          JMEditorToolbarAction(
            icon: Icons.check_box_outlined,
            tooltip: 'Insert checklist item',
            onPressed: () => _insertAtSelection('☐ '),
          ),
          JMEditorToolbarAction(
            icon: Icons.format_list_bulleted_rounded,
            tooltip: 'Insert bullet',
            onPressed: () => _insertAtSelection('• '),
          ),
          JMEditorToolbarAction(
            icon: Icons.format_list_numbered_rounded,
            tooltip: 'Insert numbered item',
            onPressed: () => _insertAtSelection('1. '),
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
              onPressed: () => _saveHighlight(color),
            ),
          ),
          JMEditorToolbarAction(
            icon: Icons.add_comment_outlined,
            tooltip: 'Add comment',
            onPressed: _addComment,
          ),
          JMEditorToolbarAction(
            icon: Icons.bookmark_add_outlined,
            tooltip: 'Bookmark note',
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
        onPressed: () => setState(
          () => _toolbarMode = JMEditorToolbarMode.primary,
        ),
      );

  Future<void> _saveHighlight(Color color) async {
    final selection = _controller.selection;
    if (!selection.isValid || selection.isCollapsed) {
      _showMessage('Select text before adding a highlight annotation.');
      return;
    }
    final hex =
        '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    await ref.read(annotationRepositoryProvider).saveHighlight(
          userId: widget.page.userId,
          pageId: widget.page.id,
          start: selection.start,
          end: selection.end,
          content: _controller.text.substring(selection.start, selection.end),
          colorHex: hex,
        );
    _showMessage('Highlight annotation saved.');
  }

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
    await ref.read(annotationRepositoryProvider).createAnnotation(
          userId: widget.page.userId,
          pageId: widget.page.id,
          annotationType: AnnotationType.comment,
          content: comment,
          targetRange: selection.isValid && !selection.isCollapsed
              ? {'start': selection.start, 'end': selection.end}
              : null,
        );
    _showMessage('Comment annotation saved.');
  }

  Future<void> _bookmarkPage(List<Annotation> annotations) async {
    if (annotations.any(
      (annotation) => annotation.annotationType == AnnotationType.bookmark,
    )) {
      _showMessage('This quick note is already bookmarked.');
      return;
    }
    await ref.read(annotationRepositoryProvider).createAnnotation(
          userId: widget.page.userId,
          pageId: widget.page.id,
          annotationType: AnnotationType.bookmark,
          content: _currentPage.displayTitle,
        );
    _showMessage('Quick note bookmark added.');
  }

  Future<void> _showAnnotations(List<Annotation> annotations) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: annotations.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(28),
                child: Text('No annotations on this quick note yet.'),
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
                        if (sheetContext.mounted) Navigator.pop(sheetContext);
                      },
                    ),
                  );
                },
              ),
      ),
    );
  }

  Future<void> _shareCurrentNote() async {
    try {
      await const NoteExportService().sharePlainText(
        title: _currentPage.displayTitle,
        plainText: _controller.text,
        sharePositionOrigin: _sharePositionOrigin(),
      );
    } catch (error) {
      _showMessage('Could not share this quick note: $error');
    }
  }

  Future<void> _handleEditorMenu(JMEditorMenuAction action) async {
    switch (action) {
      case JMEditorMenuAction.rename:
        await _renamePage();
        return;
      case JMEditorMenuAction.exportPdf:
        await _exportNote(NoteExportFormat.pdf);
        return;
      case JMEditorMenuAction.exportText:
        await _exportNote(NoteExportFormat.txt);
        return;
    }
  }

  Future<void> _exportNote(NoteExportFormat format) async {
    try {
      final file = await const NoteExportService().exportFile(
        title: _currentPage.displayTitle,
        plainText: _controller.text,
        format: format,
      );
      _showMessage('Exported to ${file.path}');
    } catch (error) {
      _showMessage('Could not export this quick note: $error');
    }
  }

  void _showMessage(String message) {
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

  @override
  Widget build(BuildContext context) {
    final quickNoteAsync = ref.watch(quickNoteProvider(widget.page.id));
    final annotations =
        ref.watch(annotationsForPageProvider(widget.page.id)).maybeWhen(
              data: (items) => items,
              orElse: () => const <Annotation>[],
            );
    _controller.useAnnotations(annotations);
    final mediaQuery = MediaQuery.of(context);
    final keyboardVisible = mediaQuery.viewInsets.bottom > 0;
    final isLandscape = mediaQuery.orientation == Orientation.landscape;

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await _exitEditor();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: JMEditorTopBar(
          onBack: _exitEditor,
          onUndo: _undo,
          onRedo: _redo,
          onShare: _shareCurrentNote,
          onMenuSelected: _handleEditorMenu,
          canUndo: _loaded && _undoHistory.length > 1 && !_isExiting,
          canRedo: _loaded && _redoHistory.isNotEmpty && !_isExiting,
          enabled: _loaded && !_isExiting,
          keyboardVisible: keyboardVisible,
          onDoneEditing: () => FocusManager.instance.primaryFocus?.unfocus(),
        ),
        body: Column(
          children: [
            Expanded(
              child: quickNoteAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) =>
                    Center(child: Text('Could not load quick note: $error')),
                data: (quickNote) {
                  if (!_loaded) {
                    _controller.value = TextEditingValue(
                      text: quickNote.contentText,
                      selection: TextSelection.collapsed(
                        offset: quickNote.contentText.length,
                      ),
                    );
                    _lastPersistedContent = quickNote.contentText;
                    _lastRequestedContent = _lastPersistedContent;
                    _undoHistory
                      ..clear()
                      ..add(_controller.value);
                    _loaded = true;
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
                              child: TextField(
                                controller: _controller,
                                focusNode: _focusNode,
                                scrollController: _scrollController,
                                expands: true,
                                minLines: null,
                                maxLines: null,
                                keyboardType: TextInputType.multiline,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                decoration: const InputDecoration(
                                  hintText: 'Start writing...',
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding:
                                      EdgeInsets.fromLTRB(0, 16, 0, 24),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_attachments.isNotEmpty)
                          _QuickNoteAttachmentStrip(
                            attachments: _attachments,
                            onRemove: _removeAttachment,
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
              keyboardVisible: keyboardVisible,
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

enum _QuickNoteCapturedMediaKind { photo, video }

class _QuickNoteSheetChoice<T> {
  const _QuickNoteSheetChoice({
    required this.value,
    required this.icon,
    required this.label,
  });

  final T value;
  final IconData icon;
  final String label;
}

class _QuickNoteChoiceSheet<T> extends StatelessWidget {
  const _QuickNoteChoiceSheet({required this.title, required this.choices});

  final String title;
  final List<_QuickNoteSheetChoice<T>> choices;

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

class _QuickNoteOcrPreviewDialog extends StatefulWidget {
  const _QuickNoteOcrPreviewDialog({
    required this.title,
    required this.imagePath,
    required this.recognizedText,
  });

  final String title;
  final String imagePath;
  final String recognizedText;

  @override
  State<_QuickNoteOcrPreviewDialog> createState() =>
      _QuickNoteOcrPreviewDialogState();
}

class _QuickNoteOcrPreviewDialogState
    extends State<_QuickNoteOcrPreviewDialog> {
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

class _QuickNoteAudioRecordingDialog extends StatefulWidget {
  const _QuickNoteAudioRecordingDialog();

  @override
  State<_QuickNoteAudioRecordingDialog> createState() =>
      _QuickNoteAudioRecordingDialogState();
}

class _QuickNoteAudioRecordingDialogState
    extends State<_QuickNoteAudioRecordingDialog> {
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

class _QuickNoteAttachmentStrip extends StatelessWidget {
  const _QuickNoteAttachmentStrip({
    required this.attachments,
    required this.onRemove,
  });

  final List<JMTextDocAttachmentData> attachments;
  final Future<void> Function(JMTextDocAttachmentData attachment) onRemove;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: AppColors.borderOf(context)),
          ),
        ),
        child: SizedBox(
          height: 100,
          child: ListView.separated(
            key: const ValueKey('quicknote_attachment_strip'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            itemCount: attachments.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final attachment = attachments[index];
              return _QuickNoteAttachmentCard(
                attachment: attachment,
                onRemove: () => onRemove(attachment),
              );
            },
          ),
        ),
      );
}

class _QuickNoteAttachmentCard extends StatelessWidget {
  const _QuickNoteAttachmentCard({
    required this.attachment,
    required this.onRemove,
  });

  final JMTextDocAttachmentData attachment;
  final Future<void> Function() onRemove;

  IconData get _icon => switch (attachment.kind) {
        JMTextDocAttachmentKind.image => Icons.image_outlined,
        JMTextDocAttachmentKind.video => Icons.video_file_outlined,
        JMTextDocAttachmentKind.audio => Icons.audio_file_outlined,
        JMTextDocAttachmentKind.file => Icons.insert_drive_file_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final available = File(attachment.path).existsSync();
    final isImage = attachment.kind == JMTextDocAttachmentKind.image;
    return SizedBox(
      width: 220,
      child: JMSurfaceCard(
        padding: EdgeInsets.zero,
        color: AppColors.subtleSurfaceOf(context),
        onTap: available
            ? () async {
                await OpenFilex.open(attachment.path);
              }
            : null,
        child: Row(
          children: [
            SizedBox(
              width: 66,
              height: double.infinity,
              child: isImage && available
                  ? Image.file(
                      File(attachment.path),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Center(
                        child: Icon(_icon),
                      ),
                    )
                  : Center(
                      child: JMIconBadge(
                        icon: available ? _icon : Icons.error_outline_rounded,
                        size: 42,
                        iconSize: 21,
                        color: available
                            ? null
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    attachment.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    available
                        ? _quickNoteReadableFileSize(attachment.sizeBytes)
                        : 'Unavailable',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: available
                              ? AppColors.secondaryTextOf(context)
                              : Theme.of(context).colorScheme.error,
                        ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove attachment',
              visualDensity: VisualDensity.compact,
              onPressed: () async => onRemove(),
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

String _quickNoteReadableFileSize(int sizeBytes) {
  if (sizeBytes < 1024) return '$sizeBytes B';
  final kilobytes = sizeBytes / 1024;
  if (kilobytes < 1024) return '${kilobytes.toStringAsFixed(1)} KB';
  final megabytes = kilobytes / 1024;
  return '${megabytes.toStringAsFixed(1)} MB';
}

/// Keeps Quick Note's plain-text storage contract while rendering highlight
/// annotations in the editable text itself.
class _AnnotatedQuickNoteController extends TextEditingController {
  List<Annotation> _annotations = const [];

  void useAnnotations(List<Annotation> annotations) {
    _annotations = annotations;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = value.text;
    if (text.isEmpty) return TextSpan(style: style, text: '');

    final highlights = <({int start, int end, Color color})>[];
    for (final annotation in _annotations) {
      if (annotation.annotationType != AnnotationType.highlight) continue;
      final range = annotation.targetRange;
      final rawStart = range?['start'];
      final rawEnd = range?['end'];
      final start = rawStart is num
          ? rawStart.toInt()
          : int.tryParse(rawStart?.toString() ?? '');
      final end = rawEnd is num
          ? rawEnd.toInt()
          : int.tryParse(rawEnd?.toString() ?? '');
      if (start == null || end == null || end <= start) continue;
      final clampedStart = start.clamp(0, text.length);
      final clampedEnd = end.clamp(clampedStart, text.length);
      if (clampedEnd <= clampedStart) continue;
      highlights.add((
        start: clampedStart,
        end: clampedEnd,
        color: _annotationColor(annotation.colorHex),
      ));
    }

    final composing = value.composing;
    final showComposing = withComposing &&
        composing.isValid &&
        !composing.isCollapsed &&
        composing.end <= text.length;
    final boundaries = <int>{0, text.length};
    for (final highlight in highlights) {
      boundaries
        ..add(highlight.start)
        ..add(highlight.end);
    }
    if (showComposing) {
      boundaries
        ..add(composing.start)
        ..add(composing.end);
    }
    final sorted = boundaries.toList()..sort();
    final spans = <InlineSpan>[];
    for (var index = 0; index < sorted.length - 1; index++) {
      final start = sorted[index];
      final end = sorted[index + 1];
      if (end <= start) continue;
      Color? background;
      for (final highlight in highlights) {
        if (highlight.start <= start && highlight.end >= end) {
          background = highlight.color.withValues(alpha: 0.52);
        }
      }
      final isComposing =
          showComposing && composing.start <= start && composing.end >= end;
      spans.add(
        TextSpan(
          text: text.substring(start, end),
          style: TextStyle(
            backgroundColor: background,
            decoration: isComposing ? TextDecoration.underline : null,
          ),
        ),
      );
    }
    return TextSpan(style: style, children: spans);
  }

  Color _annotationColor(String hex) {
    var value = hex.trim().replaceFirst('#', '');
    if (value.length == 6) value = 'FF$value';
    return Color(int.tryParse(value, radix: 16) ?? 0xFFFFEB3B);
  }
}
