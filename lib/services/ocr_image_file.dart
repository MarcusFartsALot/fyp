import 'dart:math' as math;
import 'dart:ui' as ui;

/// Decode on the engine's image worker without copying the encoded file into
/// the Dart heap. A bounded framing image never replaces the source for OCR.
Future<ui.Image> decodeOcrFile(String path, {int? longestEdge}) async {
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  ui.ImageDescriptor? descriptor;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final scale =
        longestEdge == null
            ? 1.0
            : math.min(
              1.0,
              longestEdge / math.max(descriptor.width, descriptor.height),
            );
    final codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (descriptor.width * scale).round()),
      targetHeight: math.max(1, (descriptor.height * scale).round()),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  } finally {
    descriptor?.dispose();
    buffer.dispose();
  }
}
