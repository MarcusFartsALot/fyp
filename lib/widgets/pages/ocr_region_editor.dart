import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// Returns a temporary PNG crop. The caller owns cleanup after recognition.
Future<File?> selectOcrRegion(BuildContext context, String path) async {
  final bytes = await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  final image = frame.image;
  try {
    if (!context.mounted) return null;
    final route = MaterialPageRoute<Rect>(
      builder: (_) => OcrRegionEditor(image: image),
    );
    final region = await Navigator.of(context).push<Rect>(route);
    // push() completes at pop, before the outgoing route stops painting.
    // Keep its image alive through Android back and the reverse transition.
    await route.completed;
    if (region == null) return null;
    final source = Rect.fromLTRB(
      region.left * image.width,
      region.top * image.height,
      region.right * image.width,
      region.bottom * image.height,
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      image,
      source,
      Rect.fromLTWH(0, 0, source.width, source.height),
      Paint(),
    );
    final picture = recorder.endRecording();
    final cropped = await picture.toImage(
      source.width.ceil().clamp(1, image.width),
      source.height.ceil().clamp(1, image.height),
    );
    picture.dispose();
    try {
      final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
      final directory = await (await getTemporaryDirectory()).createTemp(
        'jm-ocr-',
      );
      return File('${directory.path}/region.png')
        ..writeAsBytesSync(png!.buffer.asUint8List());
    } finally {
      cropped.dispose();
    }
  } finally {
    image.dispose();
  }
}

class OcrRegionEditor extends StatefulWidget {
  const OcrRegionEditor({super.key, required this.image});
  final ui.Image image;
  @override
  State<OcrRegionEditor> createState() => OcrRegionEditorState();
}

class OcrRegionEditorState extends State<OcrRegionEditor> {
  // Keep edge text unless the user deliberately narrows the selection.
  Rect region = const Rect.fromLTWH(0, 0, 1, 1);
  Offset? start;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Select text region'),
      actions: [
        IconButton(
          tooltip: 'Use full image',
          icon: const Icon(Icons.restart_alt),
          onPressed:
              () => setState(() => region = const Rect.fromLTWH(0, 0, 1, 1)),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Move the four corner dots to frame your text, then tap Recognize selected region.',
            ),
          ),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: widget.image.width / widget.image.height,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    Offset normalized(Offset p) => Offset(
                      (p.dx / constraints.maxWidth).clamp(0, 1),
                      (p.dy / constraints.maxHeight).clamp(0, 1),
                    );
                    return GestureDetector(
                      onPanStart:
                          (details) =>
                              start = normalized(details.localPosition),
                      onPanUpdate: (details) {
                        if (start == null) return;
                        final end = normalized(details.localPosition);
                        setState(() => region = Rect.fromPoints(start!, end));
                      },
                      onPanEnd: (_) {
                        if (region.width * constraints.maxWidth < 48 ||
                            region.height * constraints.maxHeight < 48) {
                          setState(
                            () => region = const Rect.fromLTWH(0, 0, 1, 1),
                          );
                        }
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RawImage(image: widget.image, fit: BoxFit.fill),
                          Positioned.fromRect(
                            rect: Rect.fromLTWH(
                              region.left * constraints.maxWidth,
                              region.top * constraints.maxHeight,
                              region.width * constraints.maxWidth,
                              region.height * constraints.maxHeight,
                            ),
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.blue.withValues(alpha: .16),
                                  border: Border.all(
                                    color: Colors.blue,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          for (var corner = 0; corner < 4; corner++)
                            Positioned(
                              left: ((corner == 0 || corner == 3
                                              ? region.left
                                              : region.right) *
                                          constraints.maxWidth -
                                      22)
                                  .clamp(
                                    0.0,
                                    math.max(0.0, constraints.maxWidth - 44),
                                  ),
                              top: ((corner < 2 ? region.top : region.bottom) *
                                          constraints.maxHeight -
                                      22)
                                  .clamp(
                                    0.0,
                                    math.max(0.0, constraints.maxHeight - 44),
                                  ),
                              child: Semantics(
                                label:
                                    [
                                      'Top left corner',
                                      'Top right corner',
                                      'Bottom right corner',
                                      'Bottom left corner',
                                    ][corner],
                                child: GestureDetector(
                                  key: ValueKey('ocr_corner_$corner'),
                                  dragStartBehavior: DragStartBehavior.down,
                                  behavior: HitTestBehavior.opaque,
                                  onPanUpdate: (details) {
                                    final dx =
                                        details.delta.dx / constraints.maxWidth;
                                    final dy =
                                        details.delta.dy /
                                        constraints.maxHeight;
                                    final minWidth = math.min(
                                      48 / constraints.maxWidth,
                                      region.width,
                                    );
                                    final minHeight = math.min(
                                      48 / constraints.maxHeight,
                                      region.height,
                                    );
                                    var left = region.left,
                                        right = region.right;
                                    var top = region.top,
                                        bottom = region.bottom;
                                    if (corner == 0 || corner == 3) {
                                      left = (left + dx).clamp(
                                        0.0,
                                        right - minWidth,
                                      );
                                    } else {
                                      right = (right + dx).clamp(
                                        left + minWidth,
                                        1.0,
                                      );
                                    }
                                    if (corner < 2) {
                                      top = (top + dy).clamp(
                                        0.0,
                                        bottom - minHeight,
                                      );
                                    } else {
                                      bottom = (bottom + dy).clamp(
                                        top + minHeight,
                                        1.0,
                                      );
                                    }
                                    setState(
                                      () =>
                                          region = Rect.fromLTRB(
                                            left,
                                            top,
                                            right,
                                            bottom,
                                          ),
                                    );
                                  },
                                  child: SizedBox.square(
                                    dimension: 44,
                                    child: Center(
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color:
                                              Theme.of(
                                                context,
                                              ).colorScheme.primary,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 3,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Colors.black38,
                                              blurRadius: 4,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              onPressed:
                  region.width >= .01 && region.height >= .01
                      ? () => Navigator.pop(context, region)
                      : null,
              icon: const Icon(Icons.document_scanner_outlined),
              label: const Text('Recognize selected region'),
            ),
          ),
        ],
      ),
    ),
  );
}
