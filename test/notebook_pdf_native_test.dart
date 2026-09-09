import 'dart:io';
import 'dart:ffi';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';
import 'package:jm_notes/data/notebook_annotation_options.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/services/notebook_pdf_cache.dart';
import 'package:jm_notes/services/notebook_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final module = Platform.environment['NOTEBOOK_TEST_PDFIUM'];
  test(
    'real PDF renders, supplies searchable text, and exports with annotations',
    () async {
      // Flutter test runners do not copy plugin DLLs beside flutter_tester.
      if (Platform.isWindows) DynamicLibrary.open(module!);
      await (FontLoader('NotebookModern')
        ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
      Pdfrx.pdfiumModulePath = module;
      Pdfrx.getCacheDirectory = () async => Directory.systemTemp.path;
      final doc = pw.Document();
      doc.addPage(
        pw.Page(
          pageFormat: const PdfPageFormat(400, 500, marginAll: 0),
          build:
              (_) => pw.Container(
                color: PdfColors.blue,
                child: pw.Center(child: pw.Text('SEARCHABLE SOURCE')),
              ),
        ),
      );
      final file = File('build/notebook-native-source.pdf');
      await file.writeAsBytes(await doc.save());
      final cache = NotebookPdfCache();
      final now = DateTime.utc(2026, 9, 8);
      final notebook = Notebook.empty(
        'book',
        now,
      ).copyWith(localPdfPath: file.absolute.path);
      final page = NotebookPage.pdf(
        id: 'pdf',
        notebookId: 'book',
        pageNumber: 1,
        pdfPageNumber: 1,
        canvasWidth: 400,
        canvasHeight: 500,
        now: now,
      ).copyWith(
        elements: const [
          ShapeElement(
            id: 'red',
            x: .1,
            y: .1,
            width: .2,
            height: .2,
            zIndex: 1,
            strokeColor: '#FF0000',
            fillColor: '#FF0000',
            shapeStyle: NotebookShapeStyle(fillOpacity: 1),
          ),
          TextElement(
            id: 'text',
            x: .1,
            y: .7,
            width: .8,
            height: .2,
            zIndex: 2,
            text: 'Annotated export',
            color: '#FFFFFF',
          ),
        ],
      );
      expect(
        await cache.pageText(file.absolute.path, 1),
        contains('SEARCHABLE SOURCE'),
      );
      final first = await cache.withDocument(
        file.absolute.path,
        (d) async => d,
      );
      final second = await cache.withDocument(
        file.absolute.path,
        (d) async => d,
      );
      expect(identical(first, second), isTrue);
      final service = NotebookExportService(pdfCache: cache);
      final bytes = await service.buildPdf(
        title: 'Native annotated PDF',
        notebook: notebook,
        pages: [page],
      );
      final output = File('build/notebook-native-annotated.pdf');
      await output.writeAsBytes(bytes);
      final rendered = await cache.page((
        path: output.absolute.path,
        page: 1,
        width: 400,
      ));
      final rgba = (await rendered.toByteData())!;
      expect(rgba.getUint8(0), closeTo(PdfColors.blue.red * 255, 2));
      expect(rgba.getUint8(2), greaterThan(200));
      final red = (75 * rendered.width + 60) * 4;
      expect(rgba.getUint8(red), greaterThan(240));
      expect(rgba.getUint8(red + 2), lessThan(20));
      final png = (await rendered.toByteData(format: ui.ImageByteFormat.png))!;
      await File(
        'build/notebook-native-annotated.png',
      ).writeAsBytes(png.buffer.asUint8List());
      rendered.dispose();
      await cache.clear();
    },
    skip:
        module == null
            ? 'Set NOTEBOOK_TEST_PDFIUM to the platform PDFium library for the native integration check.'
            : false,
  );
}
