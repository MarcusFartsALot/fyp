import '../common/jm_bottom_sheet.dart';
import '../common/jm_surface_card.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../config/ai_notes_config.dart';
import '../../data/ai_notes.dart';
import '../../data/capture_history.dart';
import '../../data/notebook_audio_recording.dart';
import '../../services/ai_image_batch.dart';
import '../../services/ai_notes_client.dart';
import '../../services/ai_notes_connection.dart';
import '../../services/glasses_capture_service.dart';
import '../../services/summarized_notes_store.dart';
import '../notebook/notebook_ai_sheet.dart';
import '../notebook/notebook_tool_sheets.dart';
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
          builder:
              (sheet) => NotebookSettingsSheet(
                title: 'AI study notes',
                children: [
                  JMSurfaceCard(
                    padding: EdgeInsets.zero,
                    onTap: () => Navigator.pop(sheet, 'images'),
                    child: const ListTile(
                      leading: JMIconBadge(icon: Icons.photo_library_outlined),
                      title: Text('From images'),
                      subtitle: Text('Take photos or choose up to 20 images'),
                      trailing: Icon(Icons.chevron_right),
                    ),
                  ),
                  const SizedBox(height: 12),
                  JMSurfaceCard(
                    padding: EdgeInsets.zero,
                    onTap: () => Navigator.pop(sheet, 'summaries'),
                    child: const ListTile(
                      leading: JMIconBadge(icon: Icons.description_outlined),
                      title: Text('Summarized Notes'),
                      subtitle: Text('Review and add saved notes'),
                      trailing: Icon(Icons.chevron_right),
                    ),
                  ),
                  const SizedBox(height: 12),
                  JMSurfaceCard(
                    padding: EdgeInsets.zero,
                    onTap: () => Navigator.pop(sheet, 'audio'),
                    child: const ListTile(
                      leading: JMIconBadge(icon: Icons.mic_none_rounded),
                      title: Text('Choose from recordings'),
                      trailing: Icon(Icons.chevron_right),
                    ),
                  ),
                ],
              ),
        );
        if (choice == null || !context.mounted) return;
        checkOwner();
        if (choice == 'summaries') {
          await showSummaries();
          continue;
        }
        if (choice == 'audio') {
          final jobId = const Uuid().v4();
          var saved = false;
          Future<void> saveAudio(
            String notes,
            List<NotebookAudioRecording> selectedClips,
          ) async {
            await saveGenerated(
              AiNotesResult(
                jobId: jobId,
                documentId: documentId,
                markdown: notes,
                sourceCount: selectedClips.length,
                modelUsed:
                    selectedClips.isEmpty ? null : 'BART (audio service)',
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
  final Future<void> Function(AiNotesResult) onSave;
  final AiImageBatch? batch;
  final AiNotesClient Function(Uri)? clientFactory;
  final Uri? endpoint;
  @override
  State<AiNotesScreen> createState() => _AiNotesScreenState();
}

class _AiNotesScreenState extends State<AiNotesScreen> {
  late final _batch = widget.batch ?? AiImageBatch();
  final _picker = ImagePicker();
  AiNotesClient? _client;
  AiNotesConnection? _connection;
  List<String>? _sources;
  AiNotesResult? _result;
  AiNotesProgress _progress = const AiNotesProgress('connecting');
  Future<void>? _operation;
  Future<void>? _addingOperation;
  bool _busy = false,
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
    unawaited(_client?.close() ?? Future<void>.value());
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
    unawaited(_client?.close() ?? Future<void>.value());
    _client = null;
    _sources = null;
    _result = null;
    _error = null;
  }

  Future<void> _add(String source) async {
    if (_busy || _adding || _batch.paths.length >= 20) return;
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
        paths = (await _picker.pickMultiImage()).map((p) => p.path).toList();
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

  Future<void> _leave() async {
    if (_leaving || (_progress.stage == 'saving' && _busy)) return;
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
    unawaited(_client?.close() ?? Future<void>.value());
    await _pop();
  }

  Future<void> _pop() async {
    if (!mounted) return;
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  void _setProgress(AiNotesProgress progress) {
    if (!mounted || _cancelled) return;
    final savingChanged =
        (_progress.stage == 'saving') != (progress.stage == 'saving');
    _progress = progress;
    if (savingChanged) setState(() {});
  }

  Future<void> _generate() async {
    if (_busy || _adding || _batch.paths.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = const AiNotesProgress('connecting');
    });
    try {
      if (widget.session()?.userId != widget.userId) {
        throw const AiNotesException(
          'Your account changed\nReopen AI study notes',
        );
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
        _sources ??= await _batch.recognize(
          cancelled:
              () => _cancelled || widget.session()?.userId != widget.userId,
          onProgress:
              (done, total) => _setProgress(
                AiNotesProgress('reading', completed: done, total: total),
              ),
        );
        if (_cancelled) throw const AiNotesCancelled();
        _result = await _client!.summarize(
          documentId: widget.documentId,
          title: widget.title,
          sources: _sources!,
          onProgress: _setProgress,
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
      _setProgress(const AiNotesProgress('saving'));
      await widget.onSave(
        _result!.withSources(_batch.captureSources(_sources!)),
      );
      await _client!.close();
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
                      : 'Could not create your notes\nPlease try again',
        );
      }
    } finally {
      if (mounted && !_cancelled) setState(() => _busy = false);
    }
  }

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
          title: Text(_busy ? 'AI study notes' : 'Add images'),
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
                          onPressed:
                              _progress.stage == 'saving' ? null : _leave,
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
