import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class JMOcrTextBlock {
  const JMOcrTextBlock({
    required this.text,
    required this.top,
    required this.left,
  });

  final String text;
  final double top;
  final double left;
}

/// Produces the deterministic reading order required by the OCR use case:
/// top-to-bottom and, for blocks on the same visual row, left-to-right.
String orderRecognizedText(Iterable<JMOcrTextBlock> blocks) {
  final ordered = blocks
      .where((block) => block.text.trim().isNotEmpty)
      .toList(growable: false)
    ..sort((a, b) {
      final verticalDifference = (a.top - b.top).abs();
      if (verticalDifference <= 8) return a.left.compareTo(b.left);
      return a.top.compareTo(b.top);
    });
  return ordered.map((block) => block.text.trim()).join('\n').trim();
}

abstract interface class JMOcrTextService {
  Future<String> recognizeImage(String imagePath);
}

class GoogleMlKitOcrTextService implements JMOcrTextService {
  const GoogleMlKitOcrTextService();

  @override
  Future<String> recognizeImage(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      // Keep the same ML Kit lifecycle as the teammate's individual OCR
      // module: File -> InputImage -> processImage -> trimmed recognized text.
      final inputImage = InputImage.fromFile(File(imagePath));
      final result = await recognizer.processImage(inputImage);
      return result.text.trim();
    } finally {
      await recognizer.close();
    }
  }
}
