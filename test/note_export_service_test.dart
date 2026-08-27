import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/note_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('export filenames are portable and non-empty', () {
    expect(
      NoteExportService.sanitizeFileName('  My: Note?.txt  '),
      'My_ Note_.txt',
    );
    expect(NoteExportService.sanitizeFileName('CON'), 'CON_note');
    expect(NoteExportService.sanitizeFileName('   '), 'Untitled note');
  });

  test('text and PDF exports are persisted in the requested directory',
      () async {
    final directory = await Directory.systemTemp.createTemp('jm_export_test_');
    addTearDown(() => directory.delete(recursive: true));
    const service = NoteExportService();

    final textFile = await service.exportFile(
      title: 'Meeting notes',
      plainText: 'One\nTwo',
      format: NoteExportFormat.txt,
      destinationDirectory: directory,
    );
    final pdfFile = await service.exportFile(
      title: 'Meeting notes',
      plainText: '☐ Ringkasan mesyuarat\n• Selesai',
      format: NoteExportFormat.pdf,
      destinationDirectory: directory,
    );

    expect(await textFile.readAsString(), 'One\nTwo');
    expect(await pdfFile.length(), greaterThan(0));
    expect(textFile.path, isNot(pdfFile.path));
  });
}
