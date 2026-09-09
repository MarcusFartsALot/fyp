import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/notebook_page_model.dart';
import 'package:jm_notes/services/notebook_export_service.dart';
import 'package:jm_notes/widgets/notebook/notebook_presentation.dart';

class PresentationImages extends NotebookExportService {
  PresentationImages(this.bytes);
  final Uint8List bytes;
  int renders = 0;
  @override
  Future<Uint8List> renderPage(
    Notebook notebook,
    NotebookPage page, {
    int targetWidth = 1600,
  }) async {
    renders++;
    return bytes;
  }
}

void main() {
  for (final full in [true, false]) {
    testWidgets(
      'presentation ${full ? 'fits a full page' : 'supports zoom'} and hides controls while idle',
      (tester) async {
        final now = DateTime.utc(2026);
        final bytes = await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          Canvas(recorder).drawRect(
            const Rect.fromLTWH(0, 0, 8, 8),
            Paint()..color = Colors.white,
          );
          final picture = recorder.endRecording();
          final image = await picture.toImage(8, 8);
          picture.dispose();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          return data!.buffer.asUint8List();
        });
        final service = PresentationImages(bytes!);
        final pages = List.generate(
          2,
          (i) => NotebookPage.paper(
            id: 'page-$i',
            notebookId: 'book',
            pageNumber: i + 1,
            paperTemplate: PaperTemplate.blank,
            now: now,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: NotebookPresentation(
              notebook: Notebook.empty('book', now),
              pages: pages,
              initialPage: 'page-0',
              service: service,
              fullPage: full,
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        expect(
          find.byType(InteractiveViewer),
          full ? findsNothing : findsOneWidget,
        );
        expect(find.byTooltip('Exit presentation'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
        expect(find.byTooltip('Exit presentation'), findsNothing);
        await tester.tapAt(const Offset(300, 300));
        await tester.pump();
        expect(find.byTooltip('Exit presentation'), findsOneWidget);
        expect(service.renders, 1);
        await tester.tap(find.byTooltip('Next page'));
        await tester.pump();
        expect(find.text('2 / 2'), findsOneWidget);
        expect(service.renders, 2);
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
    );
  }
}
