import 'dart:io';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart'
    show MethodChannel, Uint8List, rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

/// File formats that can be produced directly from an editor's plain text.
enum NoteExportFormat {
  pdf('pdf', 'application/pdf'),
  txt('txt', 'text/plain');

  const NoteExportFormat(this.extension, this.mimeType);

  final String extension;
  final String mimeType;
}

/// Creates and shares note exports without depending on a particular editor.
///
/// Callers should pass their current controller snapshot so exports include
/// edits that have not reached SQLite or Supabase yet.
class NoteExportService {
  const NoteExportService();

  static Future<String?> savePdf(Uint8List bytes, String title) async {
    final name = '${sanitizeFileName(title)}.pdf';
    if (Platform.isAndroid) {
      return const MethodChannel(
        'jm_notes/pdf_export',
      ).invokeMethod<String>('savePdf', {'name': name, 'bytes': bytes});
    }
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Save PDF',
      fileName: name,
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      bytes: bytes,
    );
    if (path != null && !Platform.isIOS) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    return path;
  }

  /// Shares the current note as plain text without creating a file.
  Future<ShareResult> sharePlainText({
    required String title,
    required String plainText,
    Rect? sharePositionOrigin,
  }) {
    final safeTitle = _displayTitle(title);
    final shareText = plainText.trim().isEmpty ? safeTitle : plainText;
    return Share.share(
      shareText,
      subject: safeTitle,
      sharePositionOrigin: sharePositionOrigin,
    );
  }

  /// Writes a PDF or UTF-8 TXT export and returns the resulting file.
  ///
  /// When [destinationDirectory] is omitted, the export is written below the
  /// application's documents directory. Existing exports are not overwritten;
  /// a numeric suffix is appended when a filename is already present.
  Future<File> exportFile({
    required String title,
    required String plainText,
    required NoteExportFormat format,
    Directory? destinationDirectory,
  }) async {
    final directory = destinationDirectory ?? await _defaultExportDirectory();
    await directory.create(recursive: true);

    final baseName = _baseNameFor(title, format);
    final output = await _availableFile(directory, baseName, format.extension);
    return _writeExport(
      output: output,
      title: _displayTitle(title),
      plainText: plainText,
      format: format,
    );
  }

  /// Creates a temporary PDF or TXT export and opens the platform share sheet.
  Future<ShareResult> shareAsFile({
    required String title,
    required String plainText,
    required NoteExportFormat format,
    Rect? sharePositionOrigin,
  }) async {
    final temporaryRoot = await getTemporaryDirectory();
    final shareDirectory = Directory(
      '${temporaryRoot.path}${Platform.pathSeparator}jm_notes_share',
    );
    final file = await exportFile(
      title: title,
      plainText: plainText,
      format: format,
      destinationDirectory: shareDirectory,
    );

    return Share.shareXFiles(
      [XFile(file.path, mimeType: format.mimeType)],
      subject: _displayTitle(title),
      sharePositionOrigin: sharePositionOrigin,
    );
  }

  /// Converts a note title into a cross-platform safe filename stem.
  static String sanitizeFileName(
    String value, {
    String fallback = 'Untitled note',
    int maximumLength = 96,
  }) {
    if (maximumLength < 1) {
      throw ArgumentError.value(
        maximumLength,
        'maximumLength',
        'Must be greater than zero',
      );
    }

    var sanitized = value
        .trim()
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'[. ]+$'), '');

    if (sanitized.isEmpty || sanitized == '.' || sanitized == '..') {
      sanitized = fallback.trim();
    }
    if (sanitized.isEmpty) sanitized = 'Untitled note';

    sanitized = String.fromCharCodes(
      sanitized.runes.take(maximumLength),
    ).replaceAll(RegExp(r'[. ]+$'), '');

    final reservedStem = sanitized.split('.').first.toUpperCase();
    final isReservedWindowsName =
        reservedStem == 'CON' ||
        reservedStem == 'PRN' ||
        reservedStem == 'AUX' ||
        reservedStem == 'NUL' ||
        RegExp(r'^COM[1-9]$').hasMatch(reservedStem) ||
        RegExp(r'^LPT[1-9]$').hasMatch(reservedStem);
    if (isReservedWindowsName) sanitized = '${sanitized}_note';

    return sanitized;
  }

  Future<Directory> _defaultExportDirectory() async {
    final documents = await getApplicationDocumentsDirectory();
    return Directory(
      '${documents.path}${Platform.pathSeparator}JM Notes Exports',
    );
  }

  Future<File> _availableFile(
    Directory directory,
    String baseName,
    String extension,
  ) async {
    var candidate = File(
      '${directory.path}${Platform.pathSeparator}$baseName.$extension',
    );
    var suffix = 2;
    while (await candidate.exists()) {
      candidate = File(
        '${directory.path}${Platform.pathSeparator}'
        '$baseName ($suffix).$extension',
      );
      suffix++;
    }
    return candidate;
  }

  Future<File> _writeExport({
    required File output,
    required String title,
    required String plainText,
    required NoteExportFormat format,
  }) async {
    switch (format) {
      case NoteExportFormat.pdf:
        final bytes = await _buildPdf(title: title, plainText: plainText);
        return output.writeAsBytes(bytes, flush: true);
      case NoteExportFormat.txt:
        return output.writeAsString(plainText, flush: true);
    }
  }

  Future<List<int>> _buildPdf({
    required String title,
    required String plainText,
  }) async {
    final regularFont = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    );
    final boldFont = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Bold.ttf'),
    );
    final document = pw.Document();
    final normalizedText = plainText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\t', '    ')
        // Preserve the meaning of Quick Note list symbols even on PDF
        // readers whose font fallback does not contain these glyphs.
        .replaceAll('☐', '[ ]')
        .replaceAll('☑', '[x]')
        .replaceAll('☒', '[x]')
        .replaceAll('•', '-');

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(48, 48, 48, 44),
        theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
        build:
            (_) => [
              pw.Text(
                title,
                style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.blueGrey900,
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Divider(color: PdfColors.blueGrey200),
              pw.SizedBox(height: 14),
              pw.Text(
                normalizedText.isEmpty ? ' ' : normalizedText,
                style: const pw.TextStyle(
                  fontSize: 11,
                  lineSpacing: 3,
                  color: PdfColors.blueGrey900,
                ),
              ),
            ],
        footer:
            (context) => pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                style: const pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.blueGrey500,
                ),
              ),
            ),
      ),
    );
    return document.save(enableEventLoopBalancing: true);
  }

  String _baseNameFor(String title, NoteExportFormat format) {
    var baseName = sanitizeFileName(title);
    final extension = '.${format.extension}';
    if (baseName.toLowerCase().endsWith(extension)) {
      baseName = baseName.substring(0, baseName.length - extension.length);
      baseName = sanitizeFileName(baseName);
    }
    return baseName;
  }

  String _displayTitle(String title) {
    final trimmed = title.trim();
    return trimmed.isEmpty ? 'Untitled note' : trimmed;
  }
}
