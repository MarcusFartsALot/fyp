import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart'
    show MultiImagePickerOptions;
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import '../../config/ai_notes_config.dart';
import '../../data/ai_notes.dart';
import '../../data/capture_history.dart';
import '../../data/notebook_audio_recording.dart';
import '../../services/ai_image_batch.dart';
import '../../services/ai_notes_client.dart';
import '../../services/ai_notes_connection.dart';
import '../../services/glasses_capture_service.dart';
import '../../services/summarized_notes_store.dart';
import '../../services/qwen_notes_service.dart';
import '../common/jm_bottom_sheet.dart';
import '../common/jm_surface_card.dart';
import '../notebook/notebook_ai_sheet.dart';
import '../notebook/notebook_tool_sheets.dart';
import 'ai_notes_comparison_screen.dart';
import 'ai_notes_presentation.dart';
import 'glasses_camera_launcher_screen.dart';
import 'ocr_region_editor.dart';
import 'summarized_notes_sheet.dart';

PageRoute<T> _fadeRoute<T>(WidgetBuilder builder) => PageRouteBuilder<T>(
  pageBuilder: (context, _, __) => builder(context),
  transitionDuration: const Duration(milliseconds: 220),
  reverseTransitionDuration: const Duration(milliseconds: 180),
  transitionsBuilder:
      (_, animation, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut),
        child: child,
      ),
);

/// One entry point for Text Docs, Notebooks and Quick Notes.
class AiNotesFlow {
  AiNotesFlow({
    required this.session,
    this.audioBuilder,
    SummarizedNotesStore? notesStore,
  }) : notesStore = notesStore ?? LocalSummarizedNotesStore();
  final SummarizedNotesStore notesStore;
  final Widget Function(String documentId)? audioBuilder;
  final AiNotesSession? Function() session;
  bool _running = false;

