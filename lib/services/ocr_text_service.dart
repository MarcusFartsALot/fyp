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
      final result = await recognizer.processImage(
        InputImage.fromFilePath(imagePath),
      );
      return result.blocks
          .map((block) => block.text.trim())
          .where((text) => text.isNotEmpty)
          .join('\n\n');
    } finally {
      await recognizer.close();
    }
  }
}
