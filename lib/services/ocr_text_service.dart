import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

abstract interface class JMOcrTextService {
  Future<String> recognizeImage(String imagePath);
}

class GoogleMlKitOcrTextService implements JMOcrTextService {
  const GoogleMlKitOcrTextService();

  @override
  Future<String> recognizeImage(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      // ML Kit performs both text detection and recognition on the phone.
      // Keep its block order and paragraph gaps for the editable formatter.
      final inputImage = InputImage.fromFile(File(imagePath));
      final result = await recognizer.processImage(inputImage);
      return result.blocks
          .map((block) => block.text.trim())
          .where((text) => text.isNotEmpty)
          .join('\n\n');
    } finally {
      await recognizer.close();
    }
  }
}
