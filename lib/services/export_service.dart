// lib/services/export_service.dart
// Uses share_plus ^10.0.0 — API is Share.shareXFiles() (same as 9.x).
// share_plus 12+ changed to SharePlus.instance.share(ShareParams(...)),
// so if you ever upgrade past 11.x, update sharePdf() below accordingly.
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../config/app_config.dart';

class ExportService {
  static final ExportService _i = ExportService._();
  factory ExportService() => _i;
  ExportService._();

  /// Builds a PDF from a StructuredNote and returns the temp [File].
  Future<File> exportToPdf({
    required String pageTitle,
    required StructuredNote note,
    List<Tag> tags = const [],
  }) async {
    final pdf   = pw.Document(title: pageTitle, author: AppConfig.appName);
    final rich  = note.richTextContent;

    final title       = rich?['title']        as String? ?? pageTitle;
    final summary     = rich?['summary']      as String? ?? '';
    final keyPoints   = (rich?['key_points']  as List?)?.cast<String>() ?? [];
    final sections    = (rich?['sections']    as List?)
        ?.map((s) => s as Map<String, dynamic>).toList() ?? [];
    final actionItems = (rich?['action_items'] as List?)?.cast<String>() ?? [];
    final keywords    = (rich?['keywords']    as List?)?.cast<String>() ?? [];

    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      header: (_) => pw.Column(children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(AppConfig.appName,
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.blueGrey400)),
            pw.Text(_fmtDate(note.updatedAt),
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.blueGrey400)),
          ],
        ),
        pw.Divider(color: PdfColors.blueGrey200),
        pw.SizedBox(height: 4),
      ]),
      build: (_) => [
        // Title
        pw.Text(title,
            style: pw.TextStyle(
                fontSize: 22,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.indigo900)),
        pw.SizedBox(height: 8),

        // Tags
        if (tags.isNotEmpty) ...[
          pw.Wrap(
            spacing: 6,
            children: tags.map((t) => pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: pw.BoxDecoration(
                  color: PdfColors.indigo50,
                  borderRadius: pw.BorderRadius.circular(6)),
              child: pw.Text(t.name,
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.indigo700)),
            )).toList(),
          ),
          pw.SizedBox(height: 12),
        ],

        // Summary
        if (summary.isNotEmpty) ...[
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
                color: PdfColors.cyan50,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: PdfColors.cyan200)),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Summary',
                    style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 11,
                        color: PdfColors.cyan800)),
                pw.SizedBox(height: 4),
                pw.Text(summary,
                    style: const pw.TextStyle(fontSize: 11, lineSpacing: 4)),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
        ],

        // Key Points
        if (keyPoints.isNotEmpty) ...[
          pw.Text('Key Points',
              style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 14,
                  color: PdfColors.indigo800)),
          pw.SizedBox(height: 6),
          ...keyPoints.map((p) => pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('• ',
                    style: pw.TextStyle(
                        color: PdfColors.indigo600,
                        fontWeight: pw.FontWeight.bold)),
                pw.Expanded(
                    child: pw.Text(p,
                        style: const pw.TextStyle(fontSize: 11, lineSpacing: 3))),
              ],
            ),
          )),
          pw.SizedBox(height: 16),
        ],

        // Sections
        ...sections.map((s) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if ((s['heading'] as String?)?.isNotEmpty == true) ...[
              pw.Text(s['heading'] as String,
                  style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 13,
                      color: PdfColors.indigo700)),
              pw.SizedBox(height: 4),
            ],
            if ((s['content'] as String?)?.isNotEmpty == true) ...[
              pw.Text(s['content'] as String,
                  style: const pw.TextStyle(fontSize: 11, lineSpacing: 4)),
              pw.SizedBox(height: 14),
            ],
          ],
        )),

        // Action Items
        if (actionItems.isNotEmpty) ...[
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
                color: PdfColors.amber50,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: PdfColors.amber200)),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Action Items',
                    style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 11,
                        color: PdfColors.amber800)),
                pw.SizedBox(height: 6),
                ...actionItems.map((a) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 3),
                  child: pw.Row(children: [
                    pw.Text('☐ ', style: const pw.TextStyle(fontSize: 11)),
                    pw.Expanded(
                        child: pw.Text(a,
                            style: const pw.TextStyle(fontSize: 11))),
                  ]),
                )),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
        ],

        // Keywords
        if (keywords.isNotEmpty) ...[
          pw.Text('Keywords',
              style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 12,
                  color: PdfColors.indigo800)),
          pw.SizedBox(height: 4),
          pw.Text(keywords.join(' · '),
              style: const pw.TextStyle(
                  fontSize: 10, color: PdfColors.blueGrey600)),
        ],

        pw.SizedBox(height: 24),
        pw.Divider(color: PdfColors.blueGrey200),
        pw.Text('Generated by ${AppConfig.appName}',
            style: const pw.TextStyle(
                fontSize: 9, color: PdfColors.blueGrey400)),
      ],
    ));

    final dir      = await getTemporaryDirectory();
    final safeName = title
        .replaceAll(RegExp(r'[^\w\s-]'), '')
        .replaceAll(RegExp(r'\s+'), '_')
        .toLowerCase();
    final file = File('${dir.path}/${safeName}_notes.pdf');
    await file.writeAsBytes(await pdf.save());
    return file;
  }

  /// Opens the OS share sheet with the PDF.
  /// share_plus 10.x API: Share.shareXFiles()
  Future<void> sharePdf(File file, String title) async {
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf')],
      subject: title,
      text: 'Notes from ${AppConfig.appName}',
    );
  }

  String _fmtDate(DateTime dt) {
    const months = [
      'Jan','Feb','Mar','Apr','May','Jun',
      'Jul','Aug','Sep','Oct','Nov','Dec'
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }
}