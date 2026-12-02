import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart'
    show MultiImagePickerOptions;
import 'package:permission_handler/permission_handler.dart';

import '../../config/ai_notes_config.dart';
import '../../data/ai_notes.dart';
import '../../data/capture_history.dart';
import '../../data/notebook_audio_recording.dart';
import '../../services/ai_image_batch.dart';
import '../../theme/app_theme.dart';
import '../../services/ai_notes_client.dart';
import '../../services/ai_notes_connection.dart';
import '../../services/glasses_capture_service.dart';
import '../../services/summarized_notes_store.dart';
import '../../services/notebook_audio_storage.dart';
import '../../services/notebook_audio_player.dart';
import '../../services/notebook_audio_service.dart';
import '../../services/remote_whisper_service.dart';
import '../../services/transcription_session_service.dart';
import '../notebook/notebook_audio_clip_row.dart';
import '../notebook/notebook_audio_sheet.dart';
import 'glasses_recording_host.dart';
import '../common/jm_sheet_navigation.dart';
import '../common/notebook_draggable_sheet.dart';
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
    this.sourcesBuilder,
    SummarizedNotesStore? notesStore,
  }) : notesStore = notesStore ?? LocalSummarizedNotesStore();
  final SummarizedNotesStore notesStore;
  final Widget Function(AiNotesScreen screen)? sourcesBuilder;
  final AiNotesSession? Function() session;
  bool _running = false;

  Future<void> run(
    BuildContext context, {
    required String documentId,
    bool isTextDocument = false,
    required String userId,
    required String title,
    required Future<void> Function(BuildContext, AiNotesResult) onSave,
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

    Future<void> showSummaries(BuildContext menu, BuildContext host) async {
      checkOwner();
      await pushJmSheetPage<void>(
        menu,
        (_) => SummarizedNotesSheet(
          userId: userId,
          documentId: documentId,
          store: notesStore,
          onAdd: (detail, result) async {
            checkOwner();
            await onSave(detail, result);
          },
          onAdded: () {
            if (!host.mounted || ModalRoute.isCurrentOf(host) != true) return;
            FocusManager.instance.primaryFocus?.unfocus();
            Navigator.of(host).pop();
          },
        ),
      );
    }

    final audioId = documentAudioId(documentId, isTextDocument: isTextDocument);
    Future<void> chooseSources(BuildContext menu, BuildContext host) async {
      var saved = false;
      final screen = AiNotesScreen(
        documentId: documentId,
        recordingNotebookId: audioId,
        isTextDocument: isTextDocument,
        userId: userId,
        title: title,
        session: session,
        onSave: (result) async {
          await saveGenerated(result);
          saved = true;
        },
      );
      await Navigator.of(
        context,
      ).push<void>(_fadeRoute((_) => sourcesBuilder?.call(screen) ?? screen));
      if (saved && menu.mounted) await showSummaries(menu, host);
    }

    Future<void> compare(BuildContext _) async {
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
                    notebookId: audioId,
                    pageText: const [],
                    selectOnly: true,
                  ),
                ),
          ),
        ),
      );
    }

    try {
      var opening = false;
      final failure = await showNotebookSheet<(Object, StackTrace)>(
        context,
        Builder(
          builder:
              (host) => NotebookDraggableSheet(
                panelKey: const ValueKey('summarize_notes_sheet'),
                handleKey: const ValueKey('summarize_notes_handle'),
                body: JmSheetNavigator(
                  initialBuilder: (menu) {
                    Widget option(
                      IconData icon,
                      String label,
                      Future<void> Function(BuildContext) open,
                    ) => NotebookMenuOption(
                      icon: Icon(icon),
                      title: label,
                      onTap: () async {
                        if (opening) return;
                        opening = true;
                        try {
                          checkOwner();
                          await open(menu);
                        } catch (error, stack) {
                          if (host.mounted &&
                              ModalRoute.of(host)?.isCurrent == true) {
                            Navigator.pop(host, (error, stack));
                          }
                        } finally {
                          opening = false;
                        }
                      },
                    );
                    return NotebookSettingsSheet(
                      title: 'Summarize Notes',
                      embedded: true,
                      children: [
                        option(
                          Icons.auto_awesome_outlined,
                          'Generate Study Notes',
                          (menu) => chooseSources(menu, host),
                        ),
                        option(
                          Icons.description_outlined,
                          'Summarize Notes',
                          (menu) => showSummaries(menu, host),
                        ),
                        option(
                          Icons.compare_arrows_rounded,
                          'AI Comparison',
                          compare,
                        ),
                      ],
                    );
                  },
                ),
              ),
        ),
      );
      if (failure != null) Error.throwWithStackTrace(failure.$1, failure.$2);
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
    this.recordingNotebookId,
    this.isTextDocument = false,
    this.audioStore,
    this.batch,
    this.clientFactory,
    this.endpoint,
  });
  final String documentId, userId, title;
  final AiNotesSession? Function() session;
  final Future<void> Function(AiNotesResult)? onSave;
  final String? recordingNotebookId;
  final bool isTextDocument;
  final NotebookAudioStore? audioStore;
  final AiImageBatch? batch;
  final AiNotesClient Function(Uri)? clientFactory;
  final Uri? endpoint;
  @override
  State<AiNotesScreen> createState() => _AiNotesScreenState();
}

