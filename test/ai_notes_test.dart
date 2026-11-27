import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jm_notes/config/ai_notes_config.dart';
import 'package:jm_notes/data/ai_notes.dart';
import 'package:jm_notes/data/notebook_element.dart';
import 'package:jm_notes/data/notebook_audio_recording.dart';
import 'package:jm_notes/services/notebook_audio_storage.dart';
import 'package:jm_notes/data/structured_ocr.dart';
import 'package:jm_notes/services/ai_image_batch.dart';
import 'package:jm_notes/services/ai_notes_canvas_layout.dart';
import 'package:jm_notes/services/ai_notes_client.dart';
import 'package:jm_notes/services/ocr_image_file.dart';
import 'package:jm_notes/widgets/notebook/notebook_audio_clip_row.dart';
import 'package:jm_notes/widgets/notebook/notebook_audio_sheet.dart';
import 'package:jm_notes/widgets/pages/ai_notes_flow.dart';
import 'support/pump_with_io.dart';

const doc = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const job = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const identity = AiNotesSession('owner', 'test-token');
const result = AiNotesResult(
  jobId: job,
  documentId: doc,
  sourceCount: 1,
  markdown:
      '# Security\n\n## Steps\n1. **Identify** risks\n2. Reduce risks\n\n- Review the result\n',
);

class Adapter implements HttpClientAdapter {
  Adapter(this.handle);
  final Future<ResponseBody> Function(RequestOptions) handle;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelFuture,
  ) => handle(options);
  @override
  void close({bool force = false}) {}
}

class Batch extends AiImageBatch {
  Batch() {
    paths.add('missing-test-thumbnail');
  }
  bool disposed = false;
  int reads = 0;
  @override
  Future<List<String>> recognize({
    required bool Function() cancelled,
    List<String>? imagePaths,
  }) async {
    reads++;
    return [
      'Software security protects software against attacks throughout its development lifecycle',
    ];
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    paths.clear();
  }
}

