import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/widgets/common/jm_bottom_sheet.dart';
import 'package:jm_notes/widgets/common/jm_sheet_navigation.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'sheet entry, clip, Back and dismissal (reduce motion: $reduced)',
      (tester) async {
        const panel = ValueKey('panel');
        const clip = ValueKey('clip');
        var viewingClip = false;
        await tester.pumpWidget(
          MaterialApp(
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(disableAnimations: reduced),
                  child: child!,
                ),
            home: Scaffold(
              body: Builder(
                builder:
                    (context) => TextButton(
                      onPressed:
                          () => showJMBottomSheet<void>(
                            context: context,
                            builder:
                                (sheet) => StatefulBuilder(
                                  builder:
                                      (context, setPage) => SizedBox(
                                        key: panel,
                                        height: 220,
                                        width: double.infinity,
                                        child: JmSheetDetailTransition(
                                          list: TextButton(
                                            onPressed:
                                                () => setPage(
                                                  () => viewingClip = true,
                                                ),
                                            child: const Text('Open clip'),
                                          ),
                                          detail:
                                              viewingClip
                                                  ? TextButton(
                                                    key: clip,
                                                    onPressed:
                                                        () => setPage(
                                                          () =>
                                                              viewingClip =
                                                                  false,
                                                        ),
                                                    child: const Text('Back'),
                                                  )
                                                  : null,
                                        ),
                                      ),
                                ),
                          ),
                      child: const Text('Open'),
                    ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 65));
        final entryY = tester.getTopLeft(find.byKey(panel)).dy;
        await tester.pumpAndSettle();
        final origin = tester.getTopLeft(find.byKey(panel));
        expect(entryY, reduced ? origin.dy : greaterThan(origin.dy));

        await tester.tap(find.text('Open clip'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 65));
        final entryX = tester.getTopLeft(find.byKey(clip)).dx;
        expect(entryX, reduced ? origin.dx : greaterThan(origin.dx));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.byKey(clip)).dx, origin.dx);
        await tester.tap(find.text('Back'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 65));
        if (reduced) {
          expect(find.byKey(clip), findsNothing);
        } else {
          expect(
            tester.getTopLeft(find.byKey(clip)).dx,
            greaterThan(origin.dx),
          );
        }
        await tester.pumpAndSettle();
        expect(find.text('Open clip'), findsOneWidget);
        await tester.tapAt(const Offset(5, 100));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 65));
        if (!reduced) {
          expect(
            tester.getTopLeft(find.byKey(panel)).dy,
            greaterThan(origin.dy),
          );
        }
        await tester.pumpAndSettle();
        expect(find.byKey(panel), findsNothing);
      },
    );
  }
}
