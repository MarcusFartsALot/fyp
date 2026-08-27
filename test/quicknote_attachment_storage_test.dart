import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/textdoc_attachment_embed.dart';
import 'package:jm_notes/services/quicknote_attachment_storage.dart';

void main() {
  test('QuickNote attachments persist in a device-local manifest', () async {
    final root = await Directory.systemTemp.createTemp(
      'jm_quicknote_attachment_test_',
    );
    addTearDown(() => root.delete(recursive: true));
    final source = File('${root.path}${Platform.pathSeparator}photo.jpg');
    await source.writeAsBytes(<int>[1, 2, 3]);
    final ids = <String>['stored', 'attachment'].iterator;
    final storage = QuickNoteAttachmentStorage(
      documentsDirectory: () async =>
          Directory('${root.path}${Platform.pathSeparator}documents'),
      idGenerator: () {
        ids.moveNext();
        return ids.current;
      },
    );

    final saved = await storage.persistPickedFile(
      pageId: 'page/1',
      sourcePath: source.path,
      displayName: '  Lecture photo.jpg  ',
      kind: JMTextDocAttachmentKind.image,
    );
    final restored = await storage.load('page/1');

    expect(restored, hasLength(1));
    expect(restored.single.id, saved.id);
    expect(restored.single.kind, JMTextDocAttachmentKind.image);
    expect(restored.single.fileName, 'Lecture photo.jpg');
    expect(await File(restored.single.path).exists(), isTrue);
  });

  test('audio recordings can be registered in the page manifest', () async {
    final root = await Directory.systemTemp.createTemp(
      'jm_quicknote_recording_test_',
    );
    addTearDown(() => root.delete(recursive: true));
    final ids = <String>['recording', 'attachment'].iterator;
    final storage = QuickNoteAttachmentStorage(
      documentsDirectory: () async => root,
      idGenerator: () {
        ids.moveNext();
        return ids.current;
      },
    );

    final recordingPath = await storage.createRecordingPath('page-voice');
    await File(recordingPath).writeAsBytes(<int>[1, 2, 3, 4]);
    final registered = await storage.registerRecording(
      pageId: 'page-voice',
      path: recordingPath,
    );

    expect(registered.kind, JMTextDocAttachmentKind.audio);
    expect(registered.fileName, 'Audio recording.m4a');
    expect(registered.mimeType, 'audio/mp4');
    expect(registered.sizeBytes, 4);
    expect(await storage.load('page-voice'), hasLength(1));
  });

  test(
    'removing a QuickNote attachment removes its file and manifest entry',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jm_quicknote_attachment_remove_test_',
      );
      addTearDown(() => root.delete(recursive: true));
      final source = File('${root.path}${Platform.pathSeparator}notes.pdf');
      await source.writeAsBytes(<int>[9, 8, 7]);
      var nextId = 0;
      final storage = QuickNoteAttachmentStorage(
        documentsDirectory: () async => root,
        idGenerator: () => 'id-${nextId++}',
      );
      final saved = await storage.persistPickedFile(
        pageId: 'page-2',
        sourcePath: source.path,
        displayName: 'Notes.pdf',
        kind: JMTextDocAttachmentKind.file,
      );

      await storage.remove(pageId: 'page-2', attachmentId: saved.id);

      expect(await storage.load('page-2'), isEmpty);
      expect(await File(saved.path).exists(), isFalse);
    },
  );

  test(
    'removal never deletes a path outside the page attachment directory',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jm_quicknote_attachment_safety_test_',
      );
      addTearDown(() => root.delete(recursive: true));
      final external = File(
        '${root.path}${Platform.pathSeparator}keep.txt',
      );
      await external.writeAsString('keep');
      final pageDirectory = Directory(
        '${root.path}${Platform.pathSeparator}jm_notes'
        '${Platform.pathSeparator}quicknote_attachments'
        '${Platform.pathSeparator}page-safe',
      );
      await pageDirectory.create(recursive: true);
      final manifest = File(
        '${pageDirectory.path}${Platform.pathSeparator}attachments.json',
      );
      await manifest.writeAsString(
        jsonEncode([
          {
            'version': 1,
            'id': 'outside',
            'kind': 'file',
            'path': external.path,
            'fileName': 'keep.txt',
            'sizeBytes': await external.length(),
            'mimeType': 'text/plain',
          },
        ]),
      );
      final storage = QuickNoteAttachmentStorage(
        documentsDirectory: () async => root,
      );

      await storage.remove(
        pageId: 'page-safe',
        attachmentId: 'outside',
      );

      expect(await external.exists(), isTrue);
      expect(await storage.load('page-safe'), isEmpty);
    },
  );

  test('a malformed manifest is treated as empty', () async {
    final root = await Directory.systemTemp.createTemp(
      'jm_quicknote_attachment_manifest_test_',
    );
    addTearDown(() => root.delete(recursive: true));
    final pageDirectory = Directory(
      '${root.path}${Platform.pathSeparator}jm_notes'
      '${Platform.pathSeparator}quicknote_attachments'
      '${Platform.pathSeparator}page-broken',
    );
    await pageDirectory.create(recursive: true);
    await File(
      '${pageDirectory.path}${Platform.pathSeparator}attachments.json',
    ).writeAsString('{not-json');
    final storage = QuickNoteAttachmentStorage(
      documentsDirectory: () async => root,
    );

    expect(await storage.load('page-broken'), isEmpty);
  });
}
