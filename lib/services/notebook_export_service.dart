import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../data/notebook_element.dart';
import '../data/notebook_model.dart';
import '../data/notebook_page_model.dart';
import '../data/notebook_page_settings.dart';
import '../widgets/notebook/notebook_background.dart';
import '../widgets/notebook/notebook_ink_painter.dart';
import '../widgets/notebook/notebook_shape_painter.dart';
import '../widgets/notebook/notebook_text_editor.dart';
import 'note_export_service.dart';
import 'notebook_pdf_cache.dart';

final notebookExportServiceProvider = Provider(
  (ref) => NotebookExportService(),
);

/// A flattened PDF preserves the same ink, fonts, images and shape painters as
/// the editor. Viewport zoom, selection handles, the ruler and laser are omitted.
class NotebookExportService {
  NotebookExportService({NotebookPdfCache? pdfCache})
    : pdfCache = pdfCache ?? NotebookPdfCache.shared;
  final NotebookPdfCache pdfCache;

  Future<Uint8List> buildPdf({
    required String title,
    required Notebook notebook,
    required List<NotebookPage> pages,
    ValueChanged<int>? onProgress,
  }) async {
    if (pages.isEmpty) throw StateError('There are no pages to export.');
    final document = pw.Document(title: title, author: 'J&M Notes');
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      final png = await renderPage(notebook, page);
      final ratio = notebookDisplayRatio(notebook, page);
      final portraitWidth = switch (notebook.size) {
        'Letter' => 612.0,
        'A5' => 419.53,
        _ => 595.28,
      };
      final portraitRatio =
          notebook.size == 'Letter' ? 8.5 / 11 : 1 / math.sqrt2;
      final sourceWidth =
          page.backgroundType == NotebookBackgroundType.pdf
              ? page.canvasWidth
              : notebook.orientation == NotebookOrientation.landscape
              ? portraitWidth / portraitRatio
              : portraitWidth;
      final sourceHeight = sourceWidth / notebookSceneRatio(notebook, page);
      final rotated = NotebookPageSettings.of(page.elements).quarterTurns.isOdd;
      final width = rotated ? sourceHeight : sourceWidth;
      final image = pw.MemoryImage(png);
      document.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(width, width / ratio, marginAll: 0),
          build: (_) => pw.Image(image, fit: pw.BoxFit.fill),
        ),
      );
      onProgress?.call(i + 1);
    }
    return document.save();
  }

  Future<Uint8List> renderPage(
    Notebook notebook,
    NotebookPage page, {
    int targetWidth = 1600,
  }) async {
    final ratio = notebookSceneRatio(notebook, page);
    // Bound extreme PDF aspect ratios as well as normal A4 pages.
    final width = math.min(targetWidth.toDouble(), 2600 * ratio);
    final size = Size(width, width / ratio);
    final turns = NotebookPageSettings.of(page.elements).quarterTurns;
    final outputSize = turns.isOdd ? Size(size.height, size.width) : size;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.translate(outputSize.width / 2, outputSize.height / 2);
    canvas.rotate(turns * math.pi / 2);
    canvas.translate(-size.width / 2, -size.height / 2);
    canvas.clipRect(Offset.zero & size);
    final images = <ui.Image>[];
    ui.Picture? picture;
    ui.Image? output;
    try {
      if (page.backgroundType == NotebookBackgroundType.pdf) {
        final path = notebook.localPdfPath;
        if (path == null) {
          throw StateError('Download the PDF on this device before exporting.');
        }
        final background = await pdfCache.page((
          path: path,
          page: page.pdfPageNumber!,
          width: NotebookPdfCache.renderWidth(width),
        ));
        images.add(background);
        paintImage(
          canvas: canvas,
          rect: Offset.zero & size,
          image: background,
          fit: BoxFit.fill,
        );
      } else {
        PaperTemplatePainter(
          page.paperTemplate ?? PaperTemplate.blank,
        ).paint(canvas, size);
      }
      final ordered = [...page.elements]
        ..sort((a, b) => a.zIndex.compareTo(b.zIndex));
      final scale = size.width / 400;
      for (final element in ordered) {
        if (element is UnknownNotebookElement) {
          if (element.type != NotebookPageSettings.type) {
            throw StateError(
              'This page contains an unsupported annotation. Update the app before exporting it.',
            );
          }
          continue;
        }
        if (element is StrokeElement) {
          NotebookInkPainter(element).paint(canvas, size);
          continue;
        }
        final json = element.toJson();
        final rect = Rect.fromLTWH(
          (json['x'] as num) * size.width,
          (json['y'] as num) * size.height,
          (json['width'] as num) * size.width,
          (json['height'] as num) * size.height,
        );
        canvas.save();
        canvas.translate(rect.center.dx, rect.center.dy);
        canvas.rotate((json['rotation'] as num?)?.toDouble() ?? 0);
        canvas.translate(-rect.width / 2, -rect.height / 2);
        if (element is ShapeElement) {
          NotebookShapePainter(
            element,
            paperScale: scale,
          ).paint(canvas, rect.size);
        } else if (element is TextElement) {
          final decoration = notebookTextBox(element, scale).createBoxPainter();
          decoration.paint(
            canvas,
            Offset.zero,
            ImageConfiguration(
              size: rect.size,
              textDirection: TextDirection.ltr,
            ),
          );
          decoration.dispose();
          final padding = element.boxStyle.padding * scale;
          final border = element.boxStyle.borderWidth * scale;
          final inset = padding + border;
          final text = TextPainter(
            text: TextSpan(
              text: notebookDisplayText(element),
              style: notebookTextStyle(element, scale),
            ),
            textDirection: TextDirection.ltr,
            textAlign: notebookTextAlign(element),
          )..layout(
            minWidth: math.max(0, rect.width - inset * 2),
            maxWidth: math.max(0, rect.width - inset * 2),
          );
          text.paint(canvas, Offset(inset, inset));
          text.dispose();
        } else if (element is ImageElement) {
          if (element.localPath == null) {
            throw StateError('An image is not cached on this device.');
          }
          final codec = await ui.instantiateImageCodec(
            await File(element.localPath!).readAsBytes(),
          );
          final frame = await codec.getNextFrame();
          codec.dispose();
          images.add(frame.image);
          paintImage(
            canvas: canvas,
            rect: Offset.zero & rect.size,
            image: frame.image,
            fit: BoxFit.contain,
          );
        }
        canvas.restore();
      }
      picture = recorder.endRecording();
      output = await picture.toImage(
        outputSize.width.ceil(),
        outputSize.height.ceil(),
      );
      final bytes = await output.toByteData(format: ui.ImageByteFormat.png);
      return bytes!.buffer.asUint8List();
    } finally {
      output?.dispose();
      if (picture != null) {
        picture.dispose();
      } else {
        recorder.endRecording().dispose();
      }
      for (final image in images) {
        image.dispose();
      }
    }
  }

  Future<void> share(Uint8List bytes, String title, Rect origin) async {
    await Printing.sharePdf(
      bytes: bytes,
      filename: '${NoteExportService.sanitizeFileName(title)}.pdf',
      bounds: origin,
    );
  }

  Future<String?> save(Uint8List bytes, String title) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Export annotated PDF',
      fileName: '${NoteExportService.sanitizeFileName(title)}.pdf',
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      bytes: bytes,
    );
    // Mobile implementations write bytes to the chosen document URI. Desktop
    // implementations return the chosen path and leave writing to the caller.
    if (path != null &&
        (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    return path;
  }

  Future<bool> printPdf(Uint8List bytes, String title) => Printing.layoutPdf(
    name: title,
    onLayout: (_) async => bytes,
    dynamicLayout: false,
    usePrinterSettings: true,
  );
}
