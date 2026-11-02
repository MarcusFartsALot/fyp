import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/glasses_capture_service.dart';

/// A labelled development tool, not a real glasses connection screen.
class GlassesCaptureScreen extends StatefulWidget {
  const GlassesCaptureScreen({super.key, required this.service});
  final GlassesCaptureSource service;
  @override
  State<GlassesCaptureScreen> createState() => _GlassesCaptureScreenState();
}

class _GlassesCaptureScreenState extends State<GlassesCaptureScreen> {
  bool _busy = false;
  bool _leaving = false;
  bool _cancelRequested = false;
  String? _error;

  void _leave() {
    _leaving = true;
    if (_busy && !_cancelRequested) {
      _cancelRequested = true;
      unawaited(_cancel());
    }
  }

  Future<void> _cancel() async {
    try {
      await widget.service.cancel();
    } catch (error) {
      debugPrint('Glasses capture cancellation failed: $error');
    }
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  Future<void> _capture() async {
    if (_busy || _leaving) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final capture = await widget.service.capture();
      if (!mounted || _leaving || ModalRoute.of(context)?.isCurrent != true) {
        await capture.dispose();
        return;
      }
      _busy = false;
      Navigator.pop(context, capture);
    } catch (error) {
      if (mounted && !_leaving) {
        debugPrint('Meta mock capture failed: $error');
        setState(() {
          _busy = false;
          _error =
              'Capture did not complete — try again or return to choose an existing image';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<GlassesCapture>(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _leave();
    },
    child: Scaffold(
      appBar: AppBar(title: const Text('Glasses capture')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Simulated input',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Use a sample photo to try glasses-to-text without connecting physical glasses',
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.asset(
                'assets/samples/glasses_note.png',
                height: 300,
                cacheHeight:
                    (300 * MediaQuery.devicePixelRatioOf(context)).ceil(),
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Meta MockDeviceKit creates simulated glasses and captures this sample photo through its camera API',
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : _capture,
              icon:
                  _busy
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : const Icon(Icons.camera_alt_outlined),
              label: Text(_busy ? 'Capturing sample…' : 'Capture sample'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Next: adjust the crop → extract text → review → add to your note',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
}
