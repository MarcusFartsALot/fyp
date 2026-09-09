import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/notebook_pdf_cache.dart';
import 'package:jm_notes/widgets/notebook/notebook_background.dart';

Future<ui.Image> image(Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(
    recorder,
  ).drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = color);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(8, 8);
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'deduplicates concurrent renders and keeps consumer clones alive on eviction',
    () async {
      var renders = 0;
      final pending = Completer<ui.Image>();
      final cache = NotebookPdfCache(
        maximumBytes: 256,
        render: (_, page, __) {
          renders++;
          return page == 1 ? pending.future : image(Colors.blue);
        },
      );
      const key = (path: 'test.pdf', page: 1, width: 512);
      final first = cache.page(key);
      final second = cache.page(key);
      expect(renders, 1);
      pending.complete(await image(Colors.red));
      final a = await first;
      final b = await second;
      final hit = await cache.page(key);
      expect(renders, 1);
      final other = await cache.page((path: 'test.pdf', page: 2, width: 512));
      expect(cache.peek(key), isNull);
      expect((await a.toByteData())!.getUint8(0), (Colors.red.r * 255).round());
      a.dispose();
      b.dispose();
      hit.dispose();
      other.dispose();
      await cache.clear();
    },
  );
  test('failed rendering can be retried', () async {
    var renders = 0;
    final cache = NotebookPdfCache(
      render: (_, __, ___) async {
        if (++renders == 1) throw StateError('Temporary failure');
        return image(Colors.red);
      },
    );
    const key = (path: 'test.pdf', page: 1, width: 512);
    await expectLater(cache.page(key), throwsStateError);
    final result = await cache.page(key);
    expect(renders, 2);
    result.dispose();
    await cache.clear();
  });
  testWidgets(
    'rebuilds and scrolling remounts reuse the rendered PDF without loading flashes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      var renders = 0;
      final cache = NotebookPdfCache(
        render: (_, __, ___) async {
          renders++;
          return image(Colors.red);
        },
      );
      Widget page({bool show = true, double width = 300}) => MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            height: 400,
            child:
                show
                    ? NotebookPdfBackground(
                      path: 'test.pdf',
                      pageNumber: 1,
                      cache: cache,
                    )
                    : const SizedBox(),
          ),
        ),
      );
      await tester.pumpWidget(page());
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      expect(find.byType(RawImage), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        await tester.pumpWidget(page());
        expect(find.byType(CircularProgressIndicator), findsNothing);
      }
      await tester.pumpWidget(page(show: false));
      await tester.pumpWidget(page());
      expect(find.byType(RawImage), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(renders, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(cache.clear);
    },
  );
  testWidgets(
    'keeps the old bitmap while resizing, but never shows another PDF page as a placeholder',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final upgraded = Completer<ui.Image>();
      final nextPage = Completer<ui.Image>();
      final initial = await tester.runAsync(() => image(Colors.red));
      final cache = NotebookPdfCache(
        render:
            (_, page, width) =>
                page == 2
                    ? nextPage.future
                    : width == 512
                    ? Future.value(initial!)
                    : upgraded.future,
      );
      Widget view(double width, int page) => MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            height: 400,
            child: NotebookPdfBackground(
              path: 'test.pdf',
              pageNumber: page,
              cache: cache,
            ),
          ),
        ),
      );
      await tester.pumpWidget(view(300, 1));
      await tester.pump();
      expect(find.byType(RawImage), findsOneWidget);
      await tester.pumpWidget(view(600, 1));
      expect(find.byType(RawImage), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final blue = await tester.runAsync(() => image(Colors.blue));
      upgraded.complete(blue!);
      await tester.pump();
      await tester.pumpWidget(view(600, 2));
      expect(find.byType(RawImage), findsNothing);
      final green = await tester.runAsync(() => image(Colors.green));
      nextPage.complete(green!);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(cache.clear);
    },
  );
}
