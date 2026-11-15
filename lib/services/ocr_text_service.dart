import 'dart:math' as math;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../config/ocr_config.dart';

abstract interface class JMOcrTextService {
  Future<String> recognizeImage(String imagePath);
}

class GoogleMlKitOcrTextService implements JMOcrTextService {
  const GoogleMlKitOcrTextService({this.language = OcrLanguage.english});
  final OcrLanguage language;

  @override
  Future<String> recognizeImage(String imagePath) async {
    final recognizer = TextRecognizer(script: language.script);
    try {
      return await recognizeMlKitText(recognizer, imagePath);
    } finally {
      await recognizer.close();
    }
  }
}

Future<String> recognizeMlKitText(
  TextRecognizer recognizer,
  String imagePath, {
  bool usePageLayout = false,
}) async {
  final result = await recognizer.processImage(
    InputImage.fromFilePath(imagePath),
  );
  final blocks =
      result.blocks.where((block) => block.text.trim().isNotEmpty).toList();
  if (blocks.isEmpty) return result.text;
  final ordered = usePageLayout ? _orderOcrBlocks(blocks) : blocks;
  return ordered.map((block) => block.text).join('\n\n');
}

/// Follow whitespace between regions of a left-to-right page. Preserve ML
/// Kit's order inside regions where the boxes don't indicate a clear split.
List<TextBlock> _orderOcrBlocks(List<TextBlock> blocks) {
  if (blocks.length < 2 ||
      blocks.any(
        (block) => !block.boundingBox.isFinite || block.boundingBox.isEmpty,
      )) {
    return blocks;
  }
  final lineHeights = [
    for (final block in blocks)
      block.boundingBox.height / block.text.split('\n').length,
  ]..sort();
  final lineHeight = lineHeights[lineHeights.length ~/ 2];

  final ordered = <TextBlock>[];
  void read(List<TextBlock> region, int depth) {
    if (region.length > 1 && depth < 24) {
      final rows = _largestGap(region, vertical: true);
      final columns = _largestGap(region, vertical: false);
      final candidate =
          rows != null && (columns == null || rows.gap >= columns.gap)
              ? rows
              : columns;
      if (candidate != null && candidate.gap >= 2 * lineHeight) {
        final before = <TextBlock>[];
        final after = <TextBlock>[];
        for (final block in region) {
          final box = block.boundingBox;
          final start = candidate.vertical ? box.top : box.left;
          (start < candidate.boundary ? before : after).add(block);
        }
        read(before, depth + 1);
        read(after, depth + 1);
        return;
      }
    }
    ordered.addAll(region);
  }

  read(blocks, 0);
  return ordered;
}

({double gap, double boundary, bool vertical})? _largestGap(
  List<TextBlock> blocks, {
  required bool vertical,
}) {
  double start(TextBlock block) =>
      vertical ? block.boundingBox.top : block.boundingBox.left;
  double end(TextBlock block) =>
      vertical ? block.boundingBox.bottom : block.boundingBox.right;

  final sorted = [...blocks]..sort((a, b) => start(a).compareTo(start(b)));
  var edge = end(sorted.first);
  var gap = 0.0;
  var boundary = 0.0;
  for (final block in sorted.skip(1)) {
    final next = start(block);
    if (next - edge > gap) {
      gap = next - edge;
      boundary = next;
    }
    edge = math.max(edge, end(block));
  }
  return gap > 0 ? (gap: gap, boundary: boundary, vertical: vertical) : null;
}
