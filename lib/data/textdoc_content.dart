import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'table_embed_model.dart';
import 'structured_ocr.dart';

/// Use the same saved-content repairs and fallback for editor and preview.
quill.Document decodeTextDocContent(List<dynamic>? delta, String plainText) {
  if (delta != null) {
    try {
      return quill.Document.fromJson(
        normalizeOrderedListSpacing(normalizeJMTableDelta(delta)),
      );
    } catch (_) {
      // Keep legacy/plain text readable if a saved rich-text delta is invalid.
    }
  }
  return quill.Document()..insert(0, plainText);
}
