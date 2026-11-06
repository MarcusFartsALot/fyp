import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/glasses_capture_service.dart';
import 'glasses_camera_widgets.dart';

/// Immediate editor-side feedback while the isolated camera engine starts.
class GlassesCameraLauncherScreen extends StatefulWidget {
  const GlassesCameraLauncherScreen({
    super.key,
    required this.source,
    required this.dark,
    required this.textScale,
  });
  final MetaGlassesCaptureSource source;
  final bool dark;
  final double textScale;
  @override
  State<GlassesCameraLauncherScreen> createState() =>
      _GlassesCameraLauncherScreenState();
}

class _GlassesCameraLauncherScreenState
    extends State<GlassesCameraLauncherScreen> {
  Future<void>? _opening;
  bool _closing = false;
  bool _photoReady = false;
  bool _cameraClosing = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closing) _opening = _open();
    });
  }

  Future<void> _open() async {
    GlassesCapture? photo;
    try {
      photo = await widget.source.openCamera(
        dark: widget.dark,
        textScale: widget.textScale,
        onPhotoReady: () {
          if (mounted && !_closing) setState(() => _photoReady = true);
        },
        onCameraClosing: () {
          if (mounted && !_closing) setState(() => _cameraClosing = true);
        },
      );
      if (!mounted || _closing) {
        await photo?.dispose();
        return;
      }
      Navigator.pop(context, photo);
    } on GlassesCaptureException catch (error) {
      if (!mounted || _closing) return;
      setState(() {
        _photoReady = false;
        _cameraClosing = false;
        _error = error.message;
      });
    }
  }

  void _retry() {
    if (_closing || _error == null) return;
    setState(() {
      _error = null;
      _cameraClosing = false;
    });
    _opening = _open();
  }

  Future<void> _close() async {
    if (_closing) return;
    setState(() => _closing = true);
    try {
      await widget.source.cancelOpenCamera();
      await _opening;
    } catch (_) {
      /* The native launch also has a bounded shutdown deadline. */
    } finally {
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<GlassesCapture>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_close());
    },
    // Keep the route's cancellation barrier until native cleanup completes,
    // but reveal the editor rather than flashing connection guidance underneath.
    child:
        _cameraClosing || _closing
            ? const SizedBox.expand()
            : Scaffold(
              appBar: AppBar(
                title: const Text('Glasses camera'),
                leading: BackButton(onPressed: _close),
              ),
              body: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: Semantics(
                        liveRegion: _error != null,
                        child: GlassesCameraStatus(
                          connecting: _error == null,
                          photoReady: _photoReady,
                          title:
                              _error == null
                                  ? null
                                  : 'Couldn’t open the camera',
                          message: _error,
                        ),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                        child: GlassesCameraButton(onPressed: _retry),
                      ),
                  ],
                ),
              ),
            ),
  );
}
