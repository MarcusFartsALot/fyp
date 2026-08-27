import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/textdoc_attachment_embed.dart';
import 'package:jm_notes/services/textdoc_attachment_storage.dart';

void main() {
  const attachment = JMTextDocAttachmentData(
    id: 'attachment-1',
    kind: JMTextDocAttachmentKind.audio,
    path: r'C:\notes\recording.m4a',
    fileName: 'Audio recording.m4a',
    sizeBytes: 2048,
    mimeType: 'audio/mp4',
  );

  test('attachment metadata survives JSON serialization', () {
    final restored = JMTextDocAttachmentData.tryFromData(attachment.toJson());

    expect(restored, isNotNull);
    expect(restored!.id, attachment.id);
    expect(restored.kind, JMTextDocAttachmentKind.audio);
    expect(restored.path, attachment.path);
    expect(restored.fileName, attachment.fileName);
    expect(restored.sizeBytes, attachment.sizeBytes);
    expect(restored.mimeType, attachment.mimeType);
  });

  test('Quill stores one attachment block and keeps its terminal newline', () {
    final controller = quill.QuillController.basic();

    insertJMTextDocAttachment(controller, attachment);

    final operations = controller.document.toDelta().toJson();
    final embeds = operations
        .map((operation) =>
            JMTextDocAttachmentData.tryFromDeltaInsert(operation['insert']))
        .whereType<JMTextDocAttachmentData>()
        .toList();
    expect(embeds, hasLength(1));
    expect(embeds.single.fileName, 'Audio recording.m4a');
    expect(operations.last['insert'], '\n');
    controller.dispose();
  });

  test('attachment insertion replaces the selected text once', () {
    final controller = quill.QuillController(
      document: quill.Document()..insert(0, 'replace me'),
      selection: const TextSelection(baseOffset: 0, extentOffset: 10),
    );

    insertJMTextDocAttachment(controller, attachment);

    final operations = controller.document.toDelta().toJson();
    expect(
      operations
          .where((operation) =>
              JMTextDocAttachmentData.tryFromDeltaInsert(
                operation['insert'],
              ) !=
              null)
          .length,
      1,
    );
    expect(controller.document.length, 2);
    controller.dispose();
  });

  test('picked files are copied into app-owned page storage', () async {
    final temporaryRoot = await Directory.systemTemp.createTemp(
      'jm_textdoc_attachment_test_',
    );
    addTearDown(() => temporaryRoot.delete(recursive: true));
    final source =
        File('${temporaryRoot.path}${Platform.pathSeparator}note.pdf');
    await source.writeAsBytes(<int>[1, 2, 3, 4]);
    final documents = Directory(
      '${temporaryRoot.path}${Platform.pathSeparator}documents',
    );
    final ids = <String>['stored-file', 'attachment-id'].iterator;
    final storage = TextDocAttachmentStorage(
      documentsDirectory: () async => documents,
      idGenerator: () {
        ids.moveNext();
        return ids.current;
      },
    );

    final stored = await storage.persistPickedFile(
      pageId: 'page/unsafe',
      sourcePath: source.path,
    );
    final described = await storage.describe(
      file: stored,
      displayName: 'Course notes.pdf',
      kind: JMTextDocAttachmentKind.file,
    );

    expect(await stored.exists(), isTrue);
    expect(stored.path, contains('page_unsafe'));
    expect(await stored.readAsBytes(), <int>[1, 2, 3, 4]);
    expect(described.id, 'attachment-id');
    expect(described.fileName, 'Course notes.pdf');
    expect(described.mimeType, 'application/pdf');
    expect(described.sizeBytes, 4);
  });

  test('media helpers distinguish videos and common MIME types', () {
    expect(isVideoPath('clip.MP4'), isTrue);
    expect(isVideoPath('photo.jpg'), isFalse);
    expect(mimeTypeForPath('recording.m4a'), 'audio/mp4');
    expect(mimeTypeForPath('unknown.custom'), isNull);
  });
}
