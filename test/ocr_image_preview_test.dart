import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/pages/ocr_image_preview.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'scan viewer zooms, pans and resets on a narrow screen dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
            home: const OcrImagePreview(path: '/unavailable-scan.jpg'),
          ),
        );
        await tester.pumpAndSettle();
        final viewer = tester.widget<InteractiveViewer>(
          find.byType(InteractiveViewer),
        );
        expect(tester.getSize(find.byType(InteractiveViewer)).width, 320);
        final controller = viewer.transformationController!;
        expect(controller.value.getMaxScaleOnAxis(), 1);
        await tester.tap(find.byTooltip('Zoom in'));
        await tester.pump();
        expect(controller.value.getMaxScaleOnAxis(), 1.5);
        await tester.drag(
          find.byType(InteractiveViewer),
          const Offset(40, -40),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Fit image'));
        await tester.pump();
        expect(controller.value, Matrix4.identity());
        final center = tester.getCenter(find.byType(InteractiveViewer));
        await tester.tapAt(center);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(center);
        await tester.pumpAndSettle();
        expect(controller.value.getMaxScaleOnAxis(), 2.5);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
