import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_annotation_options.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/data/notebook_page_settings.dart';
import 'package:jm_notes/services/notebook_export_service.dart';
import 'package:jm_notes/services/notebook_pdf_cache.dart';

Future<(ui.Image, ByteData)> pixels(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return (frame.image, (await frame.image.toByteData())!);
}

class _InvalidRasterExport extends NotebookExportService {
  @override
  Future<Uint8List> renderPage(
    Notebook notebook,
    NotebookPage page, {
    int targetWidth = 1600,
  }) async => Uint8List.fromList([1, 2, 3]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 9, 8);
  final notebook = Notebook.empty('book', now);
  final page = NotebookPage.paper(
    id: 'page',
    notebookId: 'book',
    pageNumber: 1,
    paperTemplate: PaperTemplate.blank,
    now: now,
  );
  const annotation = ShapeElement(
    id: 'red',
    x: .1,
    y: .1,
    width: .2,
    height: .2,
    zIndex: 1,
    fillColor: '#FF0000',
    strokeColor: '#FF0000',
    shapeStyle: NotebookShapeStyle(fillOpacity: 1),
  );

  test(
    'page properties round trip through the existing annotation payload',
    () {
      final elements = const NotebookPageSettings(
        favorite: true,
        outline: 'Chapter 1',
        quarterTurns: 5,
        trashed: true,
      ).apply([annotation], page.id);
      final restored =
          elements
              .map(
                (e) =>
                    NotebookElement.fromJson(e.toJson(includeLocalData: false)),
              )
              .toList();
      final settings = NotebookPageSettings.of(restored);
      expect(settings.favorite, isTrue);
      expect(settings.outline, 'Chapter 1');
      expect(settings.quarterTurns, 1);
      expect(settings.trashed, isTrue);
      expect(
        settings.copyWith(trashed: false).apply(restored, page.id).length,
        2,
      );
      expect(
        notebookDisplayRatio(notebook, page.copyWith(elements: elements)),
        closeTo(1 / notebookSceneRatio(notebook, page), .0001),
      );
    },
  );

  test('export paints annotations and rotates the whole page', () async {
    final service = NotebookExportService();
    final annotated = page.copyWith(elements: [annotation]);
    final normal = await service.renderPage(
      notebook,
      annotated,
      targetWidth: 400,
    );
    final decoded = await pixels(normal);
    final index = (80 * decoded.$1.width + 60) * 4;
    expect(decoded.$2.getUint8(index), greaterThan(240));
    expect(decoded.$2.getUint8(index + 1), lessThan(20));
    final width = decoded.$1.width, height = decoded.$1.height;
    decoded.$1.dispose();
    final rotated = await service.renderPage(
      notebook,
      page.copyWith(
        elements: const NotebookPageSettings(
          quarterTurns: 1,
        ).apply([annotation], page.id),
      ),
      targetWidth: 400,
    );
    final after = await pixels(rotated);
    expect(after.$1.width, height);
    expect(after.$1.height, width);
    final rotatedIndex = (60 * after.$1.width + height - 81) * 4;
    expect(after.$2.getUint8(rotatedIndex), greaterThan(240));
    expect(after.$2.getUint8(rotatedIndex + 1), lessThan(20));
    after.$1.dispose();
  });

  test(
    'imported PDF background and annotations are both included, missing assets fail clearly',
    () async {
      var renders = 0;
      final cache = NotebookPdfCache(
        render: (_, __, ___) async {
          renders++;
          final recorder = ui.PictureRecorder();
          Canvas(recorder).drawRect(
            const Rect.fromLTWH(0, 0, 400, 500),
            Paint()..color = Colors.blue,
          );
          final picture = recorder.endRecording();
          try {
            return await picture.toImage(400, 500);
          } finally {
            picture.dispose();
          }
        },
      );
      final service = NotebookExportService(pdfCache: cache);
      final imported = NotebookPage.pdf(
        id: 'pdf',
        notebookId: 'book',
        pageNumber: 2,
        pdfPageNumber: 1,
        canvasWidth: 400,
        canvasHeight: 500,
        now: now,
      ).copyWith(elements: [annotation]);
      final cachedBook = notebook.copyWith(localPdfPath: 'fixture.pdf');
      final png = await service.renderPage(
        cachedBook,
        imported,
        targetWidth: 400,
      );
      final decoded = await pixels(png);
      expect(decoded.$2.getUint8(0), Colors.blue.r * 255);
      expect(decoded.$2.getUint8(2), Colors.blue.b * 255);
      final redIndex = (75 * decoded.$1.width + 60) * 4;
      expect(decoded.$2.getUint8(redIndex), greaterThan(240));
      decoded.$1.dispose();
      final again = await service.renderPage(
        cachedBook,
        imported,
        targetWidth: 400,
      );
      expect(again, isNotEmpty);
      expect(renders, 1);
      await expectLater(
        service.renderPage(notebook, imported),
        throwsStateError,
      );
      await cache.clear();
    },
  );

  test(
    'PDF contains every requested page and exports use page-specific dimensions',
    () async {
      final service = NotebookExportService();
      final bytes = await service.buildPdf(
        title: 'Annotated notebook',
        notebook: notebook,
        pages: [
          page.copyWith(elements: [annotation]),
          page.copyWith(
            elements: const NotebookPageSettings(
              quarterTurns: 1,
            ).apply([annotation], page.id),
          ),
        ],
      );
      final raw = String.fromCharCodes(bytes);
      expect(raw.startsWith('%PDF-'), isTrue);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(raw).length, 2);
      expect(
        RegExp(r'/Subtype\s*/Image\b').allMatches(raw).length,
        greaterThanOrEqualTo(2),
      );
    },
  );
  test('cancelling after page rendering prevents PDF assembly', () async {
    final control = NotebookExportControl();
    await expectLater(
      NotebookExportService().buildPdf(
        title: 'Cancelled',
        notebook: notebook,
        pages: [page],
        control: control,
        onProgress: (_) => control.cancel(),
      ),
      throwsA(isA<NotebookExportCancelled>()),
    );
  });
  test('PDF worker reports a bad raster instead of waiting forever', () async {
    await expectLater(
      _InvalidRasterExport().buildPdf(
        title: 'Bad raster',
        notebook: notebook,
        pages: [page],
      ),
      throwsStateError,
    );
  });
  test(
    'large embedded photos are resized without stretching their aspect ratio',
    () async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 600, 1200),
        Paint()..color = const Color(0xffff0000),
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(600, 1200);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      final fixtureDirectory = await Directory.systemTemp.createTemp(
        'jm_notes_export_test_',
      );
      final file = File.fromUri(fixtureDirectory.uri.resolve('photo.png'));
      addTearDown(() async {
        if (await file.exists()) await file.delete();
        await fixtureDirectory.delete();
      });
      await file.writeAsBytes(png!.buffer.asUint8List());
      final bytes = await NotebookExportService().renderPage(
        notebook,
        page.copyWith(
          elements: [
            ImageElement(
              id: 'photo',
              assetId: 'photo',
              localPath: file.path,
              x: .1,
              y: .1,
              width: .4,
              height: .2,
              zIndex: 1,
            ),
          ],
        ),
        targetWidth: 400,
      );
      final result = await pixels(bytes);
      final width = result.$1.width, height = result.$1.height;
      final center = ((height * .2).floor() * width + 120) * 4;
      final edge = ((height * .2).floor() * width + 45) * 4;
      expect(result.$2.getUint8(center + 1), lessThan(20)); // red center
      expect(result.$2.getUint8(edge + 1), greaterThan(240)); // white letterbox
      result.$1.dispose();
    },
  );
}
