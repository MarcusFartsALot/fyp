import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:record/record.dart' show InputDevice;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../data/notebook_audio_recording.dart';
import '../../services/audio_transcription_service.dart';
import '../../services/audio_input_service.dart';
import '../../data/audio_source.dart';
import '../../services/transcription_session_service.dart';
import '../../services/remote_whisper_service.dart';
import '../../services/source_notebook_audio_recorder.dart';
import '../../services/notebook_audio_player.dart';
import '../../services/notebook_audio_service.dart';
import '../../services/notebook_audio_storage.dart';
import '../../theme/app_theme.dart';
import '../common/jm_surface_card.dart';
import '../pages/glasses_camera_widgets.dart';

enum _AudioClipAction { rename, delete }

/// Connects an already-open panel to the app's capture-button listener.
class AudioPanelConnection {
  AudioPanelConnection(this.acquire, this.refreshListener);
  final VoidCallback refreshListener;
  final Future<VoidCallback> Function() acquire;
  bool preferGlasses = false;
  Future<bool> Function()? startFromHold;
}

/// Device-local recording, playback, and Whisper transcription panel for a
/// Notebook. The panel deliberately has only Pages and Audio destinations.
class NotebookAudioSheet extends StatefulWidget {
  const NotebookAudioSheet({
    super.key,
    required this.notebookId,
    this.onPagesPressed,
    this.connection,
    this.isTextDocument = false,
    this.startRecording = false,
    this.glassesHoldReceived = false,
    this.store,
    this.transcriptionService,
    this.recorder,
    this.player,
  });

  final String notebookId;
  final bool isTextDocument;
  final bool startRecording;
  final bool glassesHoldReceived;
  final VoidCallback? onPagesPressed;
  final AudioPanelConnection? connection;

  /// Optional dependencies keep the widget deterministic in tests.
  final NotebookAudioStore? store;
  final JMAudioTranscriptionService? transcriptionService;
  final NotebookAudioRecorderDriver? recorder;
  final NotebookAudioPlayerController? player;

  @override
  State<NotebookAudioSheet> createState() => _NotebookAudioSheetState();
}

