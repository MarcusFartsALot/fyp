import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/ai_notes.dart';
import 'package:jm_notes/data/notebook_audio_recording.dart';
import 'package:jm_notes/services/notebook_audio_storage.dart';
import 'package:jm_notes/services/notebook_audio_player.dart';
import 'package:jm_notes/services/summarized_notes_store.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'package:jm_notes/widgets/notebook/notebook_ai_sheet.dart';
import 'package:jm_notes/widgets/notebook/notebook_tool_sheets.dart';
import 'package:jm_notes/widgets/pages/ai_notes_flow.dart';
import 'package:jm_notes/widgets/pages/ai_notes_presentation.dart';

class AudioStore extends Fake implements NotebookAudioStore {
  AudioStore(this.clips);
  final List<NotebookAudioRecording> clips;
  @override
  Future<List<NotebookAudioRecording>> load(String id) async => clips;
}

class SummaryStore extends Fake implements SummarizedNotesStore {
  final notes = <SummarizedNote>[];
  @override
  Future<List<SummarizedNote>> load(String userId, String documentId) async =>
      notes
          .where(
            (note) =>
                note.userId == userId && note.result.documentId == documentId,
          )
          .toList();
  @override
  Future<void> save(SummarizedNote note) async {
    notes.add(note);
  }

  @override
  Future<void> markAdded(SummarizedNote note) async {
    final index = notes.indexOf(note);
    notes[index] = SummarizedNote(
      userId: note.userId,
      result: note.result,
      createdAt: note.createdAt,
      added: true,
    );
  }

  @override
  Future<void> remove(SummarizedNote note) async {
    notes.removeWhere(
      (item) =>
          item.userId == note.userId &&
          item.result.documentId == note.result.documentId &&
          item.result.jobId == note.result.jobId,
    );
  }
}

class PreviewPlayer extends Fake implements NotebookAudioPlayerController {
  @override
  final ValueNotifier<NotebookAudioPlaybackState> state = ValueNotifier(
    const NotebookAudioPlaybackState(),
  );
  int stops = 0;
  @override
  Future<void> load({
    required String localPath,
    required Duration fallbackDuration,
  }) async {
    state.value = NotebookAudioPlaybackState(
      localPath: localPath,
      duration: fallbackDuration,
    );
  }

  @override
  Future<void> play() async =>
      state.value = state.value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async =>
      state.value = state.value.copyWith(isPlaying: false);
  @override
  Future<void> seek(Duration position) async =>
      state.value = state.value.copyWith(position: position);
  @override
  Future<void> stop() async {
    stops++;
    state.value = const NotebookAudioPlaybackState();
  }
}

