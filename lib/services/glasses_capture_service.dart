import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

class GlassesCapture {
  GlassesCapture(this.directory, this.path);
  final Directory directory;
  final String path;
  Future<void>? _cleanup;

  /// Ownership may cross a closing route; repeated cleanup shares one operation.
  Future<void> dispose() => _cleanup ??= _delete();

  Future<void> _delete() async {
    try {
      await directory.delete(recursive: true);
    } on PathNotFoundException {
      // Already removed by the platform or another owner finishing teardown.
    }
  }
}

class GlassesCameraEvent {
  const GlassesCameraEvent(
    this.stage, {
    this.code,
    this.message,
    this.hardwareCapture,
    this.fraction,
  });
  final String stage;
  final String? code;
  final String? message;
  final bool? hardwareCapture;
  final double? fraction;
  String get label => switch (stage) {
    'nearby' => 'Checking Bluetooth access…',
    'registration' => 'Complete the connection in Meta AI…',
    'permission' => 'Checking camera access…',
    'link' => 'Connecting to your glasses…',
    'closing' => 'Closing the previous camera session…',
    'recovering_connection' => 'Restoring the glasses connection…',
    'connecting' => 'Opening the live camera…',
    'capturing' => 'Taking your photo…',
    'transferring' => 'Receiving your photo…',
    'saving' => 'Preparing your photo…',
    'paused' => 'Preview paused — waiting for the glasses to resume',
    _ => 'Connecting to your glasses…',
  };
}

class GlassesLivePreview {
  const GlassesLivePreview({
    required this.textureId,
    required this.width,
    required this.height,
    this.hardwareCapture = false,
  });
  final int textureId;
  final int width;
  final int height;
  final bool hardwareCapture;
  double get aspectRatio => width / height;
}

class GlassesCaptureException implements Exception {
  const GlassesCaptureException(this.code, this.message);
  final String code;
  final String message;
}

/// Hardware boundary shared by all editors. Only takePhoto transfers ownership.
abstract interface class GlassesCaptureSource {
  Stream<GlassesCameraEvent> get events;
  Future<GlassesLivePreview> startPreview();
  Future<void> capture();
  Future<GlassesCapture> takePhoto();
  Future<void> reconnect();
  Future<void> openGlassesUpdate();
  Future<void> openMetaAI();
  Future<void> cancel();
}

class MetaGlassesCaptureSource implements GlassesCaptureSource {
  MetaGlassesCaptureSource({
    Future<Directory> Function()? temporaryDirectory,
    Duration cancelTimeout = const Duration(seconds: 8),
    Duration startupTimeout = const Duration(seconds: 120),
  }) : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _cancelTimeout = cancelTimeout,
       _startupTimeout = startupTimeout;
  final Future<Directory> Function() _temporaryDirectory;
  static const channel = MethodChannel('jm_notes/glasses_capture');
  static const launcher = MethodChannel('jm_notes/glasses_launcher');
  static bool _launcherInFlight = false;
  bool _ownsLauncher = false;
  static const protocolVersion = 2;
  final Duration _cancelTimeout;
  final Duration _startupTimeout;
  static int _sequence = 0;
  static String _nextSession() =>
      '${DateTime.now().microsecondsSinceEpoch}-${++_sequence}';
  static const _events = EventChannel('jm_notes/glasses_capture/progress');
  GlassesCapture? _owned;
  // A single shared native subscription prevents an old screen's unsubscribe
  // from disconnecting event delivery to a newer screen.
  static final _nativeEvents = _events.receiveBroadcastStream();
  String? _openingSession;
  String? _session;
  bool _live = false;
  int _cancellation = 0;
  Future<void>? _ending;

