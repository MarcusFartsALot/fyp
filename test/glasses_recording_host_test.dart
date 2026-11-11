import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/widgets/pages/glasses_recording_host.dart';
import 'package:jm_notes/widgets/notebook/notebook_audio_sheet.dart';

void main() {
  testWidgets(
    'signed-in launch listens without opening Tools and hands the hold to the audio panel',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final hold = Completer<void>();
      final calls = <String>[];
      const channel = MethodChannel('jm_notes/glasses_audio');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'canListen') return true;
        if (call.method == 'waitForButton') await hold.future;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: GlassesRecordingHost(
            userId: 'user',
            destinationFor: (owner, activePage) async {
              expect(owner, 'user');
              expect(activePage, isNull);
              return NotePage(
                id: 'inbox',
                userId: owner,
                pageType: PageType.notebook,
                createdAt: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026),
              );
            },
            child: const Scaffold(body: Text('Home')),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
      expect(calls, ['canListen', 'armButton', 'waitForButton']);
      expect(find.byType(NotebookAudioSheet), findsNothing);
      hold.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final sheet = tester.widget<NotebookAudioSheet>(
        find.byType(NotebookAudioSheet),
      );
      expect(sheet.notebookId, 'inbox');
      expect(sheet.glassesHoldReceived, isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    },
  );
}
