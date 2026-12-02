import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/audio_input_service.dart';
import '../../theme/app_theme.dart';
import 'glasses_capture_illustration.dart';

class GlassesConnectionSheet extends StatefulWidget {
  const GlassesConnectionSheet({
    super.key,
    required this.register,
    required this.refreshConnection,
  });
  final Future<void> Function() register;
  final VoidCallback refreshConnection;

  @override
  State<GlassesConnectionSheet> createState() => _GlassesConnectionSheetState();
}

class _GlassesConnectionSheetState extends State<GlassesConnectionSheet> {
  GlassesConnectionInfo? _info;
  bool _connectionFailed = false;
  Timer? _timer;
  bool _checking = false;
  bool _registering = false;
  bool _isConnected(GlassesConnectionInfo? info) =>
      info != null &&
      info.registered &&
      info.connected &&
      info.permitted &&
      !info.needsAndroidAccess;
  bool get _supported =>
      kDebugMode && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (_supported) {
      unawaited(_refresh());
      _timer = Timer.periodic(
        const Duration(seconds: 4),
        (_) => unawaited(_refresh()),
      );
    }
  }

  Future<void> _refresh() async {
    if (_checking || _registering) return;
    _checking = true;
    try {
      final info = await GlassesAudioService.connectionInfo();
      if (mounted && !_registering) {
        setState(() {
          _info = info;
          if (_isConnected(info)) _connectionFailed = false;
        });
      }
    } on Exception {
      if (mounted && !_registering) {
        setState(() {
          _info = null;
        });
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _register() async {
    if (_registering) return;
    setState(() {
      _registering = true;
      _connectionFailed = false;
    });
    try {
      // Opening connection settings should not restart an established link.
      final latest = await GlassesAudioService.connectionInfo();
      if (!mounted) return;
      if (latest.needsAndroidAccess ||
          !latest.registered ||
          !latest.permitted) {
        await widget.register();
      }
      if (mounted) widget.refreshConnection();
      final info = await GlassesAudioService.connectionInfo();
      if (mounted) {
        setState(() {
          _info = info;
          _connectionFailed = !_isConnected(info);
        });
      }
    } on Exception {
      if (mounted) {
        setState(() {
          _info = null;
          _connectionFailed = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _registering = false);
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final connected = _isConnected(info);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Glasses connection',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (!_supported)
              const Text('Glasses recording requires the Android debug build.')
            else ...[
              const SizedBox(height: 4),
              Center(
                child: GlassesCaptureIllustration(
                  animate: !connected || _registering,
                  width: 200,
                ),
              ),
              if (connected && !_registering)
                Semantics(
                  liveRegion: true,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.success,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Connected',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: AppColors.success,
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Center(
                    child: FilledButton(
                      key: const ValueKey('glasses_connect'),
                      onPressed: _registering ? null : _register,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(112, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                      ),
                      child: const Text('Connect'),
                    ),
                  ),
                ),
                if (_connectionFailed && !_registering) ...[
                  const SizedBox(height: 8),
                  Semantics(
                    liveRegion: true,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.error,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Could not connect',
                          style: TextStyle(color: AppColors.error),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }
}
