import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/widgets/pages/glasses_recording_host.dart';
import 'package:jm_notes/widgets/notebook/notebook_audio_sheet.dart';
import 'package:jm_notes/widgets/pages/glasses_capture_illustration.dart';
import 'package:jm_notes/widgets/pages/glasses_connection_sheet.dart';
import 'package:jm_notes/theme/app_theme.dart';

NotePage _page(String id, String type) => NotePage(
  id: id,
  userId: 'user',
  pageType: type,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  testWidgets(
    'connection failures appear only after Connect and recover to green',
    (tester) async {
      const channel = MethodChannel('jm_notes/glasses_audio');
      final messenger = tester.binding.defaultBinaryMessenger;
      var reachable = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'connectionInfo') {
          if (!reachable) {
            throw PlatformException(
              code: 'connection_unknown',
              message:
                  'Could not check the connection. Open Meta AI and check the glasses pairing.',
            );
          }
          return {'registered': true, 'permitted': true, 'connected': true};
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GlassesConnectionSheet(
              register: () async {},
              refreshConnection: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Could not connect'), findsNothing);
      expect(find.textContaining('Open Meta AI'), findsNothing);
      expect(find.text('Check again'), findsNothing);
      expect(find.byIcon(Icons.error_outline_rounded), findsNothing);
      await tester.tap(find.text('Connect'));
      await tester.pump();
      expect(find.text('Could not connect'), findsOneWidget);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.error_outline_rounded)).color,
        AppColors.error,
      );
      expect(find.textContaining('Open Meta AI'), findsNothing);
      reachable = true;
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(find.text('Could not connect'), findsNothing);
      expect(find.text('Connected'), findsOneWidget);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.check_circle_rounded)).color,
        AppColors.success,
      );
      expect(
        tester.widget<Text>(find.text('Connected')).style?.color,
        AppColors.success,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('registered glasses can reconnect from the connection panel', (
    tester,
  ) async {
    const channel = MethodChannel('jm_notes/glasses_audio');
    final messenger = tester.binding.defaultBinaryMessenger;
    var connected = false;
    var retries = 0;
    var registrations = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'connectionInfo') {
        return {'registered': true, 'permitted': true, 'connected': connected};
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassesConnectionSheet(
            register: () async {
              registrations++;
            },
            refreshConnection: () {
              retries++;
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(retries, 1);
    expect(registrations, 0);
    expect(find.text('Connected'), findsNothing);
    expect(find.text('Connect'), findsOneWidget);
    connected = true;
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Home registers and shows connected glasses without claiming the capture button',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const channel = MethodChannel('jm_notes/glasses_audio');
      final messenger = tester.binding.defaultBinaryMessenger;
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
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: GlassesRecordingHost(
            page: null,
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(GlassesCaptureIllustration), findsOneWidget);
      expect(
        tester
            .widget<GlassesCaptureIllustration>(
              find.byType(GlassesCaptureIllustration),
            )
            .animate,
        isTrue,
      );
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(find.text('Connected'), findsOneWidget);
      expect(
        find.textContaining('Open a notebook, Text Doc, or Quicknote'),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.text('Connect'), findsNothing);
      expect(find.text('Connected'), findsOneWidget);
      expect(calls.where((method) => method == 'register'), hasLength(1));
      expect(calls, isNot(contains('armButton')));
      expect(calls, isNot(contains('waitForButton')));
      expect(find.byType(NotebookAudioSheet), findsNothing);
      expect(calls, isNot(contains('stop')));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'an open editor automatically reacquires a lost button session on the same connection',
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
            page: _page('open', PageType.notebook),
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

  for (final type in [
    PageType.notebook,
    PageType.textdoc,
    PageType.quicknote,
  ]) {
    testWidgets(
      'a hold opens Audio for the selected $type and reuses its connection',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        const channel = MethodChannel('jm_notes/glasses_audio');
        final messenger = tester.binding.defaultBinaryMessenger;
        final hold = Completer<void>();
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'canListen' || call.method == 'isConnected') {
            return true;
          }
          if (call.method == 'waitForButton') await hold.future;
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final page = ValueNotifier<NotePage?>(null);
        addTearDown(page.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: ValueListenableBuilder<NotePage?>(
              valueListenable: page,
              builder:
                  (_, active, __) => GlassesRecordingHost(
                    page: active,
                    child: const Scaffold(),
                  ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
        expect(calls, isNot(contains('armButton')));
        page.value = _page('first', PageType.notebook);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(calls, contains('waitForButton'));
        page.value = _page('selected', type);
        await tester.pump();
        expect(find.byType(NotebookAudioSheet), findsNothing);
        expect(calls, isNot(contains('start')));
        expect(calls.where((call) => call == 'armButton'), hasLength(1));
        expect(calls, isNot(contains('stop')));
        hold.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        final sheet = tester.widget<NotebookAudioSheet>(
          find.byType(NotebookAudioSheet),
        );
        expect(
          sheet.notebookId,
          type == PageType.textdoc ? 'textdoc_selected' : 'selected',
        );
        expect(sheet.isTextDocument, type == PageType.textdoc);
        expect(sheet.glassesHoldReceived, isTrue);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
      },
    );
  }

  testWidgets(
    'leaving an editor releases the button and discards a late hold',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const channel = MethodChannel('jm_notes/glasses_audio');
      final messenger = tester.binding.defaultBinaryMessenger;
      final firstHold = Completer<void>();
      final secondHold = Completer<void>();
      final stopped = Completer<void>();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'canListen' || call.method == 'isConnected') {
          return true;
        }
        if (call.method == 'stop') await stopped.future;
        if (call.method == 'waitForButton') {
          await (firstHold.isCompleted ? secondHold : firstHold).future;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final page = ValueNotifier<NotePage?>(_page('old', PageType.quicknote));
      addTearDown(page.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<NotePage?>(
            valueListenable: page,
            builder:
                (_, active, __) =>
                    GlassesRecordingHost(page: active, child: const Scaffold()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
      expect(calls, contains('waitForButton'));
      page.value = null;
      await tester.pump();
      expect(calls.where((call) => call == 'stop'), hasLength(1));
      firstHold.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(NotebookAudioSheet), findsNothing);
      expect(calls.where((call) => call == 'armButton'), hasLength(1));
      page.value = _page('new', PageType.textdoc);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(calls.where((call) => call == 'armButton'), hasLength(1));
      stopped.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(calls.where((call) => call == 'armButton'), hasLength(2));
      await tester.pumpWidget(const SizedBox());
      secondHold.complete();
      await tester.pump();
    },
  );
}
