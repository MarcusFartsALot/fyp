import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

const jmTextDocAttachmentEmbedType = 'jm_notes_attachment';

enum JMTextDocAttachmentKind { image, video, audio, file }

/// Metadata describing locally stored note attachments.
///
/// The payload deliberately remains inside the existing Quill JSON column, so
/// adding attachments does not require a database or repository schema change.
class JMTextDocAttachmentData {
  const JMTextDocAttachmentData({
    required this.id,
    required this.kind,
    required this.path,
    required this.fileName,
    required this.sizeBytes,
    this.mimeType,
  });

  final String id;
  final JMTextDocAttachmentKind kind;
  final String path;
  final String fileName;
  final int sizeBytes;
  final String? mimeType;

  factory JMTextDocAttachmentData.fromJson(Map<Object?, Object?> json) {
    final id = json['id']?.toString().trim() ?? '';
    final path = json['path']?.toString().trim() ?? '';
    final fileName = json['fileName']?.toString().trim() ?? '';
    final kindName = json['kind']?.toString();
    final kind = JMTextDocAttachmentKind.values.firstWhere(
      (value) => value.name == kindName,
      orElse: () => JMTextDocAttachmentKind.file,
    );
    final rawSize = json['sizeBytes'];
    final sizeBytes = rawSize is num
        ? rawSize.toInt()
        : int.tryParse(rawSize?.toString() ?? '') ?? 0;
    if (id.isEmpty || path.isEmpty || fileName.isEmpty || sizeBytes < 0) {
      throw const FormatException('Invalid Text Document attachment data.');
    }
    return JMTextDocAttachmentData(
      id: id,
      kind: kind,
      path: path,
      fileName: fileName,
      sizeBytes: sizeBytes,
      mimeType: json['mimeType']?.toString(),
    );
  }

  static JMTextDocAttachmentData? tryFromData(Object? value) {
    try {
      final decoded = value is String ? jsonDecode(value) : value;
      if (decoded is! Map) return null;
      return JMTextDocAttachmentData.fromJson(
        Map<Object?, Object?>.from(decoded),
      );
    } catch (_) {
      return null;
    }
  }

  static JMTextDocAttachmentData? tryFromDeltaInsert(Object? insert) {
    if (insert is! Map) return null;
    try {
      final insertMap = Map<String, dynamic>.from(insert);
      final directData = insertMap[jmTextDocAttachmentEmbedType];
      if (directData != null) return tryFromData(directData);

      final customData = insertMap[quill.BlockEmbed.customType];
      if (customData is! String) return null;
      final customMap = jsonDecode(customData);
      if (customMap is! Map) return null;
      return tryFromData(customMap[jmTextDocAttachmentEmbedType]);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': 1,
        'id': id,
        'kind': kind.name,
        'path': path,
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        if (mimeType != null) 'mimeType': mimeType,
      };
}

void insertJMTextDocAttachment(
  quill.QuillController controller,
  JMTextDocAttachmentData attachment,
) {
  final selection = controller.selection;
  final index = selection.isValid
      ? selection.start
      : math.max(0, controller.document.length - 1);
  final replacedLength =
      selection.isValid ? selection.end - selection.start : 0;
  controller.replaceText(
    index,
    replacedLength,
    quill.BlockEmbed.custom(
      quill.CustomBlockEmbed(
        jmTextDocAttachmentEmbedType,
        jsonEncode(attachment.toJson()),
      ),
    ),
    TextSelection.collapsed(offset: index + 1),
  );
}
