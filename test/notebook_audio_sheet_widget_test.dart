import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show MethodChannel, PlatformException, TextInputAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/notebook_audio_recording.dart';
import 'package:jm_notes/services/audio_transcription_service.dart';
import 'package:jm_notes/services/notebook_audio_player.dart';
import 'package:jm_notes/services/notebook_audio_service.dart';
import 'package:jm_notes/services/notebook_audio_storage.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/services/remote_whisper_service.dart';
import 'package:jm_notes/services/source_notebook_audio_recorder.dart';
import 'package:jm_notes/widgets/pages/glasses_camera_widgets.dart';
import 'package:jm_notes/widgets/pages/glasses_recording_host.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/notebook/notebook_audio_sheet.dart';

void main() {
  testWidgets(
    'Audio keeps clip rows level during navigation and supports bulk selection',
    (tester) async {
      final now = DateTime.utc(2026);
      final store = _MemoryAudioStore([
        for (final id in ['1', '2'])
          NotebookAudioRecording(
            id: id,
            notebookId: 'document',
            title: 'Clip $id',
            localPath: 'clip-$id.wav',
            durationMilliseconds: 1000,
            sizeBytes: 10,
            createdAt: now,
            updatedAt: now,
          ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotebookAudioSheet(
              notebookId: 'document',
              store: store,
              player: _FakeAudioPlayer(),
              recorder: _FakeRecorder(),
              transcriptionService: _FakeTranscriptionService(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('notebook_audio_1'));
      final firstY = tester.getTopLeft(first).dy;
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('notebook_audio_2'))).dy -
            firstY,
        69,
      );
      await tester.tap(first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getTopLeft(first).dy, firstY);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back to audio clips'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(first).dy, firstY);
      await tester.tap(find.byKey(const ValueKey('notebook_audio_source')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select Audios'));
      await tester.pumpAndSettle();
      expect(find.text('Record'), findsNothing);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Export'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Select All'));
      await tester.pump();
      expect(find.text('Deselect All'), findsOneWidget);
      expect(find.text('2 Selected'), findsOneWidget);
      await tester.tap(first);
      await tester.pump();
      expect(find.text('Deselect All'), findsOneWidget);
      expect(find.text('1 Selected'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(store.recordings.single.id, '1');
      expect(find.text('Audio'), findsOneWidget);
    },
  );

  for (final textDocument in [false, true]) {
    testWidgets(
      'saved text opens offline with stale status in textdoc=$textDocument',
      (tester) async {
        final now = DateTime.utc(2026, 11, 17);
        final recording = NotebookAudioRecording(
          id: 'saved',
          notebookId: 'document',
          title: 'Saved lecture',
          localPath: 'C:/test/saved.wav',
          durationMilliseconds: 4000,
          sizeBytes: 128044,
          createdAt: now,
          updatedAt: now,
          transcript: 'This transcript is already on the phone.',
          transcriptionStatus: NotebookAudioTranscriptionStatus.transcribing,
        );
        final store = _MemoryAudioStore([recording]);
        final transcriber = _FakeTranscriptionService();
        for (var open = 0; open < 2; open++) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: NotebookAudioSheet(
                  notebookId: 'document',
                  isTextDocument: textDocument,
                  store: store,
                  recorder: _FakeRecorder(),
                  player: _FakeAudioPlayer(),
                  transcriptionService: transcriber,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Saved lecture'));
          await tester.pumpAndSettle();
          expect(
            find.text('This transcript is already on the phone.'),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('notebook_transcribe_button')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('notebook_audio_transcribing')),
            findsNothing,
          );
          expect(transcriber.callCount, 0);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
        }
      },
    );
  }
  for (final textDocument in [false, true]) {
    testWidgets(
      'renaming a clip closes safely and refreshes its name in textdoc=$textDocument',
      (tester) async {
        final now = DateTime.utc(2026);
        final store = _MemoryAudioStore([
          NotebookAudioRecording(
            id: 'rename-clip',
            notebookId: 'document',
            title: 'Audio Clip 1',
            localPath: 'C:/test/audio.wav',
            durationMilliseconds: 1000,
            sizeBytes: 20,
            createdAt: now,
            updatedAt: now,
            transcript: 'Saved transcript',
          ),
        ]);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: NotebookAudioSheet(
                notebookId: 'document',
                isTextDocument: textDocument,
                store: store,
                player: _FakeAudioPlayer(),
                recorder: _FakeRecorder(),
                transcriptionService: _FakeTranscriptionService(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Audio Clip 1'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Audio clip options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rename'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '  Lecture overview  ');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(store.recordings.single.title, 'Lecture overview');
        await tester.tap(find.byTooltip('Audio clip options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rename'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '   ');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.text('Enter a clip name'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(store.recordings.single.title, 'Lecture overview');
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Audio clip options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rename'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Lecture key points');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(store.recordings.single.title, 'Lecture key points');
        expect(tester.takeException(), isNull);
        store.failWrites = true;
        await tester.tap(find.byTooltip('Audio clip options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rename'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Unsaved title');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(
          find.text('Could not rename this clip. Please try again.'),
          findsOneWidget,
        );
        expect(store.recordings.single.title, 'Lecture key points');
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Back to audio clips'));
        await tester.pumpAndSettle();
        expect(find.text('Lecture key points'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      },
    );
  }

  for (final inputFailed in [true, false]) {
    testWidgets(
      inputFailed
          ? 'interrupted microphone finalizes the captured clip'
          : 'interrupted Whisper keeps the microphone recording',
      (tester) async {
        final store = _MemoryAudioStore([]);
        final recorder = _FakeStreamingRecorder();
        final whisper = _FakeLiveTranscriptionService();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NotebookAudioSheet(
                notebookId: 'notebook',
                store: store,
                recorder: recorder,
                transcriptionService: whisper,
                player: _FakeAudioPlayer(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byKey(const ValueKey('notebook_record_button'));
        await tester.tap(button);
        await tester.pumpAndSettle();
        recorder.emit(Uint8List.fromList([0, 1]));
        whisper.session.emit('Partial lecture');
        await tester.pump();
        if (inputFailed) {
          recorder._audio.addError(
            PlatformException(
              code: 'dat_audio',
              message: 'Glasses disconnected',
            ),
          );
        } else {
          whisper.session._partials.addError(
            const AudioTranscriptionException('Connection lost.'),
          );
        }
        await tester.pumpAndSettle();
        if (inputFailed) {
          expect(find.text('Live Recording'), findsNothing);
          expect(find.textContaining('Glasses disconnected'), findsWidgets);
        } else {
          expect(store.recordings, isEmpty);
          expect(find.text('Live Recording'), findsOneWidget);
          expect(find.textContaining('Connection lost.'), findsWidgets);
          await tester.tap(button);
          await tester.pumpAndSettle();
        }
        expect(store.recordings.single.transcript, 'Partial lecture');
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'saves an audio clip when a remote Whisper session cannot start',
    (tester) async {
      final store = _MemoryAudioStore([]);
      final recorder = _FakeStreamingRecorder();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotebookAudioSheet(
              notebookId: 'notebook',
              store: store,
              recorder: recorder,
              player: _FakeAudioPlayer(),
              transcriptionService: RemoteWhisperTranscriptionService(
                configuration:
                    () async =>
                        throw const AudioTranscriptionException(
                          'Whisper offline.',
                        ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notebook_record_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Recording audio only. Whisper offline.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(store.recordings, hasLength(1));
      expect(store.recordings.single.hasTranscript, isFalse);
    },
  );

  testWidgets(
    'an idle audio panel retains the listener and records the next glasses hold',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var recorder = _ConnectingGlassesRecorder();
      final whisper = _FakeLiveTranscriptionService();
      const channel = MethodChannel('jm_notes/glasses_audio');
      final messenger = tester.binding.defaultBinaryMessenger;
      final hold = Completer<void>();
      const route = MethodChannel('jm_notes/audio_route');
      messenger.setMockMethodCallHandler(
        route,
        (_) async => {'connected': true},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(route, null));
      final shortPress = Completer<void>();
      final nextHold = Completer<void>();
      final calls = <String>[];
      final store = _MemoryAudioStore([]);
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'canListen' || call.method == 'isConnected') {
          return true;
        }
        if (call.method == 'waitForButton') {
          await (hold.isCompleted ? nextHold : hold).future;
        }
        if (call.method == 'waitForStopButton') await shortPress.future;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: GlassesRecordingHost(
            page: NotePage(
              id: 'notebook',
              userId: 'user',
              pageType: PageType.notebook,
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
            child: Builder(
              builder:
                  (context) => Scaffold(
                    body: TextButton(
                      child: const Text('Show Recordings'),
                      onPressed:
                          () => GlassesRecordingHost.openAudioPanel(
                            context,
                            (connection) => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              builder:
                                  (_) => NotebookAudioSheet(
                                    notebookId: 'notebook',
                                    store: store,
                                    connection: connection,
                                    recorder: recorder,
                                    player: _FakeAudioPlayer(),
                                    transcriptionService: whisper,
                                  ),
                            ),
                          ),
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.text('Show Recordings'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Glasses connected'), findsNothing);
      final selector = find.byKey(const ValueKey('notebook_audio_source'));
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Input'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Glasses'));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byKey(const ValueKey('notebook_audio_drag_handle')),
        const Offset(0, 120),
        900,
      );
      await tester.pumpAndSettle();
      expect(find.byType(NotebookAudioSheet), findsNothing);
      recorder = _ConnectingGlassesRecorder();
      await tester.tap(find.text('Show Recordings'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Audio options · Glasses'), findsOneWidget);
      expect(calls.where((call) => call == 'armButton'), hasLength(1));
      hold.complete();
      await tester.pump();
      await tester.pump();
      expect(calls, isNot(contains('stop')));
      expect(whisper.startCalls, 1);
      expect(find.byType(GlassesCameraStatus), findsOneWidget);
      expect(find.text('Connecting to your glasses'), findsOneWidget);
      expect(find.text('Live Recording'), findsNothing);
      final frame = Uint8List.fromList([1, 0, 2, 0]);
      recorder.ready.complete(Stream.value(frame));
      await tester.pumpAndSettle();
      expect(find.byType(GlassesCameraStatus), findsNothing);
      expect(
        find.textContaining('Short press to stop and save'),
        findsOneWidget,
      );
      expect(whisper.session.audio, orderedEquals(frame));
      whisper.session.emit('Workshop notes');
      await tester.pumpAndSettle();
      expect(find.text('Workshop notes'), findsOneWidget);
      whisper.session.finalText = 'Workshop notes';
      shortPress.complete();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(store.recordings.single.transcript, 'Workshop notes');
      expect(find.text('Live Recording'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      nextHold.complete();
      await tester.pump();
    },
  );

  testWidgets('audio source setup fits a small text document panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var glasses = false;
    var headset = false;
    var checkFailed = false;
    const channel = MethodChannel('jm_notes/glasses_audio');
    const route = MethodChannel('jm_notes/audio_route');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      route,
      (call) async => {
        'connected': headset,
        'id': headset ? '12' : null,
        'name': headset ? 'Workshop headset' : null,
      },
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isConnected') {
        if (checkFailed) throw PlatformException(code: 'connection_unknown');
        return glasses;
      }
      throw PlatformException(
        code: 'registration',
        message: 'Registration was cancelled.',
      );
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(route, null);
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: NotebookAudioSheet(
            notebookId: 'notebook',
            isTextDocument: true,
            store: _MemoryAudioStore([]),
            player: _FakeAudioPlayer(),
            transcriptionService: _FakeTranscriptionService(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final selector = find.byKey(const ValueKey('notebook_audio_source'));
    expect(find.text('Audio source'), findsNothing);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Input'));
    await tester.pumpAndSettle();
    expect(find.text('Phone Microphone'), findsOneWidget);
    expect(find.text('Glasses'), findsNothing);
    expect(find.text('Workshop headset'), findsNothing);
    headset = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Workshop headset'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Audio options · Workshop headset'), findsOneWidget);
    headset = false;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Audio options · Phone Microphone'), findsOneWidget);
    glasses = true;
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Input'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Glasses'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Audio options · Glasses'), findsOneWidget);
    checkFailed = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Audio options · Glasses'), findsOneWidget);
    checkFailed = false;
    glasses = false;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Audio options · Glasses'), findsOneWidget);
    glasses = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Audio options · Glasses'), findsOneWidget);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Input'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Register glasses'));
    await tester.pumpAndSettle();
    expect(find.text('Registration was cancelled.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'small recording card pauses, resumes and saves into transcript details',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _MemoryAudioStore([]);
      final recorder = _FakeStreamingRecorder();
      final transcriber = _FakeLiveTranscriptionService();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: NotebookAudioSheet(
              notebookId: 'notebook',
              store: store,
              recorder: recorder,
              player: _FakeAudioPlayer(),
              transcriptionService: transcriber,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notebook_record_button')));
      await tester.pumpAndSettle();
      expect(find.text('Live Recording'), findsOneWidget);
      await tester.tap(find.text('Pause'));
      await tester.pumpAndSettle();
      expect(recorder.paused, isTrue);
      expect(find.text('PAUSED'), findsOneWidget);
      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
      expect(recorder.paused, isFalse);
      transcriber.session.emit(List.filled(40, 'Lecture notes.').join(' '));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      transcriber.session.finalText = 'Saved lecture transcript.';
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.recordings.single.transcript, 'Saved lecture transcript.');
      expect(find.text('Saved lecture transcript.'), findsOneWidget);
      expect(find.text('Live Recording'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'TextDoc audio opens clips, searches, skips and changes speed on a small phone',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.utc(2026, 9, 9);
      final recording = NotebookAudioRecording(
        id: 'clip',
        notebookId: 'textdoc_doc',
        title: 'Audio Clip 1',
        localPath: 'C:/test/audio.wav',
        durationMilliseconds: 30000,
        sizeBytes: 20,
        createdAt: now,
        updatedAt: now,
        transcript: 'Marcus discussed the project.',
        transcriptionStatus: NotebookAudioTranscriptionStatus.completed,
      );
      final player = _FakeAudioPlayer();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: NotebookAudioSheet(
              notebookId: 'textdoc_doc',
              isTextDocument: true,
              store: _MemoryAudioStore([recording]),
              transcriptionService: _FakeTranscriptionService(),
              recorder: _FakeRecorder(),
              player: player,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Outlines'), findsNothing);
      expect(find.text('Audio'), findsOneWidget);
      final sheet = find.byKey(const ValueKey('notebook_audio_sheet'));
      expect(tester.getSize(sheet).height, 392);
      final list = find.byKey(const ValueKey('notebook_audio_list'));
      final record = find.byKey(const ValueKey('notebook_record_button'));
      expect(tester.getRect(list).contains(tester.getCenter(record)), isTrue);
      await tester.drag(
        find.byKey(const ValueKey('notebook_audio_drag_handle')),
        const Offset(0, -360),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(sheet).height, 736);
      expect(find.byKey(const ValueKey('notebook_pages_tab')), findsNothing);
      await tester.tap(find.text('Audio Clip 1'));
      await tester.pumpAndSettle();
      expect(find.text('Marcus discussed the project.'), findsOneWidget);
      final speedButton = find.widgetWithText(TextButton, '1.0×');
      for (final control in [
        speedButton,
        find.widgetWithIcon(IconButton, Icons.replay_10_rounded),
        find.byKey(const ValueKey('notebook_audio_play')),
        find.widgetWithIcon(IconButton, Icons.forward_10_rounded),
      ]) {
        expect(tester.getSize(control), const Size.square(48));
      }
      await tester.drag(
        find.byKey(const ValueKey('notebook_audio_drag_handle')),
        const Offset(0, 360),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(sheet).height, 392);
      expect(find.text('Summary'), findsNothing);
      expect(find.text('Generate Notes'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('notebook_audio_play')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Forward 10 seconds'));
      await tester.pumpAndSettle();
      expect(player.lastSeek, const Duration(seconds: 10));
      await tester.tap(find.byTooltip('Back 10 seconds'));
      await tester.pumpAndSettle();
      expect(player.lastSeek, Duration.zero);
      for (final speed in [1.5, 2.0, .7, 1.0]) {
        await tester.tap(find.text('${player.speed}×'));
        await tester.pumpAndSettle();
        expect(find.byType(MenuItemButton), findsNWidgets(4));
        await tester.tap(find.widgetWithText(MenuItemButton, '$speed×'));
        await tester.pumpAndSettle();
        expect(player.speed, speed);
      }
      await tester.tap(find.byTooltip('Search transcript'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Marcus');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Marcus discussed the project.'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'TextDoc microphone starts recording and saves to its audio collection',
    (tester) async {
      final store = _MemoryAudioStore([]);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: NotebookAudioSheet(
              notebookId: 'textdoc_doc',
              isTextDocument: true,
              startRecording: true,
              store: store,
              transcriptionService: _FakeTranscriptionService(),
              recorder: _FakeRecorder(),
              player: _FakeAudioPlayer(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Stop'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('notebook_record_button')));
      await tester.pumpAndSettle();
      final saved = await store.load('textdoc_doc');
      expect(saved, hasLength(1));
      expect(saved.single.notebookId, 'textdoc_doc');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'audio panel opens clip details and requests transcription from Whisper',
    (tester) async {
      final now = DateTime.utc(2026, 8, 26, 2);
      final recording = NotebookAudioRecording(
        id: 'clip-1',
        notebookId: 'notebook-1',
        title: 'Audio Clip 1',
        localPath: 'C:/test/audio.m4a',
        durationMilliseconds: 6000,
        sizeBytes: 42,
        createdAt: now,
        updatedAt: now,
      );
      final store = _MemoryAudioStore([recording]);
      final transcriber = _FakeTranscriptionService();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: NotebookAudioSheet(
              notebookId: 'notebook-1',
              store: store,
              transcriptionService: transcriber,
              recorder: _FakeRecorder(),
              player: _FakeAudioPlayer(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('notebook_audio_sheet')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('notebook_pages_tab')), findsNothing);
      expect(find.byKey(const ValueKey('notebook_audio_tab')), findsNothing);
      expect(find.text('Audio Clip 1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('notebook_audio_clip-1')));
      await tester.pumpAndSettle();

      expect(find.text('Summary'), findsNothing);
      expect(find.text('Generate Notes'), findsNothing);
      expect(
        find.byKey(const ValueKey('notebook_audio_transcript_tab')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('notebook_transcribe_button')),
        findsOneWidget,
      );
      expect(find.text('Transcribe with Whisper'), findsOneWidget);
      expect(find.text('Create a transcript'), findsNothing);
      expect(
        find.textContaining('Your computer transcribes this clip with Whisper'),
        findsNothing,
      );
      expect(transcriber.callCount, 0);

      await tester.ensureVisible(
        find.byKey(const ValueKey('notebook_transcribe_button')),
      );
      await tester.tap(
        find.byKey(const ValueKey('notebook_transcribe_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hello from Whisper.'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('notebook_selectable_transcript')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('notebook_copy_transcript')),
        findsOneWidget,
      );
      expect(transcriber.callCount, 1);
      expect(store.recordings.single.hasTranscript, isTrue);
    },
  );

  testWidgets('plays, pauses, and seeks a recording inside the audio sheet', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 8, 26, 2);
    final recording = NotebookAudioRecording(
      id: 'clip-1',
      notebookId: 'notebook-1',
      title: 'Audio Clip 1',
      localPath: 'C:/test/audio.m4a',
      durationMilliseconds: 6000,
      sizeBytes: 42,
      createdAt: now,
      updatedAt: now,
    );
    final player = _FakeAudioPlayer();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: NotebookAudioSheet(
            notebookId: 'notebook-1',
            store: _MemoryAudioStore([recording]),
            transcriptionService: _FakeTranscriptionService(),
            recorder: _FakeRecorder(),
            player: player,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notebook_audio_clip-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('notebook_audio_play')));
    await tester.pump();

    expect(player.loadedPath, recording.localPath);
    expect(player.playCalls, 1);
    expect(find.byTooltip('Pause'), findsOneWidget);

    player.emitPosition(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('00:03'), findsOneWidget);

    final timeline = find.byKey(const ValueKey('notebook_audio_seek'));
    final center = tester.getCenter(timeline);
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(Offset(tester.getSize(timeline).width / 4, 0));
    await tester.pump();
    expect(player.lastSeek, isNull);
    expect(find.text('00:04'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(player.lastSeek!.inMilliseconds, inInclusiveRange(4000, 4999));
    expect(find.byTooltip('Pause'), findsOneWidget);

    player.notifier.value = player.notifier.value.copyWith(isLoading: true);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('notebook_audio_play')));
    await tester.pump();
    expect(player.pauseCalls, 1);
    player.notifier.value = player.notifier.value.copyWith(isLoading: false);
    await tester.pump();
    expect(find.byTooltip('Play'), findsOneWidget);

    await tester.tapAt(center);
    await tester.pump();
    expect(player.lastSeek, const Duration(seconds: 3));
    expect(player.playCalls, 1);

    await tester.tap(find.byKey(const ValueKey('notebook_audio_detail_back')));
    await tester.pump();
    expect(player.stopCalls, 1);
  });

  testWidgets('shows and persists Whisper text while recording', (
    tester,
  ) async {
    final completedClips = <NotebookAudioRecording>[];
    final store = _MemoryAudioStore(<NotebookAudioRecording>[]);
    final transcriber = _FakeLiveTranscriptionService();
    final recorder = _FakeStreamingRecorder();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: NotebookAudioSheet(
            notebookId: 'notebook-1',
            store: store,
            transcriptionService: transcriber,
            recorder: recorder,
            player: _FakeAudioPlayer(),
            onRecorded: completedClips.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Transcription language'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('notebook_record_button')));
    for (var attempt = 0; attempt < 20; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('notebook_record_button')),
      );
      if (button.onPressed != null) break;
    }
    expect(transcriber.prepareCalls, 1);
    expect(transcriber.startCalls, 1);
    expect(transcriber.language, 'auto');
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('notebook_record_button')),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      find.byKey(const ValueKey('notebook_live_transcript_preview')),
      findsOneWidget,
    );

    recorder.emit(Uint8List.fromList(<int>[1, 2, 3, 4]));
    transcriber.session.emit('The lecturer is introducing the topic.');
    await tester.pump();
    expect(find.text('The lecturer is introducing the topic.'), findsOneWidget);
    expect(transcriber.session.audio, <int>[1, 2, 3, 4]);

    transcriber.session.finalText =
        'The lecturer is introducing the final topic.';
    await tester.tap(find.byKey(const ValueKey('notebook_record_button')));
    for (
      var attempt = 0;
      attempt < 20 &&
          (store.recordings.isEmpty || !store.recordings.single.hasTranscript);
      attempt++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(store.recordings, hasLength(1));
    expect(transcriber.session.stopCalls, 1);
    expect(completedClips.single.id, store.recordings.single.id);
    expect(completedClips.single.transcript, transcriber.session.finalText);
    expect(transcriber.session.stopCompleted, isTrue);
    expect(transcriber.session.returnedText, transcriber.session.finalText);
    expect(store.upsertCalls, 1);
    expect(
      store.recordings.single.transcript,
      'The lecturer is introducing the final topic.',
    );
    expect(
      store.recordings.single.transcriptionStatus,
      NotebookAudioTranscriptionStatus.completed,
    );
    expect(
      find.byKey(const ValueKey('notebook_live_transcript_preview')),
      findsNothing,
    );
  });
}

class _MemoryAudioStore implements NotebookAudioStore {
  _MemoryAudioStore(this.recordings);

  List<NotebookAudioRecording> recordings;
  int upsertCalls = 0;
  bool failWrites = false;

  @override
  Future<String> createRecordingPath(String notebookId) async =>
      'C:/test/new.m4a';

  @override
  Future<List<NotebookAudioRecording>> load(String notebookId) async =>
      List<NotebookAudioRecording>.from(recordings);

  @override
  Future<NotebookAudioRecording> registerRecording({
    required String notebookId,
    required String localPath,
    required Duration duration,
    String? title,
  }) async {
    final now = DateTime.utc(2026, 8, 26, 3);
    final recording = NotebookAudioRecording(
      id: 'new-clip',
      notebookId: notebookId,
      title: title ?? 'Audio Clip 2',
      localPath: localPath,
      durationMilliseconds: duration.inMilliseconds,
      sizeBytes: 0,
      createdAt: now,
      updatedAt: now,
    );
    recordings = [recording, ...recordings];
    return recording;
  }

  @override
  Future<void> remove({
    required String notebookId,
    required String recordingId,
  }) async {
    recordings = recordings
        .where((recording) => recording.id != recordingId)
        .toList(growable: false);
  }

  @override
  Future<void> upsert(NotebookAudioRecording recording) async {
    if (failWrites) throw StateError('Storage unavailable');
    upsertCalls += 1;
    final index = recordings.indexWhere((item) => item.id == recording.id);
    if (index == -1) {
      recordings = [recording, ...recordings];
      return;
    }
    final updated = List<NotebookAudioRecording>.from(recordings);
    updated[index] = recording;
    recordings = updated;
  }
}

class _FakeTranscriptionService implements JMAudioTranscriptionService {
  int callCount = 0;

  @override
  Future<String> transcribe({
    required String audioPath,
    String? language,
  }) async {
    callCount += 1;
    return 'Hello from Whisper.';
  }
}

class _FakeLiveTranscriptionService
    implements JMAudioTranscriptionService, JMLiveAudioTranscriptionService {
  int prepareCalls = 0;
  int startCalls = 0;
  String? language;
  final _FakeLiveTranscriptionSession session = _FakeLiveTranscriptionSession();

  @override
  Future<void> prepareLiveTranscription() async {
    prepareCalls += 1;
  }

  @override
  Future<JMLiveAudioTranscriptionSession> startLiveTranscription({
    String? language,
  }) async {
    startCalls += 1;
    this.language = language;
    return session;
  }

  @override
  Future<String> transcribe({
    required String audioPath,
    String? language,
  }) async => 'File fallback';
}

class _FakeLiveTranscriptionSession implements JMLiveAudioTranscriptionSession {
  final StreamController<String> _partials = StreamController<String>();
  final List<int> audio = <int>[];
  String finalText = '';
  String? returnedText;
  int stopCalls = 0;
  bool stopCompleted = false;
  Future<String>? _stopFuture;

  @override
  Stream<String> get partials => _partials.stream;

  void emit(String text) => _partials.add(text);

  @override
  void addAudio(Uint8List pcm16Bytes) => audio.addAll(pcm16Bytes);

  @override
  Future<String> stop() {
    stopCalls += 1;
    return _stopFuture ??= _finish();
  }

  Future<String> _finish() async {
    await _partials.close();
    stopCompleted = true;
    returnedText = finalText;
    return returnedText!;
  }
}

class _FakeAudioPlayer
    implements NotebookAudioPlayerController, NotebookAudioPlaybackOptions {
  double speed = 1;
  @override
  Future<void> setSpeed(double value) async {
    speed = value;
  }

  @override
  Future<void> setVolume(double value) async {}
  final ValueNotifier<NotebookAudioPlaybackState> notifier =
      ValueNotifier<NotebookAudioPlaybackState>(
        const NotebookAudioPlaybackState(),
      );

  String? loadedPath;
  int playCalls = 0;
  int pauseCalls = 0;
  int stopCalls = 0;
  Duration? lastSeek;

  @override
  ValueListenable<NotebookAudioPlaybackState> get state => notifier;

  @override
  Future<void> load({
    required String localPath,
    required Duration fallbackDuration,
  }) async {
    loadedPath = localPath;
    notifier.value = NotebookAudioPlaybackState(
      localPath: localPath,
      duration: fallbackDuration,
    );
  }

  @override
  Future<void> play() async {
    playCalls += 1;
    notifier.value = notifier.value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauseCalls += 1;
    notifier.value = notifier.value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
    notifier.value = notifier.value.copyWith(position: position);
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
    loadedPath = null;
    notifier.value = const NotebookAudioPlaybackState();
  }

  @override
  Future<void> dispose() async {
    notifier.dispose();
  }

  void emitPosition(Duration position) {
    notifier.value = notifier.value.copyWith(position: position);
  }
}

class _FakeRecorder implements NotebookAudioRecorderDriver {
  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<void> start({required String path}) async {}

  @override
  Future<String?> stop() async => 'C:/test/new.m4a';
}

class _FakeStreamingRecorder
    implements
        NotebookAudioRecorderDriver,
        NotebookAudioStreamingRecorderDriver,
        NotebookAudioPausableRecorderDriver {
  bool paused = false;
  @override
  Future<void> pause() async {
    paused = true;
  }

  @override
  Future<void> resume() async {
    paused = false;
  }

  final StreamController<Uint8List> _audio = StreamController<Uint8List>();
  String? path;

  void emit(Uint8List bytes) => _audio.add(bytes);

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<void> start({required String path}) async {
    this.path = path;
    _audio.stream.listen((_) {});
  }

  @override
  Future<Stream<Uint8List>> startPcm16Stream({required String path}) async {
    this.path = path;
    return _audio.stream;
  }

  @override
  Future<String?> stop() async {
    await _audio.close();
    return path;
  }

  @override
  Future<void> cancel() async {
    if (!_audio.isClosed) await _audio.close();
  }

  @override
  Future<void> dispose() async {
    if (!_audio.isClosed) await _audio.close();
  }
}

class _ConnectingGlassesRecorder extends SourceNotebookAudioRecorder {
  final ready = Completer<Stream<Uint8List>>();

  @override
  Future<String?> stop() async => "C:/test/audio.wav";

  @override
  Future<Stream<Uint8List>> startPcm16Stream({required String path}) =>
      ready.future;
}
