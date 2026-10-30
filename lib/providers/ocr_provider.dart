import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../widgets/pages/image_to_text_flow.dart';

/// Override this provider to inject another OCR engine or workflow in tests.
final imageToTextFlowProvider = Provider<ImageToTextFlow>(
  (ref) => ImageToTextFlow(),
);
