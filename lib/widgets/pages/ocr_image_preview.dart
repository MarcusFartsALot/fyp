import 'dart:io';
import 'package:flutter/material.dart';

/// Full-width inspection of the exact OCR crop, with accessible zoom controls.
class OcrImagePreview extends StatefulWidget {
  const OcrImagePreview({super.key, required this.path});
  final String path;
  @override
  State<OcrImagePreview> createState() => _OcrImagePreviewState();
}

class _OcrImagePreviewState extends State<OcrImagePreview> {
  final _transform = TransformationController();
  Size _viewport = Size.zero;
  Offset? _doubleTap;

  void _zoom(double scale, [Offset? focus]) {
    final next = scale.clamp(1.0, 8.0);
    final anchor = focus ?? _viewport.center(Offset.zero);
    final scene = _transform.toScene(anchor);
    _transform.value = Matrix4.diagonal3Values(
      next,
      next,
      1,
    )..setTranslationRaw(
      (anchor.dx - scene.dx * next).clamp(-_viewport.width * (next - 1), 0.0),
      (anchor.dy - scene.dy * next).clamp(-_viewport.height * (next - 1), 0.0),
      0,
    );
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Scanned image'),
      leading: BackButton(onPressed: () => Navigator.pop(context)),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) {
                _viewport = bounds.biggest;
                return GestureDetector(
                  onDoubleTapDown:
                      (details) => _doubleTap = details.localPosition,
                  onDoubleTap:
                      () => _zoom(
                        _transform.value.getMaxScaleOnAxis() > 1.05 ? 1 : 2.5,
                        _doubleTap,
                      ),
                  child: InteractiveViewer(
                    transformationController: _transform,
                    minScale: 1,
                    maxScale: 8,
                    child: SizedBox.expand(
                      child: Image.file(
                        File(widget.path),
                        fit: BoxFit.contain,
                        cacheWidth: 2400,
                        errorBuilder:
                            (_, __, ___) => const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('This scan is no longer available'),
                              ),
                            ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ValueListenableBuilder<Matrix4>(
                  valueListenable: _transform,
                  builder: (context, matrix, _) {
                    final scale = matrix.getMaxScaleOnAxis();
                    return Material(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Zoom out',
                            onPressed:
                                scale <= 1.01 ? null : () => _zoom(scale / 1.5),
                            icon: const Icon(Icons.remove_rounded),
                          ),
                          Flexible(
                            child: TextButton(
                              onPressed: () => _zoom(1),
                              child: const Text(
                                'Fit image',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Zoom in',
                            onPressed:
                                scale >= 7.99 ? null : () => _zoom(scale * 1.5),
                            icon: const Icon(Icons.add_rounded),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  'Pinch or double-tap to zoom',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
