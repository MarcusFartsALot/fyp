import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../services/glasses_capture_service.dart';
import 'glasses_camera_widgets.dart';

/// A foreground camera session; all editors continue through the shared crop.
class GlassesCaptureScreen extends StatefulWidget {
  const GlassesCaptureScreen({
    super.key,
    required this.service,
    this.onFinished,
    this.onRestart,
    this.reconnectOnStart = false,
  });
  final GlassesCaptureSource service;
  final Future<void> Function(GlassesCapture?)? onFinished;
  final Future<void> Function(bool reconnect)? onRestart;
  final bool reconnectOnStart;
  @override
  State<GlassesCaptureScreen> createState() => _GlassesCaptureScreenState();
}

class _GlassesCaptureScreenState extends State<GlassesCaptureScreen>
    with WidgetsBindingObserver {
  GlassesLivePreview? _preview;
  StreamSubscription<GlassesCameraEvent>? _subscription;
  Future<void>? _stopping;
  bool _sessionClosed = true;
  bool _connecting = false;
  bool _taking = false;
  bool _finishing = false;
  bool _paused = false;
  bool _hardwareCapture = false;
  bool _leaving = false;
  bool _openingUpdate = false;
  bool _openingMetaAI = false;
  double? _transferFraction;
  String _captureStage = 'capturing';
  int _generation = 0;
  String? _error;
  String? _errorCode;
  String _status = 'Opening the live camera…';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscription = widget.service.events.listen(
      _onEvent,
      onError: (Object error) {
        if (!_sessionClosed) _fail(error);
      },
    );
    unawaited(_connect(reconnect: widget.reconnectOnStart));
  }

  Future<void> _connect({bool reconnect = false}) async {
    if (_connecting || _leaving) return;
    if (widget.onRestart != null && _generation > 0 && _sessionClosed) {
      _leave();
      await widget.onRestart!(reconnect);
      return;
    }
    final generation = ++_generation;
    setState(() {
      _connecting = true;
      _error = null;
      _errorCode = null;
      _status =
          reconnect
              ? 'Complete the connection in Meta AI…'
              : 'Opening the live camera…';
    });
    try {
      await _stop();
      if (!mounted || _leaving || generation != _generation) return;
      _sessionClosed = false;
      _stopping = null;
      _paused = false;
      _hardwareCapture = false;
      if (reconnect) await widget.service.reconnect();
      if (!mounted || _leaving || generation != _generation) return;
      final preview = await widget.service.startPreview();
      if (!mounted || _leaving || generation != _generation) return;
      setState(() {
        _preview = preview;
        _hardwareCapture = _hardwareCapture || preview.hardwareCapture;
        _connecting = false;
      });
    } catch (error) {
      if (mounted && !_leaving && generation == _generation) _fail(error);
    }
  }

  void _onEvent(GlassesCameraEvent event) {
    if (!mounted || _leaving || _sessionClosed) return;
    switch (event.stage) {
      case 'captured':
        unawaited(_finishPhoto());
      case 'error':
        _fail(
          GlassesCaptureException(
            event.code ?? 'disconnected',
            event.message ??
                'The camera disconnected\nOpen it again to continue',
          ),
        );
      case 'stopped':
        // Registration also emits stopped before startPreview has opened.
        if (_preview != null && !_finishing) {
          _fail(
            const GlassesCaptureException(
              'disconnected',
              'The camera disconnected\nOpen it again to continue',
            ),
          );
        }
      case 'button':
        setState(() => _hardwareCapture = event.hardwareCapture == true);
      case 'live':
        setState(() => _paused = false);
      case 'paused':
        setState(() {
          _paused = true;
          _status = event.label;
        });
      default:
        setState(() {
          _status = event.label;
          if (const {
            'capturing',
            'transferring',
            'saving',
          }.contains(event.stage)) {
            _taking = true;
            _captureStage = event.stage;
            _error = null;
            if (event.stage == 'transferring') {
              _transferFraction = event.fraction;
            } else {
              _transferFraction = null;
            }
          }
        });
    }
  }

  void _fail(Object error) {
    if (!mounted || _leaving) return;
    ++_generation;
    setState(() {
      _preview = null;
      _connecting = false;
      _taking = false;
      _errorCode = error is GlassesCaptureException ? error.code : null;
      _error =
          error is GlassesCaptureException
              ? error.message
              : 'Could not open the camera\nConnect your glasses in Meta AI and try again';
    });
    unawaited(_stop());
  }

  Future<void> _capture() async {
    if (_preview == null || _paused || _taking || _finishing || _leaving) {
      return;
    }
    setState(() {
      _taking = true;
      _error = null;
      _status = 'Taking your photo…';
      _captureStage = 'capturing';
      _transferFraction = null;
    });
    try {
      await widget.service.capture();
    } catch (error) {
      if (mounted && !_leaving && !_sessionClosed) {
        setState(() {
          _taking = false;
          _error =
              error is GlassesCaptureException
                  ? error.message
                  : 'Could not take this photo\nTry again';
        });
      }
    }
  }

  Future<void> _finishPhoto() async {
    if (_finishing || _leaving) return;
    _finishing = true;
    GlassesCapture? photo;
    try {
      photo = await widget.service.takePhoto();
      // Transfer ownership first so stopping the session cannot delete it.
      // Camera teardown can finish while the user starts adjusting the crop.
      unawaited(_stop());
      if (!mounted || _leaving || ModalRoute.of(context)?.isCurrent != true) {
        await photo.dispose();
        return;
      }
      _leaving = true;
      if (widget.onFinished != null) {
        await widget.onFinished!(photo);
      } else {
        Navigator.pop(context, photo);
      }
    } catch (error) {
      await photo?.dispose();
      if (mounted && !_leaving) _fail(error);
    } finally {
      _finishing = false;
    }
  }

  Future<void> _stop() {
    if (_sessionClosed) return _stopping ?? Future.value();
    _sessionClosed = true;
    return _stopping = widget.service.cancel().catchError((Object error) {
      debugPrint('Glasses camera cleanup: ${error.runtimeType}');
    });
  }

  void _leave() {
    if (_leaving) return;
    _leaving = true;
    ++_generation;
    unawaited(_stop());
  }

  void _close() {
    if (_leaving) return;
    if (widget.onFinished != null) {
      _leave();
      unawaited(widget.onFinished!(null));
    } else {
      Navigator.maybePop(context);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Setup may open Meta AI for consent. Only suspend an active live camera.
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden) &&
        _preview != null &&
        !_leaving) {
      ++_generation;
      setState(() {
        _preview = null;
        _taking = false;
        _connecting = false;
        _error = null;
        _status = 'Camera closed while the app was in the background';
      });
      unawaited(_stop());
    }
  }

  Future<void> _openUpdate() async {
    if (_openingUpdate) return;
    setState(() => _openingUpdate = true);
    try {
      await widget.service.openGlassesUpdate();
    } catch (error) {
      if (mounted && !_leaving) _fail(error);
    } finally {
      if (mounted && !_leaving) setState(() => _openingUpdate = false);
    }
  }

  Future<void> _openMetaAI() async {
    if (_openingMetaAI || _leaving) return;
    setState(() => _openingMetaAI = true);
    try {
      await widget.service.openMetaAI();
    } catch (error) {
      if (mounted && !_leaving) _fail(error);
    } finally {
      if (mounted && !_leaving) setState(() => _openingMetaAI = false);
    }
  }

  @override
  void dispose() {
    _leave();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final motion =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180);
    return PopScope<GlassesCapture>(
      canPop: widget.onFinished == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _leave();
        } else if (widget.onFinished != null) {
          _close();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _close),
          title: const Text('Glasses camera'),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder:
                (context, constraints) => Column(
                  children: [
                    Expanded(
                      child:
                          preview == null
                              ? GlassesCameraStatus(
                                connecting: _connecting,
                                title:
                                    _error == null
                                        ? null
                                        : switch (_errorCode) {
                                          'bluetooth_off' =>
                                            'Turn on Bluetooth',
                                          'no_glasses' ||
                                          'dat_connection_unavailable' ||
                                          'glasses_unavailable' =>
                                            'Your glasses aren’t ready',
                                          'meta_ai_unavailable' =>
                                            'Set up your glasses',
                                          _ => 'Couldn’t open the camera',
                                        },
                                message:
                                    _error ??
                                    (_status ==
                                            'Camera closed while the app was in the background'
                                        ? _status
                                        : null),
                              )
                              : _taking
                              ? GlassesPhotoProgress(
                                stage: _captureStage,
                                fraction: _transferFraction,
                              )
                              : Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  16,
                                  0,
                                ),
                                child: Center(
                                  child: AspectRatio(
                                    aspectRatio: preview.aspectRatio,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(24),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          Texture(textureId: preview.textureId),
                                          AnimatedSwitcher(
                                            duration: motion,
                                            child:
                                                _paused
                                                    ? ColoredBox(
                                                      key: const ValueKey(
                                                        'glasses_paused',
                                                      ),
                                                      color: Colors.black54,
                                                      child: Center(
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.all(
                                                                24,
                                                              ),
                                                          child: Text(
                                                            _status,
                                                            textAlign:
                                                                TextAlign
                                                                    .center,
                                                            style:
                                                                const TextStyle(
                                                                  color:
                                                                      Colors
                                                                          .white,
                                                                ),
                                                          ),
                                                        ),
                                                      ),
                                                    )
                                                    : const SizedBox.shrink(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                    ),
                    if (preview != null || !_connecting)
                      Flexible(
                        flex: 0,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: constraints.maxHeight * .55,
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(24, 18, 24, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_error != null) ...[
                                  if (preview != null)
                                    Text(_error!, textAlign: TextAlign.center),
                                  if (_errorCode == 'nearby_permission_denied')
                                    const TextButton(
                                      onPressed: openAppSettings,
                                      child: Text('Open phone settings'),
                                    ),
                                  if (_errorCode == 'developer_mode_required')
                                    TextButton.icon(
                                      onPressed:
                                          _connecting
                                              ? null
                                              : () => _connect(reconnect: true),
                                      icon: const Icon(Icons.link_rounded),
                                      label: const Text('Reconnect Meta AI'),
                                    ),
                                  if (const {
                                    'dat_connection_unavailable',
                                    'camera_setup_timeout',
                                    'camera_request_timeout',
                                    'glasses_unavailable',
                                    'camera_permission_timeout',
                                    'no_glasses',
                                    'photo_device_disconnected',
                                    'photo_service_unavailable',
                                    'connection_timeout',
                                    'disconnected',
                                    'device_busy',
                                    'bluetooth_off',
                                    'meta_ai_unavailable',
                                  }.contains(_errorCode))
                                    TextButton.icon(
                                      onPressed:
                                          _openingMetaAI ? null : _openMetaAI,
                                      icon: const Icon(
                                        Icons.open_in_new_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('Open Meta AI'),
                                    ),
                                  if (_errorCode == 'update_required')
                                    TextButton(
                                      onPressed:
                                          _openingUpdate ? null : _openUpdate,
                                      child: const Text('Check glasses update'),
                                    ),
                                ],
                                if (preview == null) ...[
                                  GlassesCameraButton(
                                    onPressed:
                                        _connecting || _openingUpdate
                                            ? null
                                            : _connect,
                                  ),
                                ] else if (_taking)
                                  Center(
                                    child: TextButton(
                                      onPressed: _finishing ? null : _close,
                                      child: const Text('Cancel capture'),
                                    ),
                                  )
                                else ...[
                                  Text(
                                    _hardwareCapture
                                        ? 'Hold your head steady for a moment after pressing the glasses button or the shutter'
                                        : 'Frame your text and tap the shutter\nHold your head steady for a moment',
                                    textAlign: TextAlign.center,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 14),
                                  Center(
                                    child: GlassesShutterButton(
                                      onPressed:
                                          _paused || _finishing
                                              ? null
                                              : _capture,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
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
