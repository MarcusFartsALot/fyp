import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/widgets/pages/glasses_recording_host.dart';
import 'package:jm_notes/widgets/notebook/notebook_audio_sheet.dart';

void main() {
  testWidgets(
    'Home registers disconnected glasses and inspecting an established link keeps the button armed',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const channel = MethodChannel('jm_notes/glasses_audio');
      final messenger = tester.binding.defaultBinaryMessenger;
      final hold = Completer<void>();
      var registered = false;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'canListen' || call.method == 'isConnected') {
          return registered;
        }
        if (call.method == 'connectionInfo') {
          return {
            'registered': registered,
            'connected': registered,
            'permitted': registered,
          };
        }
        if (call.method == 'register') registered = true;
        if (call.method == 'waitForButton') await hold.future;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: GlassesRecordingHost(
            userId: 'user',
            child: Builder(
              builder:
                  (context) =>
                      Scaffold(body: GlassesRecordingHost.homeStatus(context)),
            ),
          ),
        ),
      );
      await tester.pump();
      final icon = find.byKey(const ValueKey('home_glasses_connection'));
      await tester.tap(icon);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Register glasses'));
      await tester.pumpAndSettle();
      expect(find.text('Connection is already established.'), findsOneWidget);
      expect(
        find.text('Capture button ready. Hold to record audio.'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.text('Register glasses'), findsNothing);
      expect(find.text('Connection is already established.'), findsOneWidget);
      expect(calls.where((method) => method == 'register'), hasLength(1));
      expect(calls.where((method) => method == 'armButton'), hasLength(1));
      expect(calls, isNot(contains('stop')));
      await tester.pumpWidget(const SizedBox());
      hold.complete();
      await tester.pump();
    },
  );

  testWidgets(
    'Home automatically reacquires a lost button session on the same connection',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final lost = Completer<void>();
      final nextHold = Completer<void>();
      var arms = 0;
      const channel = MethodChannel('jm_notes/glasses_audio');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'canListen') return true;
        if (call.method == 'armButton') arms++;
        if (call.method == 'waitForButton') {
          if (arms == 1) {
            await lost.future;
            throw PlatformException(code: 'button_unavailable');
          }
          await nextHold.future;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: GlassesRecordingHost(
            userId: 'user',
            child: Builder(
              builder:
                  (context) =>
                      Scaffold(body: GlassesRecordingHost.homeStatus(context)),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      expect(find.byTooltip('Glasses connected'), findsOneWidget);
      lost.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byTooltip('Reconnecting glasses'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(arms, 2);
      expect(find.byTooltip('Glasses connected'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      nextHold.complete();
      await tester.pump();
    },
  );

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
