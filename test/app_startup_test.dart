import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/common/app_startup.dart';

void main() {
  testWidgets(
    'notebook visibly writes, clears and returns to the same pose each loop',
    (tester) async {
      final boundary = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: boundary,
              child: const NotebookWritingAnimation(),
            ),
          ),
        ),
      );
      Future<Uint8List> pixels() async =>
          (await tester.runAsync(() async {
            final render =
                boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await render.toImage();
            try {
              final data = await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              );
              return Uint8List.fromList(data!.buffer.asUint8List());
            } finally {
              image.dispose();
            }
          }))!;
      final empty = await pixels();
      await tester.pump(const Duration(milliseconds: 650));
      final writing = await pixels();
      expect(writing, isNot(orderedEquals(empty)));
      await tester.pump(const Duration(milliseconds: 1300));
      final full = await pixels();
      expect(full, isNot(orderedEquals(writing)));
      await tester.pump(const Duration(milliseconds: 400));
      final cleared = await pixels();
      expect(cleared, isNot(orderedEquals(full)));
      await tester.pump(const Duration(milliseconds: 250));
      expect(await pixels(), orderedEquals(empty));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'startup initializes once, animates while pending and opens immediately when ready',
    (tester) async {
      final ready = Completer<Widget>();
      var starts = 0;
      Future<Widget> initialize() {
        starts++;
        return ready.future;
      }

      await tester.pumpWidget(AppStartup(initialize: initialize));
      expect(find.byType(NotebookWritingAnimation), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pumpWidget(AppStartup(initialize: initialize));
      expect(starts, 1);
      ready.complete(
        const MaterialApp(home: Scaffold(body: Text('Documents ready'))),
      );
      await tester.pump();
      expect(find.text('Documents ready'), findsOneWidget);
      expect(find.byType(NotebookWritingAnimation), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('startup illustration respects reduced motion', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: NotebookWritingAnimation(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(tester.binding.transientCallbackCount, 0);
    expect(find.bySemanticsLabel('Opening J&M Notes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