class _NotebookAudioSheetState extends State<NotebookAudioSheet>
    with WidgetsBindingObserver {
  late final NotebookAudioRecorderDriver _recorder =
      widget.recorder ?? SourceNotebookAudioRecorder();
  SourceNotebookAudioRecorder? get _sourceRecorder =>
      _recorder is SourceNotebookAudioRecorder ? _recorder : null;
  final _transcriptScroll = ScrollController();
  late final NotebookAudioStore _store;
  late final JMAudioTranscriptionService _transcriptionService;
  late final NotebookAudioRepository _repository;
  late final NotebookAudioCaptureService _captureService;
  late final NotebookAudioPlayerController _player;
  late final bool _ownsTranscriptionService;
  late final bool _ownsPlayer;

  List<NotebookAudioRecording> _recordings = const [];
  NotebookAudioRecording? _selectedRecording;
  Timer? _recordingTicker;
  JMLiveAudioTranscriptionSession? _liveTranscriptionSession;
  StreamSubscription<Uint8List>? _liveAudioSubscription;
  StreamSubscription<String>? _livePartialSubscription;
  String _liveTranscript = '';
  String? _liveTranscriptionWarning;
  String? _captureFailure;
  bool _whisperFailed = false;
  bool _recordingWithoutLiveTranscript = false;
  VoidCallback? _releaseDevice;
  bool _isLoading = true;
  bool _isRecordBusy = false;
  String? _recordError;
  String? _glassesSetupMessage;
  late bool _useReceivedHold = widget.glassesHoldReceived;
  bool _startingGlasses = false;
  int _stopButtonRequest = 0;
  bool _isTranscribing = false;
  bool _isDisposing = false;
  Future<void>? _recordingOperation;
  String? _loadError;
  double _playbackSpeed = 1;
  double _playbackVolume = 1;

  Timer? _inputTimer;
  bool _checkingInputs = false;
  bool _glassesConnected = false;
  bool _bluetoothConnected = false;
  InputDevice? _externalMic;

  Future<void> _refreshInputs() async {
    final recorder = _sourceRecorder;
    if (recorder == null ||
        _checkingInputs ||
        _isRecordBusy ||
        _isRecording ||
        _isDisposing ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      return;
    }
    _checkingInputs = true;
    try {
      var microphone = _externalMic;
      var bluetooth = _bluetoothConnected;
      var glasses = _glassesConnected;
      try {
        final route = await PhoneAudioService.bluetoothRoute();
        microphone = route.microphone;
        bluetooth = route.connected;
      } on Exception {
        /* Audio routing may be unavailable on this platform. */
      }
      try {
        glasses = await GlassesAudioService.isConnected();
      } on Exception {
        /* DAT is available in supported Android builds. */
      }
      if (!mounted ||
          _isDisposing ||
          _isRecordBusy ||
          _isRecording ||
          _useReceivedHold) {
        return;
      }
      if (_externalMic?.id == microphone?.id &&
          _externalMic?.label == microphone?.label &&
          _bluetoothConnected == bluetooth &&
          _glassesConnected == glasses) {
        return;
      }
      setState(() {
        if (recorder.source == AudioSourceType.bluetooth &&
            microphone?.id != recorder.bluetoothDevice?.id) {
          recorder.source = AudioSourceType.phone;
        }
        _externalMic = microphone;
        recorder.bluetoothDevice = microphone;
        _bluetoothConnected = bluetooth;
        _glassesConnected = glasses;
      });
    } finally {
      _checkingInputs = false;
    }
  }

  bool get _isRecording => _captureService.isRecording;

  Duration get _recordingElapsed {
    return _captureService.elapsed;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_useReceivedHold || widget.connection?.preferGlasses == true) {
      _sourceRecorder?.source = AudioSourceType.glasses;
    }
    widget.connection?.startFromHold = _startFromHold;
    _store = widget.store ?? LocalNotebookAudioStore();
    _ownsTranscriptionService = widget.transcriptionService == null;
    _transcriptionService =
        widget.transcriptionService ??
        RemoteWhisperTranscriptionService(
          configuration: TranscriptionSessionService().create,
        );
    _repository = NotebookAudioRepository(
      store: _store,
      transcriptionService: _transcriptionService,
    );
    _captureService = NotebookAudioCaptureService(
      store: _store,
      recorder: _recorder,
    );
    if (_sourceRecorder != null) {
      unawaited(_refreshInputs());
      _inputTimer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => unawaited(_refreshInputs()),
      );
    }
    _ownsPlayer = widget.player == null;
    _player = widget.player ?? JustAudioNotebookAudioPlayerController();
    unawaited(
      _loadRecordings().then((_) {
        if (mounted && (widget.startRecording || _useReceivedHold)) {
          _beginRecordingToggle();
        }
      }),
    );
  }

  @override
  void dispose() {
    _isDisposing = true;
    _inputTimer?.cancel();
    widget.connection?.startFromHold = null;
    if (_startingGlasses || _useReceivedHold) {
      unawaited(GlassesAudioService.cancelButton().catchError((Object _) {}));
    }
    WidgetsBinding.instance.removeObserver(this);
    _transcriptScroll.dispose();
    _recordingTicker?.cancel();
    unawaited(_disposeCaptureAndTranscription().whenComplete(_endDeviceUse));
    if (_ownsPlayer) {
      unawaited(_player.dispose());
    } else {
      unawaited(_player.stop());
    }
    super.dispose();
  }

  Future<void> _disposeCaptureAndTranscription() async {
    final recordingOperation = _recordingOperation;
    if (recordingOperation != null) {
      try {
        await recordingOperation;
      } on Object {
        // The active operation already reports a user-safe error.
      }
    }
    try {
      await _captureService.dispose();
    } on Object {
      // The sheet is already closing; continue releasing Whisper resources.
    }
    await _liveAudioSubscription?.cancel();
    final liveSession = _liveTranscriptionSession;
    if (liveSession != null) {
      try {
        await liveSession.stop();
      } on Object {
        // Best-effort shutdown; the owned service releases the model below.
      }
    }
    await _livePartialSubscription?.cancel();

    final transcriptionService = _transcriptionService;
    if (_ownsTranscriptionService &&
        transcriptionService is JMDisposableAudioTranscriptionService) {
      await (transcriptionService as JMDisposableAudioTranscriptionService)
          .dispose();
    }
  }

  Future<void> _loadRecordings() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    try {
      final recordings = await _repository.list(widget.notebookId);
      if (!mounted) return;
      setState(() {
        _recordings = recordings;
        final selectedId = _selectedRecording?.id;
        if (selectedId != null) {
          _selectedRecording =
              recordings
                  .where((recording) => recording.id == selectedId)
                  .firstOrNull;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _loadError = 'Could not load this notebook\'s audio');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _startFromHold() async {
    if (!mounted ||
        _isDisposing ||
        _isRecordBusy ||
        _isRecording ||
        _sourceRecorder == null) {
      return false;
    }
    setState(() {
      _sourceRecorder!.source = AudioSourceType.glasses;
      _selectedRecording = null;
    });
    unawaited(_player.stop());
    final operation = _toggleRecording();
    _recordingOperation = operation;
    await operation;
    return true;
  }

  void _endDeviceUse() {
    _releaseDevice?.call();
    _releaseDevice = null;
  }

  Future<void> _toggleRecording() async {
    if (_isRecordBusy) return;
    final wasRecording = _isRecording;
    setState(() {
      _isRecordBusy = true;
      _recordError = null;
    });
    try {
      if (_isRecording) {
        _stopButtonRequest++;
        final completed = await _stopRecordingAndFinalizeTranscript();
        final recording = completed.recording;
        _recordingTicker?.cancel();
        if (!mounted) return;
        setState(() {
          if (_captureFailure != null) _recordError = completed.message;
          _recordings = <NotebookAudioRecording>[
            recording,
            ..._recordings.where((item) => item.id != recording.id),
          ];
        });
        _showMessage(completed.message);
        if (widget.glassesHoldReceived &&
            ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      } else {
        _releaseDevice = await widget.connection?.acquire();
        if (_isDisposing) return;
        _useReceivedHold = false;
        _startingGlasses = _sourceRecorder?.source == AudioSourceType.glasses;
        try {
          await _startRecording();
        } finally {
          if (_startingGlasses &&
              (!_captureService.isRecording || _isDisposing)) {
            await GlassesAudioService.cancelButton().catchError((Object _) {});
          }
          _startingGlasses = false;
        }
        if (!mounted) return;
        if (_sourceRecorder?.source == AudioSourceType.glasses) {
          unawaited(_waitForGlassesStop());
        }
        setState(() {});
        _recordingTicker?.cancel();
        _recordingTicker = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() {});
        });
      }
    } catch (error) {
      final message = switch (error) {
        NotebookAudioPermissionException() => error.toString(),
        AudioTranscriptionException() => error.message,
        FormatException() => error.message,
        PlatformException() =>
          error.message ?? 'Audio input unavailable (${error.code}).',
        _ =>
          wasRecording
              ? 'Could not stop the audio recording'
              : 'Could not start the audio recording',
      };
      if (mounted) setState(() => _recordError = message);
      if (wasRecording) _showMessage(message);
    } finally {
      if (!_isRecording) _endDeviceUse();
      if (wasRecording && !_isRecording) {
        _recordingTicker?.cancel();
      }
      if (mounted) {
        setState(() {
          _isRecordBusy = false;
          _glassesSetupMessage = null;
        });
      }
    }
  }

  Future<void> _waitForGlassesStop() async {
    final request = ++_stopButtonRequest;
    try {
      await GlassesAudioService.waitForStopButton();
    } on Exception {
      if (mounted &&
          !_isDisposing &&
          request == _stopButtonRequest &&
          _isRecording) {
        _showMessage('Glasses button unavailable. Tap Stop to save this clip.');
      }
      return;
    }
    if (mounted &&
        !_isDisposing &&
        request == _stopButtonRequest &&
        _isRecording &&
        !_isRecordBusy) {
      _beginRecordingToggle();
    }
  }

  void _beginRecordingToggle() {
    final operation = _toggleRecording();
    _recordingOperation = operation;
    unawaited(operation);
  }

  Future<void> _togglePause() async {
    if (_isRecordBusy || !_isRecording) return;
    setState(() => _isRecordBusy = true);
    try {
      if (_captureService.isPaused) {
        await _captureService.resume();
        if (_sourceRecorder?.source == AudioSourceType.glasses) {
          unawaited(_waitForGlassesStop());
        }
      } else {
        _stopButtonRequest++;
        await _captureService.pause();
      }
    } catch (_) {
      _showMessage(
        'Could not change recording state. Stop and save this clip before retrying.',
      );
    } finally {
      if (mounted) setState(() => _isRecordBusy = false);
    }
  }

  Future<void> _registerGlasses() async {
    if (_isRecordBusy) return;
    setState(() {
      _isRecordBusy = true;
      _recordError = null;
      _glassesSetupMessage = 'Checking registration with Meta AI…';
    });
    try {
      _releaseDevice = await widget.connection?.acquire();
      if (_isDisposing) return;
      await GlassesAudioService.register();
      if (mounted) _showMessage(await GlassesAudioService.status());
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () =>
              _recordError =
                  error.message ?? 'Registration failed (${error.code}).',
        );
      }
    } on MissingPluginException {
      if (mounted) {
        setState(
          () =>
              _recordError =
                  'Install the Android debug APK to use glasses audio.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _recordError =
                  'Could not check glasses registration. Open Meta AI and try again.',
        );
      }
    } finally {
      _endDeviceUse();
      if (mounted) {
        setState(() {
          _isRecordBusy = false;
          _glassesSetupMessage = null;
        });
      }
    }
  }

  void _beginPause() {
    final operation = _togglePause();
    _recordingOperation = operation;
    unawaited(operation);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused &&
        _glassesSetupMessage == null &&
        _isRecording &&
        !_captureService.isPaused &&
        _captureService.supportsPause) {
      _beginPause();
    }
  }

  void _saveAndView() {
    final operation = () async {
      await _toggleRecording();
      if (mounted && !_isRecording && _recordings.isNotEmpty) {
        setState(() {
          _selectedRecording = _recordings.first;
        });
      }
    }();
    _recordingOperation = operation;
    unawaited(operation);
  }

  void _showGlassesSetup(String message) {
    if (mounted && _sourceRecorder?.source == AudioSourceType.glasses) {
      setState(() => _glassesSetupMessage = message);
    }
  }

  Future<void> _startRecording() async {
    _liveTranscript = '';
    _liveTranscriptionWarning = null;
    _captureFailure = null;
    _whisperFailed = false;
    _recordingWithoutLiveTranscript = false;

    final liveTranscriptionService =
        _transcriptionService is JMLiveAudioTranscriptionService
            ? _transcriptionService as JMLiveAudioTranscriptionService
            : null;
    if (liveTranscriptionService == null ||
        !_captureService.supportsLiveStreaming) {
      _showGlassesSetup('Checking the glasses connection and microphone…');
      await _captureService.start(widget.notebookId);
      if (_isDisposing && _captureService.isRecording) {
        await _captureService.cancel();
      }
      return;
    }

    JMLiveAudioTranscriptionSession? session;
    try {
      // Establish the computer connection before opening the microphone.
      _showGlassesSetup('Connecting to Whisper for live transcription…');
      await liveTranscriptionService.prepareLiveTranscription();
      if (_isDisposing) return;
      final startedSession = await liveTranscriptionService
          .startLiveTranscription(language: 'auto');
      if (_isDisposing) {
        await startedSession.stop();
        return;
      }
      session = startedSession;
      _liveTranscriptionSession = startedSession;
      _livePartialSubscription = startedSession.partials.listen(
        (text) {
          final normalized = text.trim();
          if (normalized.isEmpty) return;
          _liveTranscript = normalized;
          if (mounted) setState(() {});
          if (_transcriptScroll.hasClients &&
              _transcriptScroll.position.extentAfter < 100) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _transcriptScroll.hasClients) {
                _transcriptScroll.animateTo(
                  _transcriptScroll.position.maxScrollExtent,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                );
              }
            });
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          _handleLiveTranscriptionError(error);
        },
      );

      _showGlassesSetup('Checking the glasses connection and microphone…');
      final pcm16Stream = await _captureService.startLive(widget.notebookId);
      if (_isDisposing) {
        await _captureService.cancel();
        await _discardLiveSession(startedSession);
        return;
      }
      _liveAudioSubscription = pcm16Stream.listen(
        (chunk) {
          if (_whisperFailed) return;
          try {
            startedSession.addAudio(chunk);
          } catch (error) {
            _handleLiveTranscriptionError(error);
          }
        },
        onError:
            (Object error, StackTrace stackTrace) =>
                _handleCaptureFailure(error),
      );
    } on NotebookAudioPermissionException {
      await _discardLiveSession(session);
      rethrow;
    } on Object catch (error) {
      if (_captureService.isRecording) await _captureService.cancel();
      await _discardLiveSession(session);
      if (_isDisposing) return;
      if (session != null) rethrow; // The input failed after Whisper connected.
      _recordingWithoutLiveTranscript = true;
      _liveTranscriptionWarning =
          error is AudioTranscriptionException
              ? 'Recording audio only. ${error.message}'
              : 'Recording audio only. Live transcription is unavailable.';
      // Recording must remain usable even when model setup or live inference
      // fails. The saved clip can still use file transcription afterward.
      _showGlassesSetup('Checking the glasses connection and microphone…');
      final stream = await _captureService.startLive(widget.notebookId);
      _liveAudioSubscription = stream.listen(
        (_) {},
        onError: (Object error) => _handleCaptureFailure(error),
      );
      _showMessage(
        'Live transcription is unavailable; Audio will still be recorded',
      );
    }
  }

  Future<_CompletedAudioCapture> _stopRecordingAndFinalizeTranscript() async {
    NotebookAudioRecording? recording;
    var finalTranscript = _liveTranscript;
    Object? captureError;
    try {
      recording = await _captureService.stop();
    } catch (error) {
      captureError = error;
    }

    // Capture.stop() drains and closes the PCM stream before returning, so all
    // queued microphone chunks have already reached Whisper at this point.
    final session = _liveTranscriptionSession;
    if (session != null) {
      try {
        final transcript = (await session.stop()).trim();
        if (transcript.isNotEmpty) finalTranscript = transcript;
      } catch (error) {
        _handleLiveTranscriptionError(error, notify: false);
      }
    }
    _liveAudioSubscription = null;
    _livePartialSubscription = null;
    _liveTranscriptionSession = null;

    if (captureError != null || recording == null) throw captureError!;

    var savedRecording = recording;
    if (finalTranscript.trim().isNotEmpty) {
      try {
        savedRecording = await _repository.saveTranscript(
          recording,
          finalTranscript,
        );
      } on Object {
        _liveTranscriptionWarning =
            'The audio was saved, but its live transcript was not';
      }
    }

    final message =
        _captureFailure != null
            ? "Capture interrupted. ${_captureFailure!} Clip saved."
            : savedRecording.hasTranscript
            ? _liveTranscriptionWarning != null
                ? 'Audio saved with the received transcript; transcription was interrupted'
                : 'Audio and live transcript saved'
            : _recordingWithoutLiveTranscript ||
                _liveTranscriptionWarning != null
            ? 'Audio saved; open the clip to transcribe it'
            : 'Audio saved; no speech was detected for a live transcript';
    _liveTranscript = '';
    _liveTranscriptionWarning = null;
    _recordingWithoutLiveTranscript = false;
    return _CompletedAudioCapture(savedRecording, message);
  }

  Future<void> _discardLiveSession(
    JMLiveAudioTranscriptionSession? session,
  ) async {
    await _liveAudioSubscription?.cancel();
    await _livePartialSubscription?.cancel();
    if (session != null) {
      try {
        if (session is RemoteWhisperSession) {
          await session.abort();
        } else {
          await session.stop();
        }
      } on Object {
        // The caller is already falling back to ordinary WAV recording.
      }
    }
    _liveAudioSubscription = null;
    _livePartialSubscription = null;
    _liveTranscriptionSession = null;
  }

  void _handleLiveTranscriptionError(Object error, {bool notify = true}) {
    if (_whisperFailed || _captureFailure != null) return;
    _whisperFailed = true;
    final reason =
        error is AudioTranscriptionException
            ? error.message
            : 'The Whisper connection was interrupted.';
    _liveTranscriptionWarning = '$reason Audio capture continues.';
    if (mounted && !_isDisposing) {
      setState(() {});
      if (notify) _showMessage(_liveTranscriptionWarning!);
    }
  }

  Future<void> _handleCaptureFailure(Object error) async {
    if (_captureFailure != null || _isDisposing || !mounted) return;
    final reason = error is PlatformException ? error.message : null;
    setState(() {
      _captureFailure = reason ?? 'The microphone stream was interrupted.';
      _liveTranscriptionWarning = _captureFailure;
    });
    // An input error may arrive while start/resume is still completing.
    // Finalize through the usual Stop path so the listener lease is released.
    final pending = _recordingOperation;
    if (_isRecordBusy && pending != null) await pending;
    if (mounted &&
        !_isDisposing &&
        _captureFailure != null &&
        _isRecording &&
        !_isRecordBusy) {
      _beginRecordingToggle();
    }
  }

  Future<void> _togglePlayback(NotebookAudioRecording recording) async {
    try {
      var playback = _player.state.value;
      if (playback.localPath != recording.localPath) {
        await _player.load(
          localPath: recording.localPath,
          fallbackDuration: recording.duration,
        );
        playback = _player.state.value;
      }
      if (playback.isPlaying) {
        await _player.pause();
      } else {
        await _player.play();
      }
    } catch (_) {
      _showMessage('Could not play this recording inside J&M Notes');
    }
  }

  Future<void> _seekPlayback(
    NotebookAudioRecording recording,
    Duration position,
  ) async {
    try {
      if (_player.state.value.localPath != recording.localPath) {
        await _player.load(
          localPath: recording.localPath,
          fallbackDuration: recording.duration,
        );
      }
      await _player.seek(position);
    } catch (_) {
      _showMessage('Could not seek in this recording');
    }
  }

  Future<void> _copyTranscript(NotebookAudioRecording recording) async {
    final transcript = recording.transcript?.trim();
    if (transcript == null || transcript.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: transcript));
    _showMessage('Transcript copied');
  }

  Future<void> _transcribeSelected() async {
    final recording = _selectedRecording;
    if (recording == null || _isTranscribing) return;
    setState(() => _isTranscribing = true);
    try {
      final updated = await _repository.transcribe(recording, language: 'auto');
      if (!mounted) return;
      setState(() {
        _selectedRecording = updated;
        _recordings = _recordings
            .map((item) => item.id == updated.id ? updated : item)
            .toList(growable: false);
      });
    } on NotebookAudioTranscriptionFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _selectedRecording = error.recording;
        _recordings = _recordings
            .map(
              (item) => item.id == error.recording.id ? error.recording : item,
            )
            .toList(growable: false);
      });
      _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _isTranscribing = false);
    }
  }

  Future<void> _handleClipAction(_AudioClipAction action) async {
    final recording = _selectedRecording;
    if (recording == null) return;
    switch (action) {
      case _AudioClipAction.rename:
        await _renameRecording(recording);
      case _AudioClipAction.delete:
        await _deleteRecording(recording);
    }
  }

  Future<void> _renameRecording(NotebookAudioRecording recording) async {
    final controller = TextEditingController(text: recording.title);
    final title = await showDialog<String>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Rename audio clip'),
            content: TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Clip name'),
              onSubmitted: (value) => Navigator.pop(dialogContext, value),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, controller.text),
                child: const Text('Save'),
              ),
            ],
          ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty || !mounted) return;
    final updated = await _repository.rename(recording, title);
    if (!mounted) return;
    setState(() {
      _selectedRecording = updated;
      _recordings = _recordings
          .map((item) => item.id == updated.id ? updated : item)
          .toList(growable: false);
    });
  }

  Future<void> _deleteRecording(NotebookAudioRecording recording) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Delete audio clip?'),
            content: const Text(
              'This removes the device recording and its transcript',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Delete'),
              ),
            ],
          ),
    );
    if (confirmed != true || !mounted) return;
    if (_player.state.value.localPath == recording.localPath) {
      await _player.stop();
    }
    await _repository.delete(recording);
    if (!mounted) return;
    setState(() {
      _recordings = _recordings
          .where((item) => item.id != recording.id)
          .toList(growable: false);
      _selectedRecording = null;
    });
  }

  void _closeThen(VoidCallback action) {
    unawaited(_player.stop());
    Navigator.of(context).pop();
    action();
  }

  void _returnToAudioList() {
    unawaited(_player.stop());
    setState(() => _selectedRecording = null);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.glassesHoldReceived || !_isRecording,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop &&
          widget.glassesHoldReceived &&
          _isRecording &&
          !_isRecordBusy) {
        _beginRecordingToggle();
      }
    },
    child: SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: _isRecording ? .92 : .82,
        alignment: Alignment.bottomCenter,
        child: JMSurfaceCard(
          key: const ValueKey('notebook_audio_sheet'),
          margin: EdgeInsets.zero,
          padding: EdgeInsets.zero,
          radius: AppRadii.sheet,
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.strongBorderOf(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (_selectedRecording == null)
                _buildListHeader()
              else
                _buildDetailHeader(_selectedRecording!),
              Divider(height: 1, color: AppColors.borderOf(context)),
              Expanded(
                child:
                    _selectedRecording == null
                        ? _buildRecordingList()
                        : _buildRecordingDetail(_selectedRecording!),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _buildListHeader() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 8, 4),
        child: Row(
          children: [
            if (_sourceRecorder case final recorder?)
              _inputMenu(recorder)
            else
              const SizedBox(width: 48),
            Expanded(
              child: Text(
                widget.isTextDocument ? 'Audio' : 'Recordings & Transcripts',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              key: const ValueKey('notebook_audio_close'),
              tooltip:
                  widget.glassesHoldReceived && _isRecording
                      ? 'Stop and save'
                      : 'Close audio',
              onPressed:
                  widget.glassesHoldReceived && _isRecording
                      ? (_isRecordBusy ? null : _beginRecordingToggle)
                      : () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
      if (widget.isTextDocument && widget.onPagesPressed != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: _AudioModeSelector(
            onPagesPressed: () => _closeThen(widget.onPagesPressed!),
          ),
        ),
    ],
  );

  Widget _buildDetailHeader(NotebookAudioRecording recording) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
    child: Row(
      children: [
        IconButton(
          key: const ValueKey('notebook_audio_detail_back'),
          tooltip: 'Back to audio clips',
          onPressed: _returnToAudioList,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        Expanded(
          child: Text(
            recording.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (widget.isTextDocument)
          IconButton(
            tooltip: 'Search transcript',
            onPressed: () => _searchTranscript(recording),
            icon: const Icon(Icons.search),
          ),
        PopupMenuButton<_AudioClipAction>(
          key: const ValueKey('notebook_audio_more'),
          tooltip: 'Audio clip options',
          onSelected: _handleClipAction,
          itemBuilder:
              (_) => const [
                PopupMenuItem(
                  value: _AudioClipAction.rename,
                  child: Text('Rename'),
                ),
                PopupMenuItem(
                  value: _AudioClipAction.delete,
                  child: Text('Delete'),
                ),
              ],
          icon: const Icon(Icons.more_horiz_rounded),
        ),
      ],
    ),
  );

  Widget _buildRecordingList() {
    final setup = _glassesSetupMessage;
    if (setup != null) {
      return GlassesCameraStatus(connecting: true, message: setup);
    }
    if (_isRecording) return _buildLiveRecordingCard();
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 36),
              const SizedBox(height: 12),
              Text(_loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _loadRecordings,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder:
          (context, bounds) => Column(
            children: [
              Expanded(
                child:
                    _recordings.isEmpty
                        ? _buildEmptyAudioState()
                        : ListView.separated(
                          key: const ValueKey('notebook_audio_list'),
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                          itemCount: _recordings.length,
                          separatorBuilder:
                              (_, __) => Divider(
                                height: 1,
                                color: AppColors.borderOf(context),
                              ),
                          itemBuilder: (context, index) {
                            final recording = _recordings[index];
                            return ListTile(
                              key: ValueKey('notebook_audio_${recording.id}'),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 5,
                              ),
                              leading: JMIconBadge(
                                icon:
                                    recording.hasTranscript
                                        ? Icons.graphic_eq_rounded
                                        : Icons.mic_none_rounded,
                                size: 44,
                                iconSize: 21,
                              ),
                              title: Text(recording.title),
                              subtitle: Text(
                                '${_formatDate(recording.createdAt)}  ·  '
                                '${_formatDuration(recording.duration)}',
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap:
                                  () => setState(() {
                                    _selectedRecording = recording;
                                  }),
                            );
                          },
                        ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: bounds.maxHeight),
                child: SingleChildScrollView(child: _buildRecordBar()),
              ),
            ],
          ),
    );
  }

  Widget _buildEmptyAudioState() => LayoutBuilder(
    builder: (context, constraints) {
      final minimumHeight =
          constraints.maxHeight.isFinite
              ? (constraints.maxHeight - 32).clamp(0.0, double.infinity)
              : 0.0;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minimumHeight),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const JMIconBadge(
                  icon: Icons.mic_none_rounded,
                  size: 52,
                  iconSize: 25,
                ),
                const SizedBox(height: 10),
                Text(
                  'No audio clips yet',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 5),
                Text(
                  widget.isTextDocument
                      ? 'Record audio for this document; your clips and transcripts are saved here'
                      : 'Record audio for this notebook and Whisper will create the transcript while you speak',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.secondaryTextOf(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _buildRecordBar() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        decoration: BoxDecoration(
          color: AppColors.surfaceOf(context),
          border: Border(top: BorderSide(color: AppColors.borderOf(context))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_recordError != null)
              Text(
                _recordError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Center(
              child: FilledButton.icon(
                key: const ValueKey('notebook_record_button'),
                onPressed: _isRecordBusy ? null : _beginRecordingToggle,
                style:
                    _isRecording
                        ? FilledButton.styleFrom(
                          backgroundColor: AppColors.error,
                        )
                        : null,
                icon:
                    _isRecordBusy
                        ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                        : Icon(
                          _isRecording
                              ? Icons.stop_rounded
                              : Icons.mic_none_rounded,
                        ),
                label: Text(
                  _isRecording
                      ? 'Stop  ${_formatDuration(_recordingElapsed)}'
                      : 'Record',
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _buildLiveRecordingCard() {
    final warning = _liveTranscriptionWarning;
    final hasLiveSession = _liveTranscriptionSession != null;
    final remote = _liveTranscriptionSession;
    final paused = _captureService.isPaused;
    final green =
        Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF50D890)
            : const Color(0xFF16834A);
    final stable =
        remote is RemoteWhisperSession ? remote.stableText : _liveTranscript;
    final provisional =
        remote is RemoteWhisperSession ? remote.provisional : '';
    final controlStyle = ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 4, vertical: 10),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
    Widget badge(String label, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
    return Container(
      key: const ValueKey('notebook_live_transcript_preview'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Live Recording',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              badge(
                paused ? 'PAUSED' : '● REC',
                paused ? AppColors.secondaryTextOf(context) : AppColors.error,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _sourceRecorder?.source == AudioSourceType.glasses
                ? 'Ray-Ban Meta microphone · Short press to stop and save'
                : _sourceRecorder?.source == AudioSourceType.bluetooth
                ? (_externalMic?.label ?? 'Bluetooth microphone')
                : 'Phone microphone',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const Divider(height: 28),
          Expanded(
            child: SingleChildScrollView(
              controller: _transcriptScroll,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Live transcript',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 16),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: stable),
                        TextSpan(
                          text: provisional,
                          style: TextStyle(color: green),
                        ),
                      ],
                    ),
                    key: const ValueKey('notebook_live_transcript_text'),
                    style: Theme.of(
                      context,
                    ).textTheme.bodyLarge?.copyWith(fontSize: 19, height: 1.55),
                  ),
                  if (warning != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        warning,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  hasLiveSession ? 'Computer Whisper' : 'Audio capture',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              badge(
                warning != null
                    ? 'Interrupted'
                    : paused
                    ? 'Paused'
                    : hasLiveSession
                    ? 'Streaming'
                    : 'Recording',
                warning != null ? AppColors.error : green,
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              const Expanded(child: Text('Recording duration')),
              Text(
                _formatDuration(_recordingElapsed),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: controlStyle,
                  onPressed:
                      _isRecordBusy || !_captureService.supportsPause
                          ? null
                          : _beginPause,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_circle_outline,
                      ),
                      Text(paused ? 'Resume' : 'Pause'),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('notebook_record_button'),
                  style: controlStyle,
                  onPressed: _isRecordBusy ? null : _beginRecordingToggle,
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.stop_rounded), Text('Stop')],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: _isRecordBusy ? null : _saveAndView,
                  style: controlStyle,
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.save_outlined), Text('Save')],
                  ),
                ),
              ),
            ],
          ),
          if (_isRecordBusy) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ],
        ],
      ),
    );
  }

  Widget _inputMenu(SourceNotebookAudioRecorder recorder) {
    String label(AudioSourceType source) => switch (source) {
      AudioSourceType.phone => 'Phone microphone',
      AudioSourceType.glasses => 'Ray-Ban Meta microphone',
      AudioSourceType.bluetooth =>
        _externalMic?.label.isNotEmpty == true
            ? _externalMic!.label
            : 'Bluetooth microphone',
    };
    Widget icon(AudioSourceType source, double size) => switch (source) {
      AudioSourceType.phone => Icon(Icons.mic_none_rounded, size: size),
      AudioSourceType.glasses => FaIcon(FontAwesomeIcons.glasses, size: size),
      AudioSourceType.bluetooth => Icon(Icons.headset_mic_outlined, size: size),
    };
    final choices = [
      AudioSourceType.phone,
      if (_glassesConnected && recorder.source != AudioSourceType.bluetooth)
        AudioSourceType.glasses
      else if (_externalMic != null)
        AudioSourceType.bluetooth,
    ];
    return MenuAnchor(
      onOpen: () => unawaited(_refreshInputs()),
      menuChildren: [
        for (final choice in choices)
          MenuItemButton(
            leadingIcon: icon(choice, 18),
            trailingIcon:
                recorder.source == choice
                    ? const Icon(Icons.check, size: 18)
                    : null,
            onPressed:
                () => setState(() {
                  recorder.source = choice;
                  widget.connection?.preferGlasses =
                      choice == AudioSourceType.glasses;
                  if (choice == AudioSourceType.glasses) {
                    widget.connection?.refreshListener();
                  }
                  _recordError = null;
                }),
            child: Text(label(choice)),
          ),
        if (_glassesConnected || _bluetoothConnected)
          MenuItemButton(
            leadingIcon: const Icon(Icons.link),
            onPressed: _registerGlasses,
            child: const Text('Register glasses'),
          ),
      ],
      builder:
          (_, menu, __) => IconButton(
            key: const ValueKey('notebook_audio_source'),
            tooltip: 'Choose input · ${label(recorder.source)}',
            icon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon(recorder.source, 21),
                if (choices.length > 1) ...[
                  const SizedBox(width: 4),
                  IconTheme(
                    data: IconThemeData(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    child: icon(
                      choices.firstWhere((item) => item != recorder.source),
                      16,
                    ),
                  ),
                ],
                const Icon(Icons.arrow_drop_down, size: 15),
              ],
            ),
            onPressed:
                _isRecording || _isRecordBusy
                    ? null
                    : () => menu.isOpen ? menu.close() : menu.open(),
          ),
    );
  }

  Widget _buildRecordingDetail(NotebookAudioRecording recording) => Column(
    children: [
      Expanded(child: _buildTranscript(recording)),
      _buildPlaybackFooter(recording),
    ],
  );

  Widget _buildTranscript(NotebookAudioRecording recording) {
    if (_isTranscribing ||
        recording.transcriptionStatus ==
            NotebookAudioTranscriptionStatus.transcribing) {
      return const Center(
        key: ValueKey('notebook_audio_transcribing'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 14),
            Text('Transcribing on your computer…'),
          ],
        ),
      );
    }
    if (recording.hasTranscript) {
      return SingleChildScrollView(
        key: const ValueKey('notebook_audio_transcript'),
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    recording.transcribedAt == null
                        ? 'Transcript'
                        : 'Transcribed ${_formatDate(recording.transcribedAt!)}',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: AppColors.secondaryTextOf(context),
                    ),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('notebook_copy_transcript'),
                  onPressed: () => _copyTranscript(recording),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SelectableText(
              recording.transcript!,
              key: const ValueKey('notebook_selectable_transcript'),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      );
    }

    final failed =
        recording.transcriptionStatus ==
        NotebookAudioTranscriptionStatus.failed;
    return LayoutBuilder(
      key: const ValueKey('notebook_audio_transcript_empty'),
      builder: (context, constraints) {
        final minimumContentHeight =
            constraints.maxHeight > 56 ? constraints.maxHeight - 56 : 0.0;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minimumContentHeight),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const JMIconBadge(
                    icon: Icons.subtitles_outlined,
                    size: 58,
                    iconSize: 28,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    failed
                        ? 'Transcription did not finish'
                        : 'Create a transcript',
                    style: Theme.of(context).textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 7),
                  Text(
                    failed
                        ? recording.transcriptionError ??
                            'Check that your computer is running Whisper and connected to Tailscale.'
                        : 'Your computer transcribes this clip with Whisper. '
                            'Keep both devices connected to Tailscale.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color:
                          failed
                              ? Theme.of(context).colorScheme.error
                              : AppColors.secondaryTextOf(context),
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    key: const ValueKey('notebook_transcribe_button'),
                    onPressed: _transcribeSelected,
                    icon: const Icon(Icons.graphic_eq_rounded),
                    label: Text(
                      failed
                          ? 'Retry Transcription'
                          : 'Transcribe with Whisper',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _searchTranscript(NotebookAudioRecording recording) async {
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder: (context, update) {
              final query = controller.text.trim().toLowerCase();
              final matches =
                  query.isEmpty
                      ? <String>[]
                      : (recording.transcript ?? '')
                          .split(RegExp(r'(?<=[.!?])\s+|\n'))
                          .where((line) => line.toLowerCase().contains(query))
                          .toList();
              return AlertDialog(
                title: const Text('Search transcript'),
                content: SizedBox(
                  width: 400,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: controller,
                        autofocus: true,
                        decoration: const InputDecoration(
                          hintText: 'Find in this clip',
                        ),
                        onChanged: (_) => update(() {}),
                      ),
                      const SizedBox(height: 12),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              if (!recording.hasTranscript)
                                const Text('Transcribe this clip to search it'),
                              if (recording.hasTranscript &&
                                  query.isNotEmpty &&
                                  matches.isEmpty)
                                const Text('No matches'),
                              for (final match in matches)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: SelectableText(match),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Done'),
                  ),
                ],
              );
            },
          ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  }

  Future<void> _changePlaybackSpeed() async {
    final player = _player;
    if (player is! NotebookAudioPlaybackOptions) return;
    final speeds = [.5, .75, 1.0, 1.25, 1.5, 2.0];
    final next = speeds[(speeds.indexOf(_playbackSpeed) + 1) % speeds.length];
    try {
      await (player as NotebookAudioPlaybackOptions).setSpeed(next);
      if (mounted) setState(() => _playbackSpeed = next);
    } catch (_) {
      _showMessage('Could not change playback speed');
    }
  }

  Future<void> _playbackSettings() async {
    final player = _player;
    await showDialog<void>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, update) => AlertDialog(
                  title: const Text('Playback settings'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Volume'),
                      Slider(
                        value: _playbackVolume,
                        onChanged:
                            player is NotebookAudioPlaybackOptions
                                ? (value) async {
                                  try {
                                    await (player
                                            as NotebookAudioPlaybackOptions)
                                        .setVolume(value);
                                    if (context.mounted) {
                                      update(() => _playbackVolume = value);
                                    }
                                  } catch (_) {
                                    _showMessage('Could not change volume');
                                  }
                                }
                                : null,
                      ),
                      TextButton(
                        onPressed: () async {
                          await _changePlaybackSpeed();
                          if (context.mounted) update(() {});
                        },
                        child: Text('Speed: $_playbackSpeed×'),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done'),
                    ),
                  ],
                ),
          ),
    );
  }

  Widget _buildPlaybackFooter(
    NotebookAudioRecording recording,
  ) => ValueListenableBuilder<NotebookAudioPlaybackState>(
    valueListenable: _player.state,
    builder: (context, playback, _) {
      final isCurrent = playback.localPath == recording.localPath;
      final isPlaying = isCurrent && playback.isPlaying;
      final isLoading = isCurrent && playback.isLoading;
      final duration =
          isCurrent && playback.duration > Duration.zero
              ? playback.duration
              : recording.duration;
      final position =
          isCurrent
              ? _clampPlaybackPosition(playback.position, duration)
              : Duration.zero;
      final maximumMilliseconds =
          duration.inMilliseconds <= 0 ? 1 : duration.inMilliseconds;
      final currentMilliseconds =
          position.inMilliseconds.clamp(0, maximumMilliseconds).toDouble();

      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
        decoration: BoxDecoration(
          color: AppColors.subtleSurfaceOf(context),
          border: Border(top: BorderSide(color: AppColors.borderOf(context))),
        ),
        child: Column(
          children: [
            Row(
              children: [
                if (widget.isTextDocument)
                  TextButton(
                    onPressed:
                        _player is NotebookAudioPlaybackOptions
                            ? _changePlaybackSpeed
                            : null,
                    child: Text('$_playbackSpeed×'),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(AppRadii.small),
                      border: Border.all(color: AppColors.borderOf(context)),
                    ),
                    child: const Text('1.0×'),
                  ),
                const Spacer(),
                if (widget.isTextDocument)
                  IconButton(
                    tooltip: 'Back 10 seconds',
                    onPressed:
                        () => _seekPlayback(
                          recording,
                          _clampPlaybackPosition(
                            position - const Duration(seconds: 10),
                            duration,
                          ),
                        ),
                    icon: const Icon(Icons.replay_10),
                  ),
                if (widget.isTextDocument)
                  IconButton.filledTonal(
                    key: const ValueKey('notebook_audio_play'),
                    tooltip: isPlaying ? 'Pause' : 'Play',
                    onPressed:
                        isLoading ? null : () => _togglePlayback(recording),
                    icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
                  )
                else
                  FilledButton.tonalIcon(
                    key: const ValueKey('notebook_audio_play'),
                    onPressed:
                        isLoading ? null : () => _togglePlayback(recording),
                    icon:
                        isLoading
                            ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                            : Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                    label: Text(isPlaying ? 'Pause' : 'Play'),
                  ),
                if (widget.isTextDocument)
                  IconButton(
                    tooltip: 'Forward 10 seconds',
                    onPressed:
                        () => _seekPlayback(
                          recording,
                          _clampPlaybackPosition(
                            position + const Duration(seconds: 10),
                            duration,
                          ),
                        ),
                    icon: const Icon(Icons.forward_10),
                  ),
                const Spacer(),
                if (widget.isTextDocument)
                  IconButton(
                    tooltip: 'Playback settings',
                    onPressed: _playbackSettings,
                    icon: const Icon(Icons.tune),
                  )
                else
                  const SizedBox(width: 50),
              ],
            ),
            Slider(
              key: const ValueKey('notebook_audio_seek'),
              min: 0,
              max: maximumMilliseconds.toDouble(),
              value: currentMilliseconds,
              onChanged:
                  !isCurrent || isLoading
                      ? null
                      : (value) => unawaited(
                        _seekPlayback(
                          recording,
                          Duration(milliseconds: value.round()),
                        ),
                      ),
            ),
            Row(
              children: [
                Text(_formatDuration(position)),
                const Spacer(),
                Text(_formatDuration(duration)),
              ],
            ),
            if (isCurrent && playback.errorMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                playback.errorMessage!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _CompletedAudioCapture {
  const _CompletedAudioCapture(this.recording, this.message);

  final NotebookAudioRecording recording;
  final String message;
}

class _AudioModeSelector extends StatelessWidget {
  const _AudioModeSelector({required this.onPagesPressed});

  final VoidCallback onPagesPressed;

  @override
  Widget build(BuildContext context) => Container(
    height: 44,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: AppColors.subtleSurfaceOf(context),
      border: Border.all(color: AppColors.borderOf(context)),
      borderRadius: BorderRadius.circular(AppRadii.control),
    ),
    child: Row(
      children: [
        Expanded(
          child: IconButton(
            key: const ValueKey('notebook_pages_tab'),
            tooltip: 'Outlines',
            onPressed: onPagesPressed,
            icon: const Icon(Icons.format_list_bulleted),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Material(
            key: const ValueKey('notebook_audio_tab'),
            color: AppColors.surfaceOf(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.small),
              side: BorderSide(color: AppColors.borderOf(context)),
            ),
            child: const SizedBox.expand(
              child: Tooltip(
                message: 'Recorded audio',
                child: Icon(Icons.mic_none_rounded),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

String _formatDuration(Duration duration) {
  final totalSeconds = duration.inSeconds.clamp(0, 359999);
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}

Duration _clampPlaybackPosition(Duration position, Duration duration) {
  if (position.isNegative) return Duration.zero;
  if (duration > Duration.zero && position > duration) return duration;
  return position;
}

String _formatDate(DateTime value) =>
    DateFormat('MMM d, yyyy').format(value.toLocal());
