import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../data/table_embed_model.dart';
import '../data/textdoc_attachment_embed.dart';
import 'note_export_service.dart';

/// Exports the persisted rich Delta, including staged table edits supplied by
/// the editor. Media that cannot play in a PDF is identified by filename.
class TextDocExportService {
  Future<Uint8List> buildPdf({
    required String title,
    required List<dynamic> delta,
  }) async {
    final regular = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Bold.ttf'),
    );
    final mono = pw.Font.ttf(
      await rootBundle.load('assets/fonts/NotoSansMono.ttf'),
    );
    final pdf = pw.Document(title: title);
    final content = <pw.Widget>[
      pw.Text(
        title.trim().isEmpty ? 'Untitled' : title,
        style: pw.TextStyle(font: bold, fontSize: 30),
      ),
      pw.SizedBox(height: 22),
    ];
    final runs = <(String, Map<String, dynamic>)>[];
    var number = 0;
    void flush(Map<String, dynamic> block) {
      final header = block['header'];
      final size =
          header == 1
              ? 25.0
              : header == 2
              ? 21.0
              : header == 3
              ? 17.0
              : 12.0;
      final code = block['code-block'] == true,
          quote = block['blockquote'] == true;
      final list = block['list'];
      String prefix = '';
      if (list == 'ordered') {
        prefix = '${++number}. ';
      } else {
        number = 0;
        if (list == 'bullet') prefix = '• ';
        if (list == 'unchecked') prefix = '[ ] ';
        if (list == 'checked') prefix = '[x] ';
      }
      final spans = <pw.InlineSpan>[
        if (prefix.isNotEmpty) pw.TextSpan(text: prefix),
        for (final run in runs)
          pw.TextSpan(
            text: run.$1,
            style: pw.TextStyle(
              font:
                  code
                      ? mono
                      : run.$2['italic'] == true
                      ? (run.$2['bold'] == true || header != null
                          ? pw.Font.helveticaBoldOblique()
                          : pw.Font.helveticaOblique())
                      : run.$2['bold'] == true || header != null
                      ? bold
                      : regular,
              fontFallback: [regular],
              fontStyle:
                  run.$2['italic'] == true
                      ? pw.FontStyle.italic
                      : pw.FontStyle.normal,
              color: _color(run.$2['color']),
              background:
                  run.$2['background'] == null
                      ? null
                      : pw.BoxDecoration(
                        color: _color(run.$2['background'], fallback: null),
                      ),
              decoration: pw.TextDecoration.combine([
                if (run.$2['underline'] == true) pw.TextDecoration.underline,
                if (run.$2['strike'] == true) pw.TextDecoration.lineThrough,
              ]),
            ),
          ),
      ];
      content.add(
        pw.Padding(
          padding: pw.EdgeInsets.only(
            left:
                (block['indent'] is int ? (block['indent'] as int) * 16.0 : 0) +
                (quote ? 14 : 0),
            bottom: header != null ? 12 : 7,
          ),
          child: pw.RichText(
            textAlign: switch (block['align']) {
              'center' => pw.TextAlign.center,
              'right' => pw.TextAlign.right,
              'justify' => pw.TextAlign.justify,
              _ => pw.TextAlign.left,
            },
            text: pw.TextSpan(
              style: pw.TextStyle(fontSize: size, font: regular),
              children: spans.isEmpty ? [const pw.TextSpan(text: ' ')] : spans,
            ),
          ),
        ),
      );
      runs.clear();
    }

    for (final raw in delta) {
      final insert = raw['insert'];
      final attrs = Map<String, dynamic>.from(raw['attributes'] as Map? ?? {});
      if (insert is String) {
        final parts = insert.split('\n');
        for (var i = 0; i < parts.length; i++) {
          if (parts[i].isNotEmpty) runs.add((parts[i], attrs));
          if (i < parts.length - 1) flush(attrs);
        }
        continue;
      }
      if (runs.isNotEmpty) flush({});
      final table = JMTableEmbedData.tryFromDeltaInsert(insert);
      if (table != null) {
        content.add(
          pw.Table(
            columnWidths: {
              for (var c = 0; c < table.columnCount; c++)
                c: pw.FlexColumnWidth(
                  c < table.columnWeights.length ? table.columnWeights[c] : 1,
                ),
            },
            border:
                table.showBorders && !table.isColumns
                    ? pw.TableBorder.all(color: PdfColors.grey500, width: .5)
                    : null,
            children: [
              for (var r = 0; r < table.rows.length; r++)
                pw.TableRow(
                  children: [
                    for (var c = 0; c < table.columnCount; c++)
                      pw.Container(
                        padding: pw.EdgeInsets.all(table.compact ? 5 : 9),
                        color:
                            table.cellColors['$r:$c'] == null
                                ? null
                                : PdfColor.fromInt(table.cellColors['$r:$c']!),
                        child: pw.Text(
                          table.rows[r][c],
                          style: pw.TextStyle(font: regular, fontSize: 11),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        );
        content.add(pw.SizedBox(height: 16));
        continue;
      }
      final attachment = JMTextDocAttachmentData.tryFromDeltaInsert(insert);
      if (attachment != null) {
        content.add(
          pw.Paragraph(
            text:
                '${attachment.kind == JMTextDocAttachmentKind.audio ? 'Audio' : 'Attachment'}: ${attachment.fileName}',
          ),
        );
      } else if (insert is Map && insert['image'] is String) {
        final path = insert['image'] as String;
        final file = File(path);
        if (!await file.exists()) {
          throw StateError(
            'An image is unavailable on this device; restore it before exporting',
          );
        }
        content.add(
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 10),
            child: pw.Image(
              pw.MemoryImage(await file.readAsBytes()),
              width: 475,
              height: 350,
              fit: pw.BoxFit.contain,
            ),
          ),
        );
      } else if (insert is Map && insert['video'] is String) {
        final name = File(insert['video'] as String).uri.pathSegments.last;
        content.add(
          pw.Paragraph(text: 'Video: $name (open in the document to play)'),
        );
      } else {
        throw StateError('This document contains an unsupported block');
      }
    }
    if (runs.isNotEmpty) flush({});
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(52),
        maxPages: 500,
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        footer:
            (context) => pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                '${context.pageNumber}',
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: PdfColors.grey600,
                ),
              ),
            ),
        build: (_) => content,
      ),
    );
    return pdf.save(enableEventLoopBalancing: true);
  }

  PdfColor? _color(Object? value, {PdfColor? fallback = PdfColors.black}) {
    if (value is! String) return fallback;
    final parsed = int.tryParse(value.replaceFirst('#', ''), radix: 16);
    if (parsed == null) return fallback;
    // Automatic dark-canvas white remains legible on exported white paper.
    if (parsed == 0xffffff) return PdfColors.black;
    return PdfColor.fromInt(0xff000000 | parsed);
  }

  Future<void> share({
    required String title,
    required List<dynamic> delta,
    Rect? sharePositionOrigin,
    void Function()? onPrepared,
  }) async {
    final bytes = await buildPdf(title: title, delta: delta);
    onPrepared?.call();
    await Printing.sharePdf(
      bytes: bytes,
      filename: '${NoteExportService.sanitizeFileName(title)}.pdf',
      bounds: sharePositionOrigin,
    );
  }

  Future<String?> save({
    required String title,
    required List<dynamic> delta,
  }) async {
    final bytes = await buildPdf(title: title, delta: delta);
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Export document',
      fileName: '${NoteExportService.sanitizeFileName(title)}.pdf',
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      bytes: bytes,
    );
    if (path != null && !Platform.isAndroid && !Platform.isIOS) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    return path;
  }
}
