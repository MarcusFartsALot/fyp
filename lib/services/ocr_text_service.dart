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

/// Keep the blocks and line breaks supplied by ML Kit in their original order.
Future<String> recognizeMlKitText(
  TextRecognizer recognizer,
  String imagePath,
) async {
  final result = await recognizer.processImage(
    InputImage.fromFilePath(imagePath),
  );
  final blocks = result.blocks
      .map((block) => block.text)
      .where((text) => text.trim().isNotEmpty)
      .join('\n\n');
  return blocks.isEmpty ? result.text : blocks;
}
