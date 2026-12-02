import '../common/glasses_connection_icon.dart';
import 'glasses_connection_sheet.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/page_model.dart';
import '../../data/notebook_audio_recording.dart';
import '../../services/audio_input_service.dart';
import '../common/jm_bottom_sheet.dart';
import '../notebook/notebook_audio_sheet.dart';

/// Listens for holds only while a supported document is open in the foreground.
class GlassesRecordingHost extends StatefulWidget {
  const GlassesRecordingHost({
    super.key,
    required this.page,
    required this.child,
  });
  final NotePage? page;
  final Widget child;

  /// Give the camera and manually opened audio panel exclusive use of DAT.
  static Future<T> withDevice<T>(
    BuildContext context,
    Future<T> Function() action,
  ) async {
    final host = context.findAncestorStateOfType<_GlassesRecordingHostState>();
    if (host == null) return action();
    host._leases++;
    try {
      await host._release();
      return await action();
    } finally {
      host._leases--;
      host._schedule();
    }
  }

  static Widget homeStatus(BuildContext context) {
    final host = context.findAncestorStateOfType<_GlassesRecordingHostState>();
    if (host == null) return const SizedBox.shrink();
    return ValueListenableBuilder<GlassesButtonStatus>(
      valueListenable: host._buttonStatus,
      builder:
          (_, status, __) => GlassesConnectionIcon(
            status: status,
            onPressed:
                () => showJMBottomSheet<void>(
                  useNotebookColors: true,
                  context: context,
                  showDragHandle: true,
                  isScrollControlled: true,
                  builder:
                      (_) => GlassesConnectionSheet(
                        register:
                            () => withDevice(
                              context,
                              GlassesAudioService.register,
                            ),
                        refreshConnection: () => host._schedule(),
                      ),
                ),
          ),
    );
  }

  static Future<void> openAudioPanel(
    BuildContext context,
    Future<void> Function(AudioPanelConnection?) open,
  ) async {
    final host = context.findAncestorStateOfType<_GlassesRecordingHostState>();
    if (host == null) return open(null);
    final panel = AudioPanelConnection(
      host._acquireForPanel,
      () => host._schedule(),
    );
    panel.preferGlasses = host._preferGlasses;
    host._panel = panel;
    try {
      await open(panel);
    } finally {
      if (identical(host._panel, panel)) {
        host._preferGlasses = panel.preferGlasses;
        host._panel = null;
      }
    }
  }

  @override
  State<GlassesRecordingHost> createState() => _GlassesRecordingHostState();
}

