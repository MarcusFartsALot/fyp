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
import 'package:jm_notes/data/structured_ocr.dart';
import 'package:jm_notes/services/ai_image_batch.dart';
import 'package:jm_notes/services/ai_notes_canvas_layout.dart';
import 'package:jm_notes/services/ai_notes_client.dart';
import 'package:jm_notes/services/ocr_image_file.dart';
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
    required void Function(int, int) onProgress,
  }) async {
    reads++;
    onProgress(1, 1);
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
  @override
  Future<void> checkConnection() async {}
  @override
  Future<AiNotesResult> summarize({
    required String documentId,
    required String title,
    required List<String> sources,
    required void Function(AiNotesProgress) onProgress,
  }) => ready.future;
  @override
  Future<void> close() async {
    closed = true;
  }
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
    final sources = await batch.recognize(
      cancelled: () => false,
      onProgress: (_, _) {},
    );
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
    final sources = await batch.recognize(
      cancelled: () => false,
      onProgress: (_, _) {},
    );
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

  test('lost POST response retries the same request ID', () async {
    final requests = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://pc.test.ts.net/'));
    dio.httpClientAdapter = Adapter((options) async {
      requests.add((options.data as Map)['request_id'] as String);
      if (requests.length == 1) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      }
      return ResponseBody.fromString(
        '{"job_id":"$job","document_id":"$doc","status":"completed","result":{"job_id":"$job","document_id":"$doc","source_count":1,"markdown":"# Checked notes"}}',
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
    Future<AiNotesResult> generate() => client.summarize(
      documentId: doc,
      title: 'Security',
      sources: ['Eight readable words from a security workshop are here'],
      onProgress: (_) {},
    );
    await expectLater(generate(), throwsA(isA<AiNotesException>()));
    expect((await generate()).documentId, doc);
    expect(requests[0], requests[1]);
    await client.close();
  });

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
          title: 'Workshop',
          sources: ['One image of readable workshop text is given here'],
          onProgress: (_) {},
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
    await tester.ensureVisible(find.text('Create study notes'));
    await tester.pumpAndSettle();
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
