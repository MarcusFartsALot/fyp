import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/page_model.dart';
import '../../local/local_database.dart';
import '../../repositories/notebook_repository.dart';
import '../../services/audio_input_service.dart';
import '../common/jm_bottom_sheet.dart';
import '../notebook/notebook_audio_sheet.dart';

/// Owns the capture-button session while the signed-in Android app is visible.
class GlassesRecordingHost extends StatefulWidget {
  const GlassesRecordingHost({
    super.key,
    required this.userId,
    this.pageId,
    this.destinationFor = _recordingDestination,
    required this.child,
  });
  final String userId;
  final String? pageId;
  final Future<NotePage> Function(String userId, String? pageId) destinationFor;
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

  @override
  State<GlassesRecordingHost> createState() => _GlassesRecordingHostState();
}

class _GlassesRecordingHostState extends State<GlassesRecordingHost>
    with WidgetsBindingObserver {
  Timer? _retry;
  int _generation = 0;
  int _leases = 0;
  bool _running = false;
  bool _ownsDevice = false;
  bool _visible = true;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _visible =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) => _schedule());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _visible = true;
      _schedule();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _visible = false;
      unawaited(_release());
    }
  }

  Future<void> _release() async {
    ++_generation;
    _retry?.cancel();
    if (_ownsDevice) {
      _ownsDevice = false;
      try {
        await GlassesAudioService.cancelButton();
      } on PlatformException {
        // The device may already have disconnected.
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
    try {
      if (!await GlassesAudioService.canListen() || !current()) return;
      _ownsDevice = true;
      await GlassesAudioService.armButton();
      if (!current()) return;
      await GlassesAudioService.waitForButton();
      if (!current()) return;
      final page = await widget.destinationFor(widget.userId, widget.pageId);
      if (!mounted || !current() || page.userId != widget.userId) return;
      final textDoc = page.pageType == PageType.textdoc;
      _ownsDevice =
          false; // The recording sheet takes over the active DAT session.
      await showJMBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        enableDrag: false,
        isDismissible: false,
        builder:
            (_) => NotebookAudioSheet(
              notebookId: textDoc ? 'textdoc_${page.id}' : page.id,
              isTextDocument: textDoc,
              glassesHoldReceived: true,
              initialTranscriptionLanguage: page.language,
            ),
      );
    } on Exception {
      // Transient link or permission failures are retried on the next check.
    } finally {
      if (_ownsDevice) await _release();
      _running = false;
      _schedule(const Duration(seconds: 5));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<NotePage> _recordingDestination(String owner, String? activeId) async {
  final db = LocalDatabase.instance;
  if (activeId != null) {
    final page = await db.getPageById(activeId);
    if (page != null &&
        page.userId == owner &&
        page.deletedAt == null &&
        (page.pageType == PageType.notebook ||
            page.pageType == PageType.textdoc)) {
      return page;
    }
  }
  final prefs = await SharedPreferences.getInstance();
  final key = 'glasses_recordings_notebook_$owner';
  final id = prefs.getString(key);
  final existing = id == null ? null : await db.getPageById(id);
  if (existing != null &&
      existing.userId == owner &&
      existing.deletedAt == null &&
      existing.pageType == PageType.notebook) {
    return existing;
  }
  final page = await NotebookRepository().createNotebook(
    userId: owner,
    title: 'Glasses recordings',
  );
  await prefs.setString(key, page.id);
  return page;
}