  Future<void> run(
    BuildContext context, {
    required String documentId,
    required String userId,
    required String title,
    required Future<void> Function(AiNotesResult) onSave,
  }) async {
    if (_running) return;
    if (session()?.userId != userId) {
      throw const AiNotesException(
        'Sign in to this account before generating notes',
      );
    }
    _running = true;
    void checkOwner() {
      if (session()?.userId != userId) {
        throw const AiNotesException(
          'Your account changed\nReopen AI study notes',
        );
      }
    }

    Future<void> saveGenerated(AiNotesResult result) async {
      checkOwner();
      if (result.documentId != documentId) {
        throw const AiNotesException(
          'The document changed. Reopen AI study notes.',
        );
      }
      await notesStore.save(
        SummarizedNote(
          userId: userId,
          result: result,
          createdAt: DateTime.now().toUtc(),
        ),
      );
      checkOwner();
    }

    Future<void> showSummaries() async {
      checkOwner();
      if (!context.mounted) return;
      await showNotebookSheet<void>(
        context,
        SummarizedNotesSheet(
          userId: userId,
          documentId: documentId,
          store: notesStore,
          onAdd: (result) async {
            checkOwner();
            await onSave(result);
          },
        ),
      );
    }

    try {
      while (true) {
        if (!context.mounted) return;
        final choice = await showJMBottomSheet<String>(
          context: context,
          isScrollControlled: true,
          builder: (sheet) {
            Widget option(
              String value,
              IconData icon,
              String label, [
              String? description,
            ]) => JMSurfaceCard(
              padding: EdgeInsets.zero,
              onTap: () => Navigator.pop(sheet, value),
              child: ListTile(
                minTileHeight: 80,
                leading: JMIconBadge(icon: icon),
                title: Text(label),
                subtitle: description == null ? null : Text(description),
                trailing: const Icon(Icons.chevron_right),
              ),
            );

            return NotebookSettingsSheet(
              title: 'AI summarize',
              children: [
                option(
                  'images',
                  Icons.photo_library_outlined,
                  'From images',
                  'Take a photo or choose from your gallery',
                ),
                const SizedBox(height: 12),
                option(
                  'summaries',
                  Icons.description_outlined,
                  'Summarized Notes',
                  'Review and add saved notes',
                ),
                const SizedBox(height: 12),
                option(
                  'audio',
                  Icons.mic_none_rounded,
                  'Choose from recordings',
                  'Use a saved transcript',
                ),
                const SizedBox(height: 12),
                option(
                  'comparison',
                  Icons.compare_arrows_rounded,
                  'Comparison',
                  'Compare BART and Qwen on the same text',
                ),
              ],
            );
          },
        );
        if (choice == null || !context.mounted) return;
        checkOwner();
        if (choice == 'comparison') {
          await Navigator.of(context).push<void>(
            _fadeRoute(
              (_) => AiNotesComparisonScreen(
                documentId: documentId,
                userId: userId,
                title: title,
                session: session,
                pickImages:
                    (context) => Navigator.of(context).push<String>(
                      _fadeRoute(
                        (_) => AiNotesScreen(
                          documentId: documentId,
                          userId: userId,
                          title: title,
                          session: session,
                          onSave: null,
                        ),
                      ),
                    ),
                pickRecordings:
                    (context) => showNotebookSheet<String>(
                      context,
                      NotebookAiSheet(
                        notebookId: documentId,
                        pageText: const [],
                        selectOnly: true,
                      ),
                    ),
              ),
            ),
          );
          continue;
        }
        if (choice == 'summaries') {
          await showSummaries();
          continue;
        }
        if (choice == 'audio') {
          final jobId = const Uuid().v4();
          AiNotesResult? generatedAudio;
          var saved = false;
          Future<void> saveAudio(
            String notes,
            List<NotebookAudioRecording> selectedClips,
          ) async {
            await saveGenerated(
              AiNotesResult(
                jobId: generatedAudio?.jobId ?? jobId,
                documentId: documentId,
                markdown: notes,
                sourceCount: selectedClips.length,
                modelUsed: generatedAudio?.modelUsed ?? 'Qwen',
                promptVersion: generatedAudio?.promptVersion,
                sources: [
                  for (final clip in selectedClips)
                    CaptureSource(
                      path: clip.localPath,
                      text: clip.transcript!.trim(),
                      kind: 'audio',
                      capturedAt: clip.createdAt,
                      durationSeconds:
                          (clip.durationMilliseconds / 1000).ceil(),
                    ),
                ],
              ),
            );
            saved = true;
          }

          final notes = await showNotebookSheet<String>(
            context,
            audioBuilder?.call(documentId) ??
                NotebookAiSheet(
                  notebookId: documentId,
                  pageText: const [],
                  generateNotes: (text) async {
                    generatedAudio = await summarizeTranscript(
                      documentId: documentId,
                      title: title,
                      text: text,
                      userId: userId,
                      session: session,
                    );
                    return generatedAudio!.markdown;
                  },
                  onGenerated: saveAudio,
                ),
          );
          if (notes == null || notes.trim().isEmpty || !context.mounted) {
            continue;
          }
          if (!saved) await saveAudio(notes, []);
          await showSummaries();
          continue;
        }
        var savedImages = false;
        await Navigator.of(context).push<void>(
          _fadeRoute(
            (_) => AiNotesScreen(
              documentId: documentId,
              userId: userId,
              title: title,
              session: session,
              onSave: (result) async {
                await saveGenerated(result);
                savedImages = true;
              },
            ),
          ),
        );
        if (savedImages && context.mounted) await showSummaries();
      }
    } finally {
      _running = false;
    }
  }
}

class AiNotesScreen extends StatefulWidget {
  const AiNotesScreen({
    super.key,
    required this.documentId,
    required this.userId,
    required this.title,
    required this.session,
    required this.onSave,
    this.batch,
    this.clientFactory,
    this.endpoint,
  });
  final String documentId, userId, title;
  final AiNotesSession? Function() session;
  final Future<void> Function(AiNotesResult)? onSave;
  final AiImageBatch? batch;
  final AiNotesClient Function(Uri)? clientFactory;
  final Uri? endpoint;
  @override
  State<AiNotesScreen> createState() => _AiNotesScreenState();
}

class _AiNotesScreenState extends State<AiNotesScreen> {
  late final _batch = widget.batch ?? AiImageBatch();
  final _picker = ImagePicker();
  late final _androidGallery =
      ImagePickerAndroid()..useAndroidPhotoPicker = true;
  AiNotesClient? _client;
  AiNotesConnection? _connection;
  List<String>? _sources;
  AiNotesResult? _result;
  Future<void>? _operation;
  Future<void>? _addingOperation;
  bool _busy = false,
      _saving = false,
      _adding = false,
      _cancelled = false,
      _leaving = false,
      _allowPop = false;
  Completer<bool>? _exitDecision;
  String? _error;

