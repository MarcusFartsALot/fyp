import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/audio_input_service.dart';
import '../common/glasses_connection_icon.dart';

class GlassesConnectionSheet extends StatefulWidget {
  const GlassesConnectionSheet({
    super.key,
    required this.status,
    required this.register,
    required this.retryButton,
  });
  final ValueListenable<GlassesButtonStatus> status;
  final Future<void> Function() register;
  final VoidCallback retryButton;

  @override
  State<GlassesConnectionSheet> createState() => _GlassesConnectionSheetState();
}

class _GlassesConnectionSheetState extends State<GlassesConnectionSheet> {
  GlassesConnectionInfo? _info;
  String? _checkError;
  String? _registrationError;
  Timer? _timer;
  bool _checking = false;
  bool _registering = false;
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
          _checkError = null;
        });
      }
    } on Exception catch (e) {
      if (mounted && !_registering) {
        setState(() {
          _info = null;
          _checkError = _message(e);
        });
      }
    } finally {
      _checking = false;
    }
  }

  String _message(Exception e) =>
      e is PlatformException && e.message != null
          ? e.message!
          : 'Could not check the glasses. Open Meta AI and check the pairing.';

  Future<void> _register() async {
    if (_registering) return;
    setState(() {
      _registering = true;
      _registrationError = null;
    });
    try {
      // Recheck before taking ownership of DAT. A ready listener must keep
      // receiving holds while this sheet is open.
      final latest = await GlassesAudioService.connectionInfo();
      if (!mounted) return;
      if (!latest.registered || !latest.permitted) await widget.register();
    } on Exception catch (e) {
      if (mounted) setState(() => _registrationError = _message(e));
    } finally {
      if (mounted) {
        setState(() => _registering = false);
        await _refresh();
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _connectionMessage(GlassesConnectionInfo? info) {
    if (_registering) return 'Complete registration in Meta AI…';
    if (info == null) return _checkError ?? 'Checking glasses…';
    if (info.needsAndroidAccess) {
      return 'Allow Nearby devices, camera and microphone access to check your glasses.';
    }
    if (info.registered && info.connected) {
      return 'Connection is already established.';
    }
    if (info.registered) {
      return 'App registered. Connect your glasses in Meta AI.';
    }
    if (info.connected) {
      return 'Glasses connected. Register J&M Notes to use them.';
    }
    return 'Pair your glasses in Meta AI, then register J&M Notes.';
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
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
              Text(_connectionMessage(info)),
              if (info != null &&
                  info.connected &&
                  info.registered &&
                  info.permitted &&
                  !_registering)
                ValueListenableBuilder<GlassesButtonStatus>(
                  valueListenable: widget.status,
                  builder:
                      (_, status, __) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 12),
                          Text(
                            status == GlassesButtonStatus.ready
                                ? 'Capture button ready. Hold to record audio.'
                                : 'Waiting for control of the capture button. A hold may still start Meta video.',
                          ),
                          if (status == GlassesButtonStatus.retrying ||
                              status == GlassesButtonStatus.waiting ||
                              status == GlassesButtonStatus.connected)
                            TextButton(
                              onPressed: widget.retryButton,
                              child: const Text('Retry button connection'),
                            ),
                        ],
                      ),
                ),
              if (info != null && (!info.registered || !info.permitted)) ...[
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _registering ? null : _register,
                  child: Text(
                    info.registered || info.needsAndroidAccess
                        ? 'Allow recording access'
                        : 'Register glasses',
                  ),
                ),
              ],
              if (_checkError != null)
                TextButton(
                  onPressed: _refresh,
                  child: const Text('Check again'),
                ),
              if (_registrationError != null)
                Text(
                  _registrationError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