class Client extends AiNotesClient {
  Client()
    : super(
        endpoint: Uri.parse('https://pc.test.ts.net'),
        ownerId: 'owner',
        session: () => identity,
      );
  final ready = Completer<AiNotesResult>();
  bool closed = false;
  List<String> submitted = [];
  @override
  Future<void> checkConnection() async {}
  @override
  Future<AiNotesResult> summarize({
    required String documentId,
    required List<String> sources,
  }) {
    submitted = sources;
    return ready.future;
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

class _GalleryBatch extends AiImageBatch {
  @override
  Future<void> add(List<String> sources, {String source = 'gallery'}) async {
    paths.addAll(sources);
  }

  @override
  Future<void> remove(int index) async {
    paths.removeAt(index);
  }

  @override
  Future<List<String>> recognize({
    required bool Function() cancelled,
    List<String>? imagePaths,
  }) async => [for (final path in imagePaths ?? paths) 'Text from $path'];
}

class _Clips extends Fake implements NotebookAudioStore {
  final ids = ['lecture', 'discussion', 'pending'];
  @override
  Future<List<NotebookAudioRecording>> load(String notebookId) async => [
    for (final id in ids)
      NotebookAudioRecording(
        id: id,
        notebookId: notebookId,
        title: id,
        localPath: '$id.wav',
        durationMilliseconds: 2500,
        sizeBytes: 32,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        transcript: id == 'pending' ? null : '$id transcript',
      ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'summary layout keeps occupied space and continues after a full page',
    () {
      const original = TextElement(
        id: 'existing',
        x: .1,
        y: .1,
        width: .8,
        height: .15,
        zIndex: 5,
        text: 'Existing notes',
      );
      final inserted = layoutAiNotes(
        result,
        pageAspectRatio: .7,
        existingElements: [original],
      );
      expect(inserted.first.first.y, greaterThan(original.y + original.height));
      expect(inserted.first.first.zIndex, greaterThan(original.zIndex));
      final overflow = layoutAiNotes(
        result,
        pageAspectRatio: 1.4,
        continuationAspectRatio: .7,
        existingElements: [original.copyWith(y: .85)],
      );
      expect(overflow.first, isEmpty);
      expect(overflow[1], isNotEmpty);
      expect(overflow[1].first.y, .08);
    },
  );
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'formatted notes append after content regardless of cursor selection',
    () {
      final controller = quill.QuillController(
        document: quill.Document.fromJson([
          {'insert': 'Keep my original notes\n'},
        ]),
        selection: const TextSelection(baseOffset: 0, extentOffset: 4),
      );
      expect(
        appendRecognizedDocument(
          controller,
          quill.Document.fromJson(result.delta),
        ),
        isTrue,
      );
      expect(
        controller.document.toPlainText(),
        startsWith('Keep my original notes\n\nSecurity'),
      );
      final operations = controller.document.toDelta().toJson();
      expect(
        operations.where((o) => o['attributes']?['list'] == 'ordered').length,
        2,
      );
      expect(operations.any((o) => o['attributes']?['bold'] == true), isTrue);
      controller.dispose();
    },
  );

  test('long notes paginate without losing text or leaving the page', () {
    final text = List.generate(700, (i) => 'token$i 中文').join(' ');
    final notes = AiNotesResult(
      jobId: job,
      documentId: doc,
      sourceCount: 1,
      markdown: text,
    );
    final pages = layoutAiNotes(notes, pageAspectRatio: .707);
    expect(pages.length, greaterThan(1));
    final elements = pages.expand((p) => p).toList();
    expect(
      elements.map((e) => e.text).join(' ').replaceAll(RegExp(r'\s+'), ' '),
      text,
    );
    for (final element in elements) {
      expect(element.y, greaterThanOrEqualTo(.08));
      expect(element.y + element.height, lessThanOrEqualTo(.891));
      expect(element.text.contains('\uFFFD'), isFalse);
    }
  });

  test('server URL allows private HTTPS and rejects embedded credentials', () {
    expect(AiNotesConfig.parseUrl('https://pc.tail123.ts.net').path, '/');
    for (final value in [
      'http://100.64.1.1',
      'https://pc.ts.net.evil.com',
      'https://user:secret@pc.ts.net',
      'https://pc.ts.net/path',
    ]) {
      expect(() => AiNotesConfig.parseUrl(value), throwsFormatException);
    }
  });

  test(
    'batch cleanup removes owned copies and preserves gallery originals',
    () async {
      final root = await Directory.systemTemp.createTemp('jm-ai-cache-test-');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => root.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await root.delete(recursive: true);
      });
      final original = await File(
        '${root.path}/original.jpg',
      ).writeAsBytes([1, 2, 3]);
      final unrelated = await Directory('${root.path}/other-feature').create();
      final batch = AiImageBatch();
      await batch.add([original.path]);
      final copy = File(batch.paths.single);
      expect(copy.path, isNot(original.path));
      expect(await copy.readAsBytes(), [1, 2, 3]);
      await batch.dispose();
      expect(await copy.exists(), isFalse);
      expect(await original.exists(), isTrue);
      expect(await unrelated.exists(), isTrue);
    },
  );

  test('AI input and capture history keep the same native OCR text', () async {
    const channel = MethodChannel('google_mlkit_text_recognizer');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final results = [
      'Salt dissolves in water',
      '# A literal label\n2. This line contains enough words for this image',
    ];
    var calls = 0;
    var closed = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'vision#closeTextRecognizer') {
        closed++;
        return null;
      }
      return {'text': results[calls++], 'blocks': <Object>[]};
    });
    final batch =
        AiImageBatch()..paths.addAll(['/local/first.png', '/local/second.png']);
    final sources = await batch.recognize(cancelled: () => false);
    expect(sources, results);
    expect(batch.captureSources(sources).map((source) => source.text), results);
    expect(closed, 1);
  });

  test('AI OCR keeps slide cards together in row order', () async {
    const channel = MethodChannel('google_mlkit_text_recognizer');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Map<String, Object> block(String text, Rect box) => {
      'text': text,
      'rect': {
        'left': box.left,
        'top': box.top,
        'right': box.right,
        'bottom': box.bottom,
      },
      'recognizedLanguages': <String>[],
      'points': <Object>[],
      'lines': <Object>[],
    };
    // ML Kit read the left column first on the captured 2×2 slide.
    final title = block(
      'Activity-based classification',
      const Rect.fromLTRB(33, 16, 496, 48),
    );
    final corrections = block(
      'Corrections',
      const Rect.fromLTRB(256, 176, 377, 191),
    );
    final correctionText = block(
      'Address a difference between expected\nand actual behaviour.',
      const Rect.fromLTRB(74, 211, 554, 246),
    );
    final reactive = block('Reactive', const Rect.fromLTRB(272, 401, 361, 416));
    final reactiveText = block(
      'Respond to detected problems\nor environmental change.',
      const Rect.fromLTRB(73, 437, 539, 472),
    );
    final enhancements = block(
      'Enhancements',
      const Rect.fromLTRB(805, 165, 960, 181),
    );
    final enhancementText = block(
      'Add requirements or improve implementation\nwithin existing requirements.',
      const Rect.fromLTRB(641, 201, 1047, 256),
    );
    final proactive = block(
      'Proactive',
      const Rect.fromLTRB(834, 401, 932, 416),
    );
    final proactiveText = block(
      'Improve the system\nor reduce future risks.',
      const Rect.fromLTRB(639, 437, 1107, 469),
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'vision#closeTextRecognizer') return null;
      return {
        'text': '',
        'blocks': [
          title,
          corrections,
          correctionText,
          reactive,
          reactiveText,
          enhancements,
          enhancementText,
          proactive,
          proactiveText,
        ],
      };
    });
    final batch = AiImageBatch()..paths.add('/local/slide.png');
    final sources = await batch.recognize(cancelled: () => false);
    final expected = [
      title,
      corrections,
      correctionText,
      enhancements,
      enhancementText,
      reactive,
      reactiveText,
      proactive,
      proactiveText,
    ].map((block) => block['text']).join('\n\n');
    expect(sources.single, expected);
  });

  test(
    'mixed text reaches Qwen in order and a lost POST reuses the payload',
    () async {
      final requests = <Map>[];
      final transcript = '${'a' * 39999}📚 final transcript words';
      const image = 'Readable text from the second source';
      final dio = Dio(BaseOptions(baseUrl: 'https://pc.test.ts.net/'));
      dio.httpClientAdapter = Adapter((options) async {
        if (options.method == 'DELETE') return ResponseBody.fromString('', 204);
        requests.add(options.data as Map);
        if (requests.length == 1) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        return ResponseBody.fromString(
          '{"job_id":"$job","document_id":"$doc","status":"completed","result":{"job_id":"$job","document_id":"$doc","source_count":3,"markdown":"# Checked notes\\n\\nReview the details in the second source."}}',
          202,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      final client = AiNotesClient(
        endpoint: Uri.parse(dio.options.baseUrl),
        ownerId: 'owner',
        session: () => identity,
        dio: dio,
      );
      Future<AiNotesResult> generate() =>
          client.summarize(documentId: doc, sources: [transcript, image]);
      await expectLater(generate(), throwsA(isA<AiNotesException>()));
      expect((await generate()).documentId, doc);
      expect(requests[0], requests[1]);
      expect(requests.first.containsKey('title'), isFalse);
      expect(requests.first['sources'], [
        {'image_index': 1, 'text': 'a' * 39999},
        {'image_index': 2, 'text': '📚 final transcript words'},
        {'image_index': 3, 'text': image},
      ]);
      await client.close();
    },
  );

  test('source limits reject unreadable and oversized input', () {
    expect(
      () => prepareAiSourceTexts(['valid image', '  ']),
      throwsA(isA<AiNotesException>()),
    );
    expect(
      () => prepareAiSourceTexts(List.filled(21, 'source')),
      throwsA(isA<AiNotesException>()),
    );
    expect(
      () => prepareAiSourceTexts(['x' * 180001]),
      throwsA(isA<AiNotesException>()),
    );
  });

  test(
    'a lone topic is rejected and brief factual text gets one retry',
    () async {
      final requests = <Map>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://pc.test.ts.net/'));
      dio.httpClientAdapter = Adapter((options) async {
        if (options.method == 'DELETE') return ResponseBody.fromString('', 204);
        requests.add(options.data as Map);
        return ResponseBody.fromString(
          '{"job_id":"$job","document_id":"$doc","status":"completed","result":'
          '{"job_id":"$job","document_id":"$doc","source_count":1,'
          '"markdown":"# Backup\\n\\nThere is not enough source content to explain this topic"}}',
          202,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      final client = AiNotesClient(
        endpoint: Uri.parse(dio.options.baseUrl),
        ownerId: 'owner',
        session: () => identity,
        dio: dio,
      );
      addTearDown(client.close);
      await expectLater(
        client.summarize(documentId: doc, sources: ['Backup']),
        throwsA(isA<AiNotesInsufficientSource>()),
      );
      expect(requests, isEmpty);

      await expectLater(
        client.summarize(
          documentId: doc,
          sources: ['Backups preserve files. Store one copy off site.'],
        ),
        throwsA(isA<AiNotesInsufficientSource>()),
      );
      expect(requests, hasLength(2));
      expect(requests.first['sources'], requests.last['sources']);
      expect(requests.first['request_id'], isNot(requests.last['request_id']));
      expect(requests.first.containsKey('title'), isFalse);
      expect(requests.last['title'], contains('facts explicitly stated'));
    },
  );

  test('response after account switch is rejected', () async {
    AiNotesSession? active = identity;
    final dio = Dio(BaseOptions(baseUrl: 'https://pc.test.ts.net/'));
    dio.httpClientAdapter = Adapter((options) async {
      active = const AiNotesSession('other-owner', 'another-token');
      return ResponseBody.fromString(
        '{"service":"jm-notes-summarizer","version":1}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    final client = AiNotesClient(
      endpoint: Uri.parse(dio.options.baseUrl),
      ownerId: 'owner',
      session: () => active,
      dio: dio,
    );
    await expectLater(
      client.checkConnection(),
      throwsA(isA<AiNotesException>()),
    );
    await client.close();
  });

  test('gateway failure reports that the AI service is unavailable', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://pc.test.ts.net/'));
    dio.httpClientAdapter = Adapter(
      (_) async => ResponseBody.fromString('Bad Gateway', 502),
    );
    final client = AiNotesClient(
      endpoint: Uri.parse(dio.options.baseUrl),
      ownerId: 'owner',
      session: () => identity,
      dio: dio,
    );
    addTearDown(client.close);
    await expectLater(
      client.checkConnection(),
      throwsA(
        isA<AiNotesConnectionException>().having(
          (error) => error.message,
          'message',
          contains('service is temporarily unavailable'),
        ),
      ),
    );
  });

  for (final invalid in ['document', 'count']) {
    test('rejects a completed result with a mismatched $invalid', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://pc.test.ts.net/'));
      dio.httpClientAdapter = Adapter(
        (options) async => ResponseBody.fromString(
          '{"job_id":"$job","document_id":"$doc","status":"completed","result":{"job_id":"$job","document_id":"${invalid == 'document' ? job : doc}","source_count":${invalid == 'count' ? 2 : 1},"markdown":"# Wrong result"}}',
          202,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        ),
      );
      final client = AiNotesClient(
        endpoint: Uri.parse(dio.options.baseUrl),
        ownerId: 'owner',
        session: () => identity,
        dio: dio,
      );
      await expectLater(
        client.summarize(
          documentId: doc,
          sources: ['One image of readable workshop text is given here'],
        ),
        throwsA(isA<AiNotesException>()),
      );
      await client.close();
    });
  }

  Future<void> mount(
    WidgetTester tester,
    AiImageBatch batch,
    Client client,
    Future<void> Function(AiNotesResult) save, {
    Brightness brightness = Brightness.dark,
    NotebookAudioStore? audioStore,
  }) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  child: const Text('Open'),
                  onPressed:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder:
                              (_) => AiNotesScreen(
                                documentId: doc,
                                userId: 'owner',
                                title: 'Workshop',
                                session: () => identity,
                                onSave: save,
                                batch: batch,
                                audioStore: audioStore,
                                recordingNotebookId:
                                    audioStore == null ? null : doc,
                                endpoint: Uri.parse('https://pc.test.ts.net/'),
                                clientFactory: (_) => client,
                              ),
                        ),
                      ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('study_notes_generate')),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Add audio opens the recorder and refreshes clips without clearing selections',
    (tester) async {
      final clips = _Clips();
      await mount(tester, Batch(), Client(), (_) async {}, audioStore: clips);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Leave AI study notes?'), findsOneWidget);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).content,
        isNull,
      );
      await tester.tap(find.text('Keep working'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('lecture'));
      await tester.tap(find.text('lecture'));
      await tester.pump();
      await tester.ensureVisible(find.text('Add audio'));
      await tester.tap(find.text('Add audio'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notebook_record_button')),
        findsOneWidget,
      );
      clips.ids.add('New recording');
      final newClip = (await clips.load(doc)).last;
      tester
          .widget<NotebookAudioSheet>(find.byType(NotebookAudioSheet))
          .onRecorded!(newClip);
      await tester.tap(find.byKey(const ValueKey('notebook_audio_close')));
      await tester.pumpAndSettle();
      expect(find.text('New recording'), findsOneWidget);
      expect(
        find.descendant(
          of: find.widgetWithText(NotebookAudioClipRow, 'New recording'),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<NotebookAudioClipRow>(
              find.widgetWithText(NotebookAudioClipRow, 'lecture'),
            )
            .checked,
        isTrue,
      );
      expect(find.text('No images added yet'), findsNothing);
      expect(find.text('1 added'), findsOneWidget);
    },
  );

  testWidgets('insufficient model output stays on the picker and is not saved', (
    tester,
  ) async {
    final client = Client();
    var saved = false;
    await mount(tester, Batch(), client, (_) async => saved = true);
    final generate = find.byKey(const ValueKey('study_notes_generate'));
    await tester.tap(generate);
    await tester.pump();
    client.ready.complete(
      const AiNotesResult(
        jobId: job,
        documentId: doc,
        sourceCount: 1,
        markdown:
            '# Backup\n\nThere is not enough source content to explain this topic.',
      ),
    );
    await tester.pumpAndSettle();
    expect(saved, isFalse);
    expect(
      find.widgetWithText(AlertDialog, 'More detail needed'),
      findsOneWidget,
    );
    await tester.tap(find.text('Back to sources'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.widget<FilledButton>(generate).onPressed, isNull);
  });

  testWidgets(
    'mixed sources keep their queue positions through edits, submission and saving',
    (tester) async {
      final client = Client();
      AiNotesResult? saved;
      final picks = [
        ['slide-a'],
        ['slide-b', 'slide-c'],
      ];
      const picker = MethodChannel('plugins.flutter.io/image_picker');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(picker, (call) async {
        expect(call.method, 'pickMultiImage');
        return picks.removeAt(0);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
      await mount(
        tester,
        _GalleryBatch(),
        client,
        (result) async => saved = result,
        audioStore: _Clips(),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('discussion'));
      await tap(find.text('Gallery'));
      await tap(find.text('lecture'));
      await tap(find.text('Gallery'));
      Finder photo(String path) => find.byKey(ValueKey('study_image_$path'));
      Finder audio(String name) =>
          find.widgetWithText(NotebookAudioClipRow, name);
      void badge(Finder item, int number) => expect(
        find.descendant(of: item, matching: find.text('$number')),
        findsOneWidget,
      );
      badge(audio('discussion'), 1);
      badge(photo('slide-a'), 2);
      badge(audio('lecture'), 3);
      badge(photo('slide-b'), 4);
      badge(photo('slide-c'), 5);
      expect(find.text('Source order'), findsNothing);
      expect(find.byTooltip('Reorder image 2'), findsNothing);
      await tap(photo('slide-c'));
      expect(photo('slide-c'), findsOneWidget);
      await tap(photo('slide-a'));
      await tap(photo('slide-a'));
      await tap(find.text('discussion'));
      await tap(find.text('discussion'));
      badge(audio('lecture'), 1);
      badge(photo('slide-b'), 2);
      badge(photo('slide-a'), 3);
      badge(audio('discussion'), 4);
      expect(find.text('2 images · 2 recordings'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study_notes_generate')));
      await tester.pump();
      client.ready.complete(result);
      await tester.pumpAndSettle();
      expect(client.submitted, [
        'lecture transcript',
        'Text from slide-b',
        'Text from slide-a',
        'discussion transcript',
      ]);
      expect(saved!.sources.map((source) => source.text), client.submitted);
    },
  );

  for (final includeImage in [true, false]) {
    testWidgets(
      'generates one summary for multiple recordings, with image=$includeImage',
      (tester) async {
        final batch = Batch();
        if (!includeImage) batch.paths.clear();
        final client = Client();
        AiNotesResult? saved;
        await mount(
          tester,
          batch,
          client,
          (notes) async => saved = notes,
          audioStore: _Clips(),
        );
        expect(find.text('pending'), findsOneWidget);
        for (final id in ['lecture', 'discussion']) {
          await tester.ensureVisible(find.text(id));
          await tester.tap(find.text(id));
          await tester.pump();
        }
        await tester.tap(find.byKey(const ValueKey('study_notes_generate')));
        await tester.pump();
        client.ready.complete(result);
        await tester.pumpAndSettle();
        expect(client.submitted, [
          if (includeImage) contains('Software security'),
          'lecture transcript',
          'discussion transcript',
        ]);
        expect(batch.reads, includeImage ? 1 : 0);
        expect(saved!.sources.map((s) => s.kind), [
          if (includeImage) 'gallery',
          'audio',
          'audio',
        ]);
        expect(saved!.sourceCount, includeImage ? 3 : 2);
      },
    );
  }

  testWidgets('AI camera adds only an accepted crop to the image batch', (
    tester,
  ) async {
    final source = File('test/fixtures/ocr_input.png').absolute;
    final temporary = Directory.systemTemp.createTempSync('jm-ai-camera-');
    addTearDown(() => temporary.deleteSync(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    const picker = MethodChannel('plugins.flutter.io/image_picker');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(permissions, (call) async {
      expect(call.method, 'requestPermissions');
      return {for (final permission in call.arguments as List) permission: 1};
    });
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pickImage');
      return source.path;
    });
    messenger.setMockMethodCallHandler(paths, (_) async => temporary.path);
    addTearDown(() {
      for (final channel in [permissions, picker, paths]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });

    final batch = AiImageBatch();
    await mount(tester, batch, Client(), (_) async {});
    bool hasCropTemporary() =>
        temporary.listSync().any((entry) => entry.path.contains('jm-ocr-'));

    Future<void> openCrop() async {
      await tester.ensureVisible(find.text('Camera'));
      await tester.tap(find.text('Camera'));
      await pumpWithIo(tester);
      expect(find.text('Add photo'), findsOneWidget);
    }

    await openCrop();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard photo'));
    await tester.pumpAndSettle();
    expect(batch.paths, isEmpty);

    await openCrop();
    await tester.drag(
      find.byKey(const ValueKey('ocr_corner_0')),
      const Offset(40, 35),
    );
    await tester.tap(find.text('Add photo'));
    await pumpWithIo(tester);
    for (
      var i = 0;
      i < 100 && (batch.paths.isEmpty || hasCropTemporary());
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(batch.paths, hasLength(1));
    expect(hasCropTemporary(), isFalse);
    await tester.runAsync(() async {
      final original = await decodeOcrFile(source.path);
      final cropped = await decodeOcrFile(batch.paths.single);
      try {
        expect(cropped.width, lessThan(original.width));
        expect(cropped.height, lessThan(original.height));
        expect(batch.captureSources(['text']).single.kind, 'camera');
      } finally {
        original.dispose();
        cropped.dispose();
      }
    });
    await pumpWithIo(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpWithIo(tester);
  });

  testWidgets('automatic OCR to save uses no review step on small screens', (
    tester,
  ) async {
    final batch = Batch();
    final client = Client();
    var saves = 0;
    await mount(tester, batch, client, (_) async {
      saves++;
    }, brightness: Brightness.light);
    await tester.tap(find.text('Create study notes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(batch.reads, 1);
    await tester.pump(const Duration(milliseconds: 300));
    client.ready.complete(result);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('ai_notes_selection')), findsNothing);
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(find.text('Open'), findsOneWidget);
    expect(batch.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'result waits for cancellation decision and cannot save after discard',
    (tester) async {
      final batch = Batch();
      final client = Client();
      var saves = 0;
      await mount(tester, batch, client, (_) async {
        saves++;
      });
      await tester.tap(find.text('Create study notes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.byTooltip('Back'));
      await tester.pump(const Duration(milliseconds: 300));
      client.ready.complete(result);
      await tester.pump();
      expect(saves, 0);
      await tester.tap(find.text('Discard request'));
      await tester.pumpAndSettle();
      expect(saves, 0);
      expect(client.closed, isTrue);
      expect(batch.disposed, isTrue);
      expect(find.text('Open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'keeping the request resumes a result waiting behind the cancel dialog',
    (tester) async {
      final batch = Batch();
      final client = Client();
      var saves = 0;
      await mount(tester, batch, client, (_) async {
        saves++;
      });
      await tester.tap(find.text('Create study notes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.byTooltip('Back'));
      await tester.pump(const Duration(milliseconds: 300));
      client.ready.complete(result);
      await tester.pump();
      expect(saves, 0);
      await tester.tap(find.text('Keep working'));
      await tester.pumpAndSettle();
      expect(saves, 1);
      expect(find.text('Open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