  @override
  void dispose() {
    _cancelled = true;
    unawaited(_connection?.close() ?? Future<void>.value());
    final decision = _exitDecision;
    if (decision != null && !decision.isCompleted) decision.complete(true);
    // Native OCR may still be reading a file. Release our copies after it ends.
    unawaited(
      Future.wait([
        _operation ?? Future<void>.value(),
        _addingOperation ?? Future<void>.value(),
      ]).catchError((Object _) => <void>[]).then((_) => _batch.dispose()),
    );
    super.dispose();
  }

  void _reset() {
    unawaited(_connection?.close() ?? Future<void>.value());
    _connection = null;
    _client = null;
    _sources = null;
    _result = null;
    _error = null;
  }

  Future<void> _add(String source) async {
    final remaining = AiNotesConfig.maxImages - _batch.paths.length;
    if (_busy || _adding || remaining <= 0) return;
    setState(() {
      _adding = true;
      _error = null;
    });
    GlassesCapture? capture;
    File? cameraRegion;
    try {
      List<String> paths;
      if (source == 'glasses') {
        if (!mounted) return;
        capture = await Navigator.of(context).push<GlassesCapture>(
          _fadeRoute(
            (_) => GlassesCameraLauncherScreen(
              source: MetaGlassesCaptureSource(),
              dark: Theme.of(context).brightness == Brightness.dark,
              textScale: MediaQuery.textScalerOf(context).scale(1),
            ),
          ),
        );
        paths = capture == null ? [] : [capture.path];
      } else if (source == 'camera') {
        if (!(await Permission.camera.request()).isGranted) {
          throw const AiNotesException(
            'Allow camera access in system settings to take photos',
          );
        }
        if (!mounted || _cancelled) return;
        final picked = await _picker.pickImage(source: ImageSource.camera);
        if (picked == null || !mounted || _cancelled) return;
        cameraRegion = await selectOcrRegion(
          context,
          picked.path,
          addToBatch: true,
        );
        paths = cameraRegion == null ? [] : [cameraRegion.path];
      } else {
        paths = await _pickGallery(remaining);
      }
      if (!mounted || _cancelled || paths.isEmpty) return;
      await _batch.add(paths, source: source);
      if (mounted) setState(_reset);
    } catch (error) {
      if (mounted) {
        setState(
          () =>
              _error =
                  error is AiNotesException
                      ? error.message
                      : 'Could not add these images\nTry another photo',
        );
      }
    } finally {
      try {
        await capture?.dispose();
        if (cameraRegion != null) {
          try {
            await cameraRegion.parent.delete(recursive: true);
          } on FileSystemException {
            // The temporary directory may already have been reclaimed.
          }
        }
      } finally {
        if (mounted) setState(() => _adding = false);
      }
    }
  }

  Future<List<String>> _pickGallery(int remaining) async {
    if (remaining == 1) {
      final photo =
          Platform.isAndroid
              ? await _androidGallery.getImageFromSource(
                source: ImageSource.gallery,
              )
              : await _picker.pickImage(source: ImageSource.gallery);
      return photo == null ? [] : [photo.path];
    }
    final photos =
        Platform.isAndroid
            ? await _androidGallery.getMultiImageWithOptions(
              options: MultiImagePickerOptions(limit: remaining),
            )
            : await _picker.pickMultiImage(limit: remaining);
    return photos.map((photo) => photo.path).toList();
  }

  Future<void> _leave() async {
    if (_leaving || _saving) return;
    _leaving = true;
    if (_busy || _batch.paths.isNotEmpty || _adding) {
      final decision = _exitDecision = Completer<bool>();
      final discard = await showDialog<bool>(
        context: context,
        builder:
            (dialog) => AlertDialog(
              title: Text(
                _busy ? 'Stop generating notes?' : 'Leave AI study notes?',
              ),
              content: const Text(
                'This request will be discarded\nYour gallery photos will stay on your phone',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('Keep working'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Discard request'),
                ),
              ],
            ),
      );
      if (discard == true) _cancelled = true;
      if (!decision.isCompleted) decision.complete(discard == true);
      _exitDecision = null;
      if (discard != true || !mounted) {
        _leaving = false;
        return;
      }
    }
    _cancelled = true;
    unawaited(_connection?.close() ?? Future<void>.value());
    await _pop();
  }

  Future<void> _pop([String? text]) async {
    if (!mounted) return;
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop(text);
  }

