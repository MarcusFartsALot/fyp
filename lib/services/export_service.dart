// lib/services/export_service.dart
// Export and Sharing Module from the proposal.
// Generates PDF exports of structured notes for sharing.

import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:open_filex/open_filex.dart';
import '../models/models.dart';
import '../config/app_config.dart';

class ExportService {
  static final ExportService _instance = ExportService._internal();
  factory ExportService() => _instance;
  ExportService._internal();

  /// Exports a structured note as a PDF file.
  Future<File> exportToPdf({
    required String pageTitle,
    required StructuredNote note,
    List<Tag> tags = const [],
  }) async {
    final pdf = pw.Document(
      title: pageTitle,
      author: AppConfig.appName,
    );

    final rich = note.richTextContent;
    final title = rich?['title'] as String? ?? pageTitle;
    final summary = rich?['summary'] as String? ?? '';
    final keyPoints =
        (rich?['key_points'] as List?)?.cast<String>() ?? [];
    final sections = (rich?['sections'] as List?)
        ?.map((s) => s as Map<String, dynamic>)
        .toList() ??
        [];
    final actionItems =
        (rich?['action_items'] as List?)?.cast<String>() ?? [];
    final keywords =
        (rich?['keywords'] as List?)?.cast<String>() ?? [];

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        header: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('J&M Notes',
                    style: pw.TextStyle(
                        fontSize: 10,
                        color: PdfColors.blueGrey400)),
                pw.Text(
                  _formatDate(note.updatedAt),
                  style: pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.blueGrey400),
                ),
              ],
            ),
            pw.Divider(color: PdfColors.blueGrey200),
            pw.SizedBox(height: 4),
          ],
        ),
        build: (context) => [
          // Title
          pw.Text(
            title,
            style: pw.TextStyle(
                fontSize: 24,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.indigo900),
          ),
          pw.SizedBox(height: 8),

          // Tags
          if (tags.isNotEmpty) ...[
            pw.Wrap(
              spacing: 6,
              children: tags
                  .map((t) => pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                    horizontal: 8, vertical: 3),
                decoration: pw.BoxDecoration(
                  color: PdfColors.indigo50,
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Text(t.name,
                    style: const pw.TextStyle(
                        fontSize: 9,
                        color: PdfColors.indigo700)),
              ))
                  .toList(),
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
                border: pw.Border.all(color: PdfColors.cyan200),
              ),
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
                      style: const pw.TextStyle(
                          fontSize: 11, lineSpacing: 4)),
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
                          style: const pw.TextStyle(
                              fontSize: 11, lineSpacing: 3))),
                ],
              ),
            )),
            pw.SizedBox(height: 16),
          ],

          // Sections
          ...sections.map((s) {
            final heading = s['heading'] as String? ?? '';
            final content = s['content'] as String? ?? '';
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (heading.isNotEmpty) ...[
                  pw.Text(heading,
                      style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 13,
                          color: PdfColors.indigo700)),
                  pw.SizedBox(height: 4),
                ],
                if (content.isNotEmpty) ...[
                  pw.Text(content,
                      style: const pw.TextStyle(
                          fontSize: 11, lineSpacing: 4)),
                  pw.SizedBox(height: 14),
                ],
              ],
            );
          }),

          // Action Items
          if (actionItems.isNotEmpty) ...[
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColors.amber50,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: PdfColors.amber200),
              ),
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
                    child: pw.Row(
                      children: [
                        pw.Text('☐ ',
                            style: const pw.TextStyle(
                                fontSize: 11)),
                        pw.Expanded(
                            child: pw.Text(a,
                                style: const pw.TextStyle(
                                    fontSize: 11))),
                      ],
                    ),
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
            pw.SizedBox(height: 6),
            pw.Text(keywords.join(' · '),
                style: const pw.TextStyle(
                    fontSize: 10, color: PdfColors.blueGrey600)),
          ],

          // Footer note
          pw.SizedBox(height: 24),
          pw.Divider(color: PdfColors.blueGrey200),
          pw.Text(
            'Generated by ${AppConfig.appName} · AI-Powered Notes',
            style: const pw.TextStyle(
                fontSize: 9, color: PdfColors.blueGrey400),
          ),
        ],
      ),
    );

    final dir = await getTemporaryDirectory();
    final safeTitle = title
        .replaceAll(RegExp(r'[^\w\s-]'), '')
        .replaceAll(RegExp(r'\s+'), '_')
        .toLowerCase();
    final file = File('${dir.path}/${safeTitle}_notes.pdf');
    await file.writeAsBytes(await pdf.save());
    return file;
  }

  /// Opens the OS share sheet with the exported PDF.
  Future<void> sharePdf(File file, String title) async {
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf')],
      subject: title,
      text: 'Notes exported from ${AppConfig.appName}',
    );
  }

  /// Opens the PDF in an external viewer.
  Future<void> openPdf(File file) async {
    await OpenFilex.open(file.path);
  }

  String _formatDate(DateTime dt) {
    final months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }
}