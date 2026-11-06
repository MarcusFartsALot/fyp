import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/ai_notes.dart';
import 'package:jm_notes/data/notebook_audio_recording.dart';
import 'package:jm_notes/services/notebook_audio_storage.dart';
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

void main() {
  testWidgets(
    'From audio opens the restored path and saves into its originating document',
    (tester) async {
      final saved = <AiNotesResult>[];
      String? openedDocument;
      final flow = AiNotesFlow(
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
                          onSave: (result) async => saved.add(result),
                        ),
                    child: const Text('Open AI'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('Open AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('From audio'));
      await tester.pumpAndSettle();
      expect(openedDocument, 'document');
      await tester.tap(find.text('Return audio notes'));
      await tester.pumpAndSettle();
      expect(saved.single.documentId, 'document');
      expect(saved.single.markdown, 'My audio summary');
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
                                input = text;
                                return 'Audio study notes';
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
    await tester.tap(find.text('Add notes to page'));
    await tester.pumpAndSettle();
    expect(accepted, 'Audio study notes');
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
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: AiImageSelectionView(
                  paths: const [],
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
        for (final label in ['Camera', 'Gallery', 'Glasses']) {
          await tester.tap(find.text(label));
        }
        expect(sources, ['camera', 'gallery', 'glasses']);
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
