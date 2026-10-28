import 'dart:typed_data';
import 'text_document_model.dart';

typedef LibraryPreviewKey =
    ({String userId, String pageId, String type, DateTime updatedAt});

class LibraryPreviewData {
  const LibraryPreviewData({this.image, this.document});
  final Uint8List? image;
  final TextDocument? document;
}