  Future<void> _generate() async {
    if (_busy || _adding || _batch.paths.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.session()?.userId != widget.userId) {
        throw const AiNotesException(
          'Your account changed\nReopen AI study notes',
        );
      }
      final save = widget.onSave;
      if (save == null) {
        _sources ??= await _recognize();
        final decision = _exitDecision;
        if (decision != null && await decision.future) return;
        if (!mounted || _cancelled) return;
        _cancelled = true;
        await _pop(_sources!.join('\n\n'));
        return;
      }
      if (_client == null) {
        List<Uri> endpoints;
        try {
          endpoints =
              widget.endpoint == null
                  ? await AiNotesConfig.loadEndpoints()
                  : [widget.endpoint!];
        } on FormatException {
          endpoints = const [];
        }
        await _connection?.close();
        if (_cancelled || !mounted) throw const AiNotesCancelled();
        _connection = AiNotesConnection(
          createClient:
              (endpoint) =>
                  widget.clientFactory?.call(endpoint) ??
                  AiNotesClient(
                    endpoint: endpoint,
                    ownerId: widget.userId,
                    session: widget.session,
                  ),
        );
        _client = await _connection!.connect(endpoints);
      }
      if (_result == null) {
        _sources ??= await _recognize();
        if (_cancelled) throw const AiNotesCancelled();
        _result = await _client!.summarize(
          documentId: widget.documentId,
          title: widget.title,
          sources: _sources!,
        );
      }
      final decision = _exitDecision;
      if (decision != null && await decision.future) return;
      if (!mounted || _cancelled) return;
      if (widget.session()?.userId != widget.userId ||
          _result!.documentId != widget.documentId) {
        throw const AiNotesException(
          'Your account or document changed\nReopen AI study notes',
        );
      }
      setState(() => _saving = true);
      await save(_result!.withSources(_batch.captureSources(_sources!)));
      await _connection!.close();
      if (mounted && !_cancelled) {
        // Retain the generation view throughout the route's outgoing fade.
        _cancelled = true;
        await _pop();
      }
    } on AiNotesCancelled {
      // Cancellation owns navigation; a late result cannot save or reopen UI.
    } catch (error) {
      if (mounted && !_cancelled) {
        setState(
          () =>
              _error =
                  error is AiNotesException
                      ? error.message
                      : _result != null
                      ? 'Your notes are ready but could not be saved\nTap retry to save them'
                      : widget.onSave == null
                      ? 'Could not read these images\nPlease try again'
                      : 'Could not create your notes\nPlease try again',
        );
      }
    } finally {
      if (mounted && !_cancelled) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
  }

  Future<List<String>> _recognize() => _batch.recognize(
    cancelled: () => _cancelled || widget.session()?.userId != widget.userId,
  );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _leave,
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(
            !_busy
                ? 'Add images'
                : widget.onSave == null
                ? 'Reading images'
                : 'AI study notes',
          ),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder:
                      (current, previous) => Stack(
                        alignment: Alignment.topCenter,
                        children: [...previous, if (current != null) current],
                      ),
                  child:
                      _busy
                          ? const AiNotesGeneratingView(
                            key: ValueKey('ai_notes_generating'),
                          )
                          : AiImageSelectionView(
                            key: const ValueKey('ai_notes_selection'),
                            paths: List.unmodifiable(_batch.paths),
                            adding: _adding,
                            glassesAvailable: Platform.isAndroid,
                            error: _error,
                            onSource:
                                (source) => _addingOperation = _add(source),
                            onRemove: (index) async {
                              final operation = _batch.remove(index);
                              setState(_reset);
                              await operation;
                            },
                            onMove:
                                (from, to) => setState(() {
                                  final path = _batch.paths.removeAt(from);
                                  _batch.paths.insert(to, path);
                                  _reset();
                                }),
                          ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child:
                    _busy
                        ? TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          onPressed: _saving ? null : _leave,
                          child: const Text('Cancel'),
                        )
                        : FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            shape: const StadiumBorder(),
                          ),
                          onPressed:
                              _batch.paths.isEmpty || _adding
                                  ? null
                                  : () {
                                    _operation = _generate();
                                  },
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 20,
                          ),
                          label: Text(
                            _result != null
                                ? 'Save notes'
                                : _error != null
                                ? 'Try again'
                                : widget.onSave == null
                                ? 'Use image text'
                                : 'Create study notes',
                          ),
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