  /// The foreground editor waits on Android, not on the SDK worker. Android
  /// confirms that the camera process exited before returning an owned photo.
  Future<GlassesCapture?> openCamera({
    required bool dark,
    required double textScale,
    void Function()? onPhotoReady,
    void Function()? onCameraClosing,
  }) async {
    // Repeated toolbar taps must not launch two flows that could both adopt
    // and later delete the same returned photo directory.
    if (_launcherInFlight) return null;
    _launcherInFlight = true;
    _ownsLauncher = true;
    final request = _nextSession();
    launcher.setMethodCallHandler((call) async {
      if (call.arguments is! Map || call.arguments['request'] != request) {
        return;
      }
      if (call.method == 'photoReady') onPhotoReady?.call();
      if (call.method == 'cameraClosing') onCameraClosing?.call();
    });
    GlassesCapture? owned;
    try {
      final result = await launcher.invokeMapMethod<String, dynamic>(
        'openCamera',
        {'dark': dark, 'textScale': textScale, 'request': request},
      );
      if (result == null) return null;
      if (result['directory'] is! String || result['path'] is! String) {
        throw const GlassesCaptureException(
          'invalid_image',
          'The captured photo could not be opened\nTry again',
        );
      }
      final base = await (await _temporaryDirectory()).resolveSymbolicLinks();
      final directory = Directory(result['directory'] as String);
      final root = await directory.resolveSymbolicLinks();
      if (!p.equals(await directory.parent.resolveSymbolicLinks(), base) ||
          !p
              .basename(p.normalize(directory.path))
              .startsWith('jm_glasses_session_') ||
          !p.equals(root, directory.absolute.path)) {
        throw const GlassesCaptureException(
          'invalid_image',
          'The captured photo location could not be verified',
        );
      }
      owned = GlassesCapture(directory, result['path'] as String);
      final file = File(owned.path);
      if (!p.equals(await file.parent.parent.resolveSymbolicLinks(), root) ||
          !p
              .basename(p.normalize(file.parent.path))
              .startsWith('jm_glasses_capture_') ||
          p.basename(file.path) != 'capture.jpg' ||
          !p.equals(await file.resolveSymbolicLinks(), file.absolute.path) ||
          await file.length() == 0) {
        throw const GlassesCaptureException(
          'invalid_image',
          'The captured photo could not be verified\nTry again',
        );
      }
      return owned;
    } catch (error) {
      await owned?.dispose();
      throw _failure(error);
    } finally {
      launcher.setMethodCallHandler(null);
      _ownsLauncher = false;
      _launcherInFlight = false;
    }
  }

  Future<void> cancelOpenCamera() async {
    if (_ownsLauncher) await launcher.invokeMethod<void>('closeCamera');
  }

  @override
  late final Stream<GlassesCameraEvent> events = _nativeEvents
      .where(
        (event) =>
            event is Map && _session != null && event['session'] == _session,
      )
      .map(
        (event) => GlassesCameraEvent(
          (event as Map)['stage'] as String? ?? '',
          code: event['code'] as String?,
          message: event['message'] as String?,
          hardwareCapture: event['hardwareCapture'] as bool?,
          fraction: (event['fraction'] as num?)?.toDouble().clamp(0, 1),
        ),
      );

  @override
  Future<GlassesLivePreview> startPreview() async {
    if (_openingSession != null || _owned != null) {
      throw const GlassesCaptureException(
        'busy',
        'The glasses camera is already opening',
      );
    }
    final session = _nextSession();
    _openingSession = session;
    _session = session;
    final cancellation = _cancellation;
    GlassesCapture? owned;
    var nativeStarted = false;
    try {
      await _ending?.catchError((Object _) {});
      _checkCancellation(cancellation);
      final base = await _temporaryDirectory();
      _checkCancellation(cancellation);
      final directory = await base.createTemp('jm_glasses_capture_');
      owned = GlassesCapture(directory, '${directory.path}/capture.jpg');
      _checkCancellation(cancellation);
      _owned = owned;
      nativeStarted = true;
      final response = await channel
          .invokeMapMethod<String, dynamic>('startPreview', {
            'output': owned.path,
            'session': session,
          })
          .timeout(
            _startupTimeout,
            onTimeout:
                () =>
                    throw const GlassesCaptureException(
                      'camera_setup_timeout',
                      'The camera did not finish opening\nReconnect your glasses in Meta AI and try again',
                    ),
          );
      _checkCancellation(cancellation);
      if (response == null ||
          response['textureId'] is! int ||
          response['width'] is! int ||
          response['height'] is! int ||
          (response['width'] as int) <= 0 ||
          (response['height'] as int) <= 0) {
        throw const GlassesCaptureException(
          'preview_failed',
          'The live image could not be opened\nReconnect and try again',
        );
      }
      if (response['session'] != session ||
          response['protocol'] != protocolVersion) {
        throw const GlassesCaptureException(
          'sdk_update_required',
          'Update J&M Notes to use the latest glasses connection',
        );
      }
      _live = true;
      return GlassesLivePreview(
        textureId: response['textureId'] as int,
        width: response['width'] as int,
        height: response['height'] as int,
        hardwareCapture: response['hardwareCapture'] == true,
      );
    } catch (error) {
      if (_session == session && identical(_owned, owned)) {
        try {
          await cancel();
        } catch (_) {
          /* preserve the setup error */
        }
      }
      // Once native work starts, its cancellation acknowledgement owns file
      // cleanup. A timeout must not delete a file the native writer still uses.
      if (!nativeStarted) await owned?.dispose();
      throw _failure(error);
    } finally {
      if (_openingSession == session) _openingSession = null;
    }
  }