class _GlassesRecordingHostState extends State<GlassesRecordingHost>
    with WidgetsBindingObserver {
  Timer? _retry;
  final _buttonStatus = ValueNotifier(GlassesButtonStatus.waiting);
  AudioPanelConnection? _panel;
  bool _preferGlasses = false;
  int _retrySeconds = 2;

  Future<VoidCallback> _acquireForPanel() async {
    _leases++;
    await _release();
    return () {
      _leases--;
      _retrySeconds = 2;
      _schedule();
    };
  }

  int _generation = 0;
  int _leases = 0;
  bool _running = false;
  bool _ownsDevice = false;
  bool _visible = true;
  bool _disposed = false;
  Future<void>? _stopping;

  NotePage? get _recordingPage {
    final page = widget.page;
    if (page == null || page.deletedAt != null) return null;
    return switch (page.pageType) {
      PageType.notebook || PageType.quicknote || PageType.textdoc => page,
      _ => null,
    };
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _visible =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
  }

  @override
  void didUpdateWidget(GlassesRecordingHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page?.id == widget.page?.id &&
        oldWidget.page?.pageType == widget.page?.pageType &&
        oldWidget.page?.deletedAt == widget.page?.deletedAt) {
      return;
    }
    _panel = null;
    _retrySeconds = 2;
    if (_recordingPage == null || oldWidget.page == null) {
      // Ignore a late hold after leaving a document, and check immediately on entry.
      unawaited(_release().then((_) => _schedule()));
    } else {
      // Moving between open tabs can reuse the already-armed button.
      _schedule();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _visible = true;
      _retrySeconds = 2;
      _schedule();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _visible = false;
      unawaited(_release());
    }
  }

  Future<void> _release() async {
    if (!_disposed) _buttonStatus.value = GlassesButtonStatus.waiting;
    ++_generation;
    _retry?.cancel();
    if (_ownsDevice) {
      _ownsDevice = false;
      _stopping = GlassesAudioService.cancelButton().onError<PlatformException>(
        (_, __) {},
      );
    }
    final stopping = _stopping;
    if (stopping != null) {
      try {
        await stopping;
      } finally {
        if (identical(_stopping, stopping)) _stopping = null;
      }
    }
  }

  void _schedule([Duration delay = Duration.zero]) {
    if (_disposed ||
        !_visible ||
        _leases != 0 ||
        _running ||
        !kDebugMode ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _retry?.cancel();
    _retry = Timer(delay, _listen);
  }

  Future<void> _listen() async {
    final generation = _generation;
    bool current() =>
        mounted && !_disposed && _visible && generation == _generation;
    _running = true;
    var delay = const Duration(seconds: 2);
    var buttonFailure = false;
    try {
      if (_stopping != null) await _stopping;
      if (!current()) return;
      if (_recordingPage == null) {
        // The library shows the link status without claiming the capture button.
        final connected = await GlassesAudioService.isConnected();
        if (current()) {
          _buttonStatus.value =
              connected
                  ? GlassesButtonStatus.connected
                  : GlassesButtonStatus.waiting;
        }
        delay = const Duration(seconds: 4);
        return;
      }
      final available = await GlassesAudioService.canListen();
      if (!current()) return;
      if (!available) {
        final connected = await GlassesAudioService.isConnected();
        if (!current()) return;
        _buttonStatus.value =
            connected
                ? GlassesButtonStatus.connected
                : GlassesButtonStatus.waiting;
        _retrySeconds = 2;
        return;
      }
      _buttonStatus.value = GlassesButtonStatus.connecting;
      _ownsDevice = true;
      await GlassesAudioService.armButton();
      if (!current()) return;
      _buttonStatus.value = GlassesButtonStatus.ready;
      await GlassesAudioService.waitForButton();
      if (!current()) return;
      final page = _recordingPage;
      if (page == null) return;
      _buttonStatus.value = GlassesButtonStatus.waiting;
      _retrySeconds = 2;
      delay = const Duration(milliseconds: 300);
      if (_panel != null && _panel!.startFromHold == null) {
        // A manual panel may still be mounting when the hold arrives.
        await WidgetsBinding.instance.endOfFrame;
        if (!current() || _recordingPage?.id != page.id) return;
      }
      final startInPanel = _panel?.startFromHold;
      if (startInPanel != null) {
        _ownsDevice = false;
        if (!await startInPanel() && current()) {
          await GlassesAudioService.cancelButton();
        }
        return;
      }
      if (!mounted ||
          _panel != null ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      final isTextDocument = page.pageType == PageType.textdoc;
      _ownsDevice =
          false; // The recording sheet takes over the active DAT session.
      await showJMBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        useNotebookColors: !isTextDocument,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        enableDrag: false,
        isDismissible: false,
        builder:
            (_) => NotebookAudioSheet(
              notebookId: documentAudioId(
                page.id,
                isTextDocument: isTextDocument,
              ),
              isTextDocument: isTextDocument,
              glassesHoldReceived: true,
            ),
      );
    } on Exception {
      if (current() && _ownsDevice) {
        buttonFailure = true;
        delay = Duration(seconds: _retrySeconds);
        _retrySeconds = (_retrySeconds * 2).clamp(2, 30);
      }
    } finally {
      final stale = !current();
      if (_ownsDevice) await _release();
      if (buttonFailure && !_disposed && _visible && _leases == 0) {
        _buttonStatus.value = GlassesButtonStatus.retrying;
      }
      _running = false;
      _schedule(stale ? const Duration(milliseconds: 100) : delay);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _buttonStatus.dispose();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
