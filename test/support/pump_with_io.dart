import 'package:flutter_test/flutter_test.dart';

/// Let file/image workers progress while advancing widget animations. A plain
/// pumpAndSettle only advances the fake clock and can starve an active decoder.
Future<void> pumpWithIo(WidgetTester tester) async {
  for (var i = 0; i < 200; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    if (!tester.binding.hasScheduledFrame) break;
  }
  await tester.pumpAndSettle();
}