  void _checkCancellation(int generation) {
    if (generation != _cancellation) {
      throw const GlassesCaptureException('capture_cancelled', 'Camera closed');
    }
  }

  @override
  Future<void> capture() async {
    if (!_live || _owned == null) {
      throw const GlassesCaptureException(
        'camera_not_ready',
        'Open the live camera before taking a photo',
      );
    }
    await _action(
      'capture',
      'Could not capture this photo\nKeep the preview active and try again',
      session: _session,
    );
  }

  @override
  Future<GlassesCapture> takePhoto() async {
    final owned = _owned;
    final generation = _cancellation;
    if (owned == null) {
      throw const GlassesCaptureException('capture_cancelled', 'Camera closed');
    }
    final file = File(owned.path);
    if (!await file.exists() || await file.length() == 0) {
      throw const GlassesCaptureException(
        'invalid_image',
        'No photo was received from the glasses\nTry again',
      );
    }
    // Validate the fixed owned file, never an arbitrary event-supplied path.
    if (await file.resolveSymbolicLinks() !=
        '${await owned.directory.resolveSymbolicLinks()}${Platform.pathSeparator}capture.jpg') {
      throw const GlassesCaptureException(
        'invalid_image',
        'The captured photo could not be opened\nTry again',
      );
    }
    _checkCancellation(generation);
    if (!identical(_owned, owned)) {
      throw const GlassesCaptureException('capture_cancelled', 'Camera closed');
    }
    _owned = null;
    _live = false;
    return owned;
  }

  @override
  Future<void> reconnect() async {
    if (_openingSession != null || _owned != null) {
      throw const GlassesCaptureException(
        'busy',
        'Close the current camera first',
      );
    }
    final session = _nextSession();
    final cancellation = _cancellation;
    _openingSession = session;
    _session = session;
    try {
      await _ending?.catchError((Object _) {});
      _checkCancellation(cancellation);
      await _action(
        'reconnect',
        'Reconnect J&M Notes in Meta AI and approve access',
        session: session,
        timeout: _startupTimeout,
      );
      _checkCancellation(cancellation);
    } catch (error) {
      if (_session == session) {
        try {
          await cancel();
        } catch (_) {
          /* Preserve registration failure. */
        }
      }
      throw _failure(error);
    } finally {
      if (_openingSession == session) _openingSession = null;
    }
  }

  @override
  Future<void> openGlassesUpdate() => _action(
    'openGlassesUpdate',
    'Open Meta AI and check the glasses DAT package',
  );

  @override
  Future<void> openMetaAI() => _action(
    'openMetaAI',
    'Open Meta AI from your phone to reconnect or import photos',
  );

  Future<void> _action(
    String method,
    String fallback, {
    String? session,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      await channel
          .invokeMethod<void>(
            method,
            session == null ? null : {'session': session},
          )
          .timeout(
            timeout,
            onTimeout:
                () =>
                    throw GlassesCaptureException(
                      'camera_request_timeout',
                      fallback,
                    ),
          );
    } catch (error) {
      throw _failure(error, fallback);
    }
  }

  GlassesCaptureException _failure(Object error, [String? fallback]) {
    if (error is GlassesCaptureException) return error;
    if (error is PlatformException) {
      return GlassesCaptureException(
        error.code,
        error.message ??
            fallback ??
            'Reconnect your glasses in Meta AI and try again',
      );
    }
    if (error is MissingPluginException) {
      return const GlassesCaptureException(
        'sdk_unavailable',
        'Install the latest Android build to connect your glasses',
      );
    }
    return GlassesCaptureException(
      'camera_failed',
      fallback ?? 'Could not open the glasses camera\nReconnect and try again',
    );
  }

  @override
  Future<void> cancel() {
    _cancellation++;
    _live = false;
    _openingSession = null;
    return _ending ??= _stop().whenComplete(() => _ending = null);
  }

  Future<void> _stop() async {
    final owned = _owned;
    final session = _session;
    _owned = null;
    _session = null;
    Future<void> finish() async {
      try {
        if (session != null) {
          await channel.invokeMethod<void>('cancel', {'session': session});
        }
      } on MissingPluginException {
        /* No native session on unsupported platforms. */
      } finally {
        await owned?.dispose();
      }
    }

    // The caller is released on timeout, but late native acknowledgement still
    // cleans up this operation's files and cannot cancel a newer operation.
    await finish().timeout(
      _cancelTimeout,
      onTimeout:
          () =>
              throw const GlassesCaptureException(
                'camera_cleanup_timeout',
                'The previous camera did not finish closing\nReconnect your glasses in Meta AI and try again',
              ),
    );
  }
}
