import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Android bundles the Chinese recognizer, which also reads English/numbers.
/// iOS retains Latin until its native Chinese pod is configured and tested.
TextRecognitionScript get appOcrScript =>
    defaultTargetPlatform == TargetPlatform.android
        ? TextRecognitionScript.chinese
        : TextRecognitionScript.latin;

enum OcrLanguage {
  english('English', TextRecognitionScript.latin),
  malay('Malay', TextRecognitionScript.latin),
  chinese('Chinese', TextRecognitionScript.chinese),
  mixed('Mixed languages', TextRecognitionScript.chinese);

  const OcrLanguage(this.label, this.script);
  final String label;
  final TextRecognitionScript script;
}

List<OcrLanguage> get availableOcrLanguages => [
  OcrLanguage.english,
  OcrLanguage.malay,
  if (defaultTargetPlatform == TargetPlatform.android) ...[
    OcrLanguage.chinese,
    OcrLanguage.mixed,
  ],
];