void main() {
  testWidgets('audio and summarized notes go back to the AI menu', (
    tester,
  ) async {
    final flow = AiNotesFlow(
      session: () => const AiNotesSession('owner', 'token'),
      notesStore: SummaryStore(),
      audioBuilder:
          (id) => NotebookAiSheet(
            notebookId: id,
            pageText: const [],
            store: AudioStore([]),
          ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed:
                      () => flow.run(
                        context,
                        documentId: 'doc',
                        userId: 'owner',
                        title: 'Notebook',
                        onSave: (_) async {},
                      ),
                  child: const Text('Open AI'),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Open AI'));
    await tester.pumpAndSettle();
    expect(find.text('Use your transcribed recordings'), findsNothing);
    Finder tile(String label) =>
        find.ancestor(of: find.text(label), matching: find.byType(ListTile));
    expect(
      tester.getSize(tile('Choose from recordings')),
      tester.getSize(tile('Summarized Notes')),
    );
    await tester.tap(find.text('Choose from recordings'));
    await tester.pumpAndSettle();
    expect(find.text('Audio notes'), findsOneWidget);
    expect(find.byTooltip('Close'), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('AI summarize'), findsOneWidget);
    await tester.tap(find.text('Summarized Notes'));
    await tester.pumpAndSettle();
    expect(find.text('No summarized notes yet'), findsOneWidget);
    expect(find.byTooltip('Close'), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Choose from recordings'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'From audio opens the restored path and saves into its originating document',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saved = <AiNotesResult>[];
      var cancelAdd = true;
      var failNextAdd = false;
      final attempts = <String>[];
      final summaries = SummaryStore();
      String? openedDocument;
      final flow = AiNotesFlow(
        notesStore: summaries,
        session: () => const AiNotesSession('owner', 'test-token'),
        audioBuilder: (id) {
          openedDocument = id;
          return Builder(
            builder:
                (context) => TextButton(
                  onPressed: () => Navigator.pop(context, 'My audio summary'),
                  child: const Text('Return audio notes'),
                ),
          );
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () => flow.run(
                          context,
                          documentId: 'document',
                          userId: 'owner',
                          title: 'Workshop',
                          onSave: (result) async {
                            attempts.add(result.jobId);
                            if (cancelAdd) {
                              cancelAdd = false;
                              throw const AiNotesCancelled();
                            }
                            if (failNextAdd) {
                              failNextAdd = false;
                              throw const AiNotesException('Save interrupted');
                            }
                            saved.add(result);
                          },
                        ),
                    child: const Text('Open AI'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('Open AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose from recordings'));
      await tester.pumpAndSettle();
      expect(openedDocument, 'document');
      await tester.tap(find.text('Return audio notes'));
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      expect(summaries.notes.single.result.markdown, 'My audio summary');
      expect(find.text('Summarized Notes'), findsOneWidget);
      await tester.tap(find.text('My audio summary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to document'));
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      expect(summaries.notes.single.added, isFalse);
      expect(
        find.text('Could not add these notes. Please try again.'),
        findsNothing,
      );
      await tester.tap(find.text('Add to document'));
      await tester.pumpAndSettle();
      expect(saved.single.documentId, 'document');
      expect(saved.single.markdown, 'My audio summary');
      expect(find.text('Notes added'), findsOneWidget);
      failNextAdd = true;
      await tester.tap(find.text('Add to document'));
      await tester.pumpAndSettle();
      expect(saved, hasLength(1));
      final interruptedId = attempts.last;
      await tester.tap(find.text('Add to document'));
      await tester.pumpAndSettle();
      expect(attempts.last, interruptedId);
      expect(saved, hasLength(2));
      expect(saved[0].jobId, isNot(saved[1].jobId));
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_back')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Summarized Notes'));
      await tester.pumpAndSettle();
      expect(find.text('My audio summary'), findsOneWidget);
      await tester.tap(find.text('My audio summary'));
      await tester.pumpAndSettle();
      expect(find.text('Add to document'), findsOneWidget);
      await tester.tap(find.text('Add to document'));
      await tester.pumpAndSettle();
      expect(saved, hasLength(3));
      expect(saved.map((result) => result.jobId).toSet(), hasLength(3));
      await tester.tap(find.text('Delete summary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(summaries.notes, hasLength(1));
      await tester.tap(find.text('Delete summary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(summaries.notes, isEmpty);
      expect(find.text('No summarized notes yet'), findsOneWidget);
      expect(saved, hasLength(3));
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
      await tester.pumpAndSettle();
      expect(find.text('Open AI'), findsOneWidget);
    },
  );

  testWidgets('audio bot receives only selected saved transcript text', (
    tester,
  ) async {
    final now = DateTime.utc(2026);
    final clip = NotebookAudioRecording(
      id: 'clip',
      notebookId: 'doc',
      title: 'Workshop recording',
      localPath: 'recording.wav',
      durationMilliseconds: 1200,
      sizeBytes: 100,
      createdAt: now,
      updatedAt: now,
      transcript: 'The workshop explains testing and feedback',
    );
    String? input, accepted;
    var generated = 0, saveAttempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  child: const Text('Audio'),
                  onPressed:
                      () async =>
                          accepted = await showNotebookSheet<String>(
                            context,
                            NotebookAiSheet(
                              notebookId: 'doc',
                              pageText: const [],
                              store: AudioStore([clip]),
                              generateNotes: (text) async {
                                generated++;
                                input = text;
                                return 'Audio study notes';
                              },
                              onGenerated: (notes, clips) async {
                                saveAttempts++;
                                expect(clips.single.id, clip.id);
                                if (saveAttempts == 1) {
                                  throw const FileSystemException(
                                    'Disk unavailable',
                                  );
                                }
                              },
                            ),
                          ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    expect(find.text('Audio notes'), findsOneWidget);
    await tester.tap(find.text('Workshop recording'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Generate Notes'));
    await tester.pumpAndSettle();
    expect(input, clip.transcript);
    expect(accepted, isNull);
    expect(
      find.text('Could not save your summarized notes. Please try again.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Generate Notes'));
    await tester.pumpAndSettle();
    expect(generated, 1);
    expect(saveAttempts, 2);
    expect(find.text('Add notes to page'), findsNothing);
    expect(find.text('Audio study notes'), findsNothing);
    expect(accepted, 'Audio study notes');
  });

  testWidgets('audio queue previews clips and summarizes in selected order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.utc(2026);
    final clips = [
      for (final name in ['First lecture', 'Second lecture'])
        NotebookAudioRecording(
          id: name,
          notebookId: 'doc',
          title: name,
          localPath: '$name.wav',
          durationMilliseconds: 60000,
          sizeBytes: 100,
          createdAt: now,
          updatedAt: now,
          transcript: 'Transcript of $name',
        ),
    ];
    final player = PreviewPlayer();
    addTearDown(player.state.dispose);
    String? input;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed:
                      () => showNotebookSheet<String>(
                        context,
                        NotebookAiSheet(
                          notebookId: 'doc',
                          pageText: const [],
                          store: AudioStore(clips),
                          player: player,
                          generateNotes: (text) async {
                            input = text;
                            return 'Summary';
                          },
                        ),
                      ),
                  child: const Text('Open audio'),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Open audio'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_audio_select_all')));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai_audio_select_all')));
    await tester.pumpAndSettle();
    expect(find.text('0 selected'), findsOneWidget);
    await tester.ensureVisible(find.text('Second lecture'));
    await tester.tap(find.text('Second lecture'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Preview Second lecture'));
    await tester.tap(find.byTooltip('Preview Second lecture'));
    await tester.pumpAndSettle();
    expect(player.state.value.localPath, 'Second lecture.wav');
    expect(player.state.value.isPlaying, isTrue);
    expect(find.byTooltip('Pause Second lecture'), findsOneWidget);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(30000);
    await tester.pumpAndSettle();
    expect(player.state.value.position, const Duration(seconds: 30));
    await tester.ensureVisible(find.byTooltip('Pause Second lecture'));
    await tester.tap(find.byTooltip('Pause Second lecture'));
    await tester.pumpAndSettle();
    expect(player.state.value.isPlaying, isFalse);
    await tester.ensureVisible(find.text('First lecture'));
    await tester.tap(find.text('First lecture'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('First lecture')).dy,
      lessThan(tester.getTopLeft(find.text('Second lecture')).dy),
    );
    await tester.ensureVisible(find.text('Generate Notes'));
    await tester.tap(find.text('Generate Notes'));
    await tester.pumpAndSettle();
    expect(
      input,
      'Transcript of Second lecture\n\nTranscript of First lecture',
    );
    expect(player.stops, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  for (final dark in [false, true]) {
    testWidgets(
      'image sources remain clear on a small screen with large text: dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final sources = <String>[];
        Future<void> showSelection(List<String> paths) => tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: AiImageSelectionView(
                  paths: paths,
                  onSource: sources.add,
                  onRemove: (_) {},
                  onMove: (_, __) {},
                  adding: false,
                  glassesAvailable: true,
                ),
              ),
            ),
          ),
        );
        await showSelection(const []);
        expect(find.textContaining('20'), findsNothing);
        for (final label in ['Camera', 'Gallery', 'Glasses']) {
          await tester.tap(find.text(label));
        }
        expect(sources, ['camera', 'gallery', 'glasses']);
        await showSelection(const ['missing-photo.jpg']);
        expect(find.text('1 / 20'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'generation has one animated message and respects reduced motion',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AiNotesGeneratingView())),
      );
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.text('Creating your notes'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('PC'), findsNothing);
      expect(find.textContaining('Tailscale'), findsNothing);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(body: AiNotesGeneratingView()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  if (Platform.environment['AI_NOTES_PREVIEW'] == '1') {
    testWidgets('render compact audio selection preview', (tester) async {
      tester.view.physicalSize = const Size(430, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        for (final family in ['Inter', 'Roboto', 'NotebookModern']) {
          await (FontLoader(family)..addFont(
            rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
          )).load();
        }
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      final key = GlobalKey();
      final date = DateTime(2026, 11, 16, 10, 24);
      final titles = [
        'Lecture 01 – AI Overview',
        'Lecture 01 – Key Points',
        'Meeting – Project Discussion',
        'Quick Note – Important',
        'Lecture 02 – Summary',
      ];
      final clips = [
        for (var i = 0; i < titles.length; i++)
          NotebookAudioRecording(
            id: '$i',
            notebookId: 'doc',
            title: titles[i],
            localPath: '$i.wav',
            durationMilliseconds: (755 - i * 31) * 1000,
            sizeBytes: 100,
            createdAt: date.subtract(Duration(hours: i)),
            updatedAt: date,
            transcript: 'Transcript of ${titles[i]}',
          ),
      ];
      for (final dark in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: RepaintBoundary(
              key: key,
              child: Scaffold(
                body: Center(
                  child: NotebookAiSheet(
                    notebookId: 'doc',
                    pageText: const [],
                    store: AudioStore(clips),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final i in [0, 1, 3]) {
          await tester.ensureVisible(find.text(titles[i]));
          await tester.tap(find.text(titles[i]));
          await tester.pumpAndSettle();
        }
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/ai-audio-${dark ? 'dark' : 'light'}-selection.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('render image selection and generation previews', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await (FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
        await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
        await (FontLoader(
          'packages/font_awesome_flutter/FontAwesomeSolid',
        )..addFont(
          rootBundle.load(
            'packages/font_awesome_flutter/lib/fonts/Font-Awesome-7-Free-Solid-900.otf',
          ),
        )).load();
        await (FontLoader('NotebookModern')
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      final key = GlobalKey();
      for (final dark in [false, true]) {
        for (final generating in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: (dark ? AppTheme.darkTheme : AppTheme.lightTheme).copyWith(
                textTheme: (dark ? AppTheme.darkTheme : AppTheme.lightTheme)
                    .textTheme
                    .apply(fontFamily: 'NotebookModern'),
              ),
              home: RepaintBoundary(
                key: key,
                child: Scaffold(
                  appBar: AppBar(
                    title: Text(generating ? 'AI study notes' : 'Add images'),
                  ),
                  body:
                      generating
                          ? const AiNotesGeneratingView()
                          : AiImageSelectionView(
                            paths: const [],
                            onSource: (_) {},
                            onRemove: (_) {},
                            onMove: (_, __) {},
                            adding: false,
                            glassesAvailable: true,
                          ),
                  bottomNavigationBar: Padding(
                    padding: const EdgeInsets.all(20),
                    child:
                        generating
                            ? TextButton(
                              onPressed: () {},
                              child: const Text('Cancel'),
                            )
                            : FilledButton(
                              onPressed: () {},
                              child: const Text(
                                'Create study notes',
                                style: TextStyle(fontFamily: 'NotebookModern'),
                              ),
                            ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 1300));
          await tester.runAsync(() async {
            final boundary =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              'build/ai-notes-${dark ? 'dark' : 'light'}-${generating ? 'generating' : 'selection'}.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