typedef _SourceRef = ({String id, bool isAudio});

_SourceRef _imageRef(String path) => (id: path, isAudio: false);
_SourceRef _audioRef(String id) => (id: id, isAudio: true);

class _AiNotesScreenState extends State<AiNotesScreen> {
  late final _batch = widget.batch ?? AiImageBatch();
  final _picker = ImagePicker();
  late final _store = widget.audioStore ?? LocalNotebookAudioStore();
  final _queue = <_SourceRef>[];
  List<NotebookAudioRecording> _clips = [];
  bool _loadingClips = false;
  String? _loadError;
  bool get _combined => widget.recordingNotebookId != null;
  bool get _hasSources => _queue.isNotEmpty;
  NotebookAudioPlayerController? _player;

  @override
  void initState() {
    super.initState();
    _queue.addAll(_batch.paths.map(_imageRef));
    if (_combined) _loadClips();
  }

  Future<void> _loadClips() async {
    if (_loadingClips) return;
    setState(() {
      _loadingClips = true;
      _loadError = null;
    });
    try {
      final clips = await _store.load(widget.recordingNotebookId!);
      if (mounted) {
        setState(() {
          _clips = clips;
          final ids = clips.map((clip) => clip.id).toSet();
          _queue.removeWhere(
            (source) => source.isAudio && !ids.contains(source.id),
          );
          _reset();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadError = 'Could not load recordings');
    } finally {
      if (mounted) setState(() => _loadingClips = false);
    }
  }

  Future<void> _openAudio() async {
    if (_adding || _busy || _loadingClips) return;
    setState(() => _adding = true);
    try {
      await _player?.stop();
      if (!mounted) return;
      await GlassesRecordingHost.openAudioPanel(context, (connection) async {
        await showNotebookSheet<void>(
          context,
          NotebookAudioSheet(
            notebookId: widget.recordingNotebookId!,
            isTextDocument: widget.isTextDocument,
            connection: connection,
            store: _store,
            onRecorded: (clip) {
              if (!mounted || _cancelled) return;
              setState(() {
                _clips = [clip, ..._clips.where((item) => item.id != clip.id)];
                final source = _audioRef(clip.id);
                if (!_queue.contains(source)) _queue.add(source);
                _reset();
              });
            },
          ),
        );
      });
      if (mounted) await _loadClips();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open Audio. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  bool _previewBusy = false;
  Future<void> _preview(NotebookAudioRecording clip) async {
    if (_previewBusy || _busy || _adding) return;
    setState(() => _previewBusy = true);
    try {
      final player = _player ??= JustAudioNotebookAudioPlayerController();
      if (player.state.value.localPath == clip.localPath &&
          player.state.value.isPlaying) {
        await player.pause();
      } else {
        await player.load(
          localPath: clip.localPath,
          fallbackDuration: clip.duration,
        );
        if (mounted && !_busy && !_adding) await player.play();
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not play this recording');
    } finally {
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  void _toggleSource(_SourceRef source) {
    if (_busy || _adding) return;
    setState(() {
      if (!_queue.remove(source)) _queue.add(source);
      _reset();
    });
  }

  Widget _audioSection(Map<_SourceRef, int> positions) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              'Audio recordings',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          TextButton.icon(
            onPressed: _adding || _busy || _loadingClips ? null : _openAudio,
            style: TextButton.styleFrom(
              backgroundColor: AppColors.primarySoftOf(context),
              foregroundColor: Theme.of(context).colorScheme.onSurface,
            ),
            icon: const Icon(Icons.add),
            label: const Text('Add audio'),
          ),
        ],
      ),
      if (_loadingClips)
        const LinearProgressIndicator()
      else if (_loadError != null)
        TextButton(onPressed: _loadClips, child: Text('$_loadError · Retry'))
      else if (_clips.isEmpty)
        const Text('No recordings yet')
      else
        for (final clip in _clips)
          NotebookAudioClipRow(
            clip: clip,
            selecting: true,
            checked: positions.containsKey(_audioRef(clip.id)),
            selectionPosition: positions[_audioRef(clip.id)] ?? 0,
            preview:
                _player == null
                    ? _previewButton(clip, false)
                    : ValueListenableBuilder<NotebookAudioPlaybackState>(
                      valueListenable: _player!.state,
                      builder:
                          (_, state, __) => _previewButton(
                            clip,
                            state.localPath == clip.localPath &&
                                state.isPlaying,
                          ),
                    ),
            onTap:
                _adding || _busy
                    ? null
                    : () => _toggleSource(_audioRef(clip.id)),
          ),
    ],
  );

  Widget _previewButton(
    NotebookAudioRecording clip,
    bool playing,
  ) => IconButton(
    style: IconButton.styleFrom(
      backgroundColor: AppColors.primarySoftOf(context),
      foregroundColor: Theme.of(context).colorScheme.onSurface,
    ),
    tooltip:
        '${playing ? 'Pause' : 'Play'} ${clip.title} · '
        '${clip.duration.inMinutes}:${(clip.duration.inSeconds % 60).toString().padLeft(2, '0')}'
        '${clip.hasTranscript ? '' : ' · Transcription needed'}',
    onPressed: _previewBusy || _adding || _busy ? null : () => _preview(clip),
    icon: Icon(
      playing ? Icons.pause_circle_outline : Icons.play_circle_outline,
    ),
  );
  late final _androidGallery =
      ImagePickerAndroid()..useAndroidPhotoPicker = true;
  AiNotesClient? _client;
  AiNotesConnection? _connection;
  List<String>? _sources;
  AiNotesResult? _result;
  List<CaptureSource>? _preparedCaptures;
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
  bool _needsMoreSource = false;

  @override
  void dispose() {
    _cancelled = true;
    unawaited(_player?.dispose());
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
    _preparedCaptures = null;
    _result = null;
    _error = null;
    _needsMoreSource = false;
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
      final firstAdded = _batch.paths.length;
      await _batch.add(paths, source: source);
      if (mounted) {
        setState(() {
          _queue.addAll(_batch.paths.skip(firstAdded).map(_imageRef));
          _reset();
        });
      }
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
    if (_busy || _hasSources || _batch.paths.isNotEmpty || _adding) {
      final decision = _exitDecision = Completer<bool>();
      final discard = await showDialog<bool>(
        context: context,
        builder:
            (dialog) => AlertDialog(
              backgroundColor: AppColors.secondaryToolbarOf(dialog),
              surfaceTintColor: Colors.transparent,
              title: Text(
                _busy ? 'Stop generating notes?' : 'Leave AI study notes?',
              ),
              actions: [
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(dialog).colorScheme.onSurface,
                  ),
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('Keep working'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primarySoftOf(dialog),
                    foregroundColor: Theme.of(dialog).colorScheme.onSurface,
                  ),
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
    if (_busy || _adding || _loadingClips || !_hasSources) return;
    ({String title, String message, String action})? feedback;
    setState(() {
      _busy = true;
      _error = null;
      _needsMoreSource = false;
    });
    try {
      if (widget.session()?.userId != widget.userId) {
        throw const AiNotesException(
          'Your account changed\nReopen AI study notes',
        );
      }
      await _player?.stop();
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
      if (_queue.length > AiNotesConfig.maxImages) {
        throw const AiNotesException(
          'Choose up to 20 images and recordings in total.',
        );
      }
      if (_client == null && _result == null) {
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
        final captures = _preparedCaptures ??= await _prepareCaptures();
        _checkGenerationOwner();
        final generated = await _client!.summarize(
          documentId: widget.documentId,
          sources: captures.map((source) => source.text).toList(),
        );
        if (generated.needsMoreSource) throw const AiNotesInsufficientSource();
        _result = generated.withSources(captures);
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
      await save(_result!);
      await _connection!.close();
      if (mounted && !_cancelled) {
        // Retain the generation view throughout the route's outgoing fade.
        _cancelled = true;
        await _pop();
      }
    } on AiNotesCancelled {
      // Cancellation owns navigation; a late result cannot save or reopen UI.
    } on AiNotesInsufficientSource catch (error) {
      if (mounted && !_cancelled) {
        setState(() => _needsMoreSource = true);
        feedback = (
          title: 'More detail needed',
          message: error.message,
          action: 'Back to sources',
        );
      }
    } catch (error) {
      feedback = (
        title:
            _result != null
                ? 'Could not save your notes'
                : widget.onSave == null
                ? 'Could not read these images'
                : 'Could not create study notes',
        message:
            error is AiNotesException
                ? error.message
                : _result != null
                ? 'Your notes are ready. Tap Save notes to try again.'
                : 'Please try again.',
        action: 'OK',
      );
    } finally {
      if (mounted && !_cancelled) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
    if (feedback == null || !mounted || _cancelled) return;
    final decision = _exitDecision;
    if (decision != null && await decision.future) return;
    if (!mounted || _cancelled) return;
    final (:title, :message, :action) = feedback;
    await showDialog<void>(
      context: context,
      builder:
          (dialog) => AlertDialog(
            backgroundColor: AppColors.secondaryToolbarOf(dialog),
            surfaceTintColor: Colors.transparent,
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: Text(action),
              ),
            ],
          ),
    );
  }

  Future<List<CaptureSource>> _prepareCaptures() async {
    final selectedImages = [
      for (final source in _queue)
        if (!source.isAudio) source.id,
    ];
    _sources ??=
        selectedImages.isEmpty ? <String>[] : await _recognize(selectedImages);
    final images = {
      for (final image in _batch.captureSources(
        _sources!,
        imagePaths: selectedImages,
      ))
        image.path: image,
    };
    final clips = {for (final clip in _clips) clip.id: clip};
    final captures = <CaptureSource>[];
    final whisper =
        _queue.any(
              (source) => source.isAudio && !clips[source.id]!.hasTranscript,
            )
            ? RemoteWhisperTranscriptionService(
              configuration: TranscriptionSessionService().create,
            )
            : null;
    try {
      for (final source in _queue) {
        _checkGenerationOwner();
        if (!source.isAudio) {
          captures.add(images[source.id]!);
          continue;
        }
        var clip = clips[source.id]!;
        if (!clip.hasTranscript) {
          try {
            clip = await NotebookAudioRepository(
              store: _store,
              transcriptionService: whisper!,
            ).transcribe(clip);
            _checkGenerationOwner();
            _clips = [
              for (final item in _clips) item.id == clip.id ? clip : item,
            ];
          } on NotebookAudioTranscriptionFailure {
            _checkGenerationOwner();
            throw AiNotesException(
              'Could not transcribe "${clip.title}". Retry or deselect the recording.',
            );
          }
        }
        captures.add(
          CaptureSource(
            kind: 'audio',
            path: clip.localPath,
            text: clip.transcript!.trim(),
            capturedAt: clip.createdAt,
            durationSeconds: (clip.durationMilliseconds / 1000).ceil(),
          ),
        );
      }
    } finally {
      await whisper?.dispose();
    }
    _checkGenerationOwner();
    return captures;
  }

  void _checkGenerationOwner() {
    if (_cancelled) throw const AiNotesCancelled();
    if (widget.session()?.userId != widget.userId) {
      throw const AiNotesException(
        'Your account changed\nReopen AI study notes',
      );
    }
  }

  Future<List<String>> _recognize([List<String>? imagePaths]) =>
      _batch.recognize(
        imagePaths: imagePaths,
        cancelled:
            () => _cancelled || widget.session()?.userId != widget.userId,
      );

  @override
  Widget build(BuildContext context) {
    final positions = {for (final (i, source) in _queue.indexed) source: i + 1};
    final imagePositions = {
      for (final entry in positions.entries)
        if (!entry.key.isAudio) entry.key.id: entry.value,
    };
    final audioCount = positions.length - imagePositions.length;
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
                ? (_combined ? 'Generate Study Notes' : 'Add images')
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
                        children: [
                          for (final outgoing in previous)
                            IgnorePointer(child: outgoing),
                          if (current != null) current,
                        ],
                      ),
                  child:
                      _busy
                          ? const AiNotesGeneratingView(
                            key: ValueKey('ai_notes_generating'),
                          )
                          : AiImageSelectionView(
                            key: const ValueKey('ai_notes_selection'),
                            audioSection:
                                _combined ? _audioSection(positions) : null,
                            imagePositions: imagePositions,
                            onToggleImage:
                                (path) => _toggleSource(_imageRef(path)),
                            paths: List.unmodifiable(_batch.paths),
                            adding: _adding,
                            glassesAvailable: Platform.isAndroid,
                            error: _error,
                            onSource:
                                (source) => _addingOperation = _add(source),
                            onRemove: (index) async {
                              _queue.remove(_imageRef(_batch.paths[index]));
                              final operation = _batch.remove(index);
                              setState(_reset);
                              await operation;
                            },
                            onMove:
                                (from, to) => setState(() {
                                  final path = _batch.paths.removeAt(from);
                                  _batch.paths.insert(to, path);
                                  _queue.insert(to, _queue.removeAt(from));
                                  _reset();
                                }),
                          ),
                ),
              ),
              if (_combined && !_busy)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      const Expanded(child: Text('Selected sources')),
                      Flexible(
                        child: Text(
                          '${imagePositions.length} ${imagePositions.length == 1 ? 'image' : 'images'} · $audioCount ${audioCount == 1 ? 'recording' : 'recordings'}',
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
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
                          key: const ValueKey('study_notes_generate'),
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                _combined
                                    ? AppColors.primarySoftOf(context)
                                    : null,
                            foregroundColor:
                                _combined
                                    ? Theme.of(context).colorScheme.onSurface
                                    : null,
                            minimumSize: const Size.fromHeight(56),
                            shape: const StadiumBorder(),
                          ),
                          onPressed:
                              !_hasSources ||
                                      _adding ||
                                      _loadingClips ||
                                      _needsMoreSource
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
                                : _combined
                                ? 'Generate Study Notes'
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
