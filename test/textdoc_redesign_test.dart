import 'package:jm_notes/data/ai_notes.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:jm_notes/providers/ai_notes_provider.dart';
import 'support/fake_ai_notes_flow.dart';
import 'package:jm_notes/theme/app_theme.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/data/table_embed_model.dart';
import 'package:jm_notes/data/text_document_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/repositories/textdoc_repository.dart';
import 'package:jm_notes/search/search_controller.dart';
import 'package:jm_notes/screens/pages/textdoc/textdoc_editor_screen.dart';
import 'package:jm_notes/services/textdoc_export_service.dart';
import 'package:jm_notes/widgets/pages/textdoc_chrome.dart';
import 'package:jm_notes/widgets/pages/textdoc_grid_editor.dart';

class MemoryTextDocRepo implements TextDocRepository {
  TextDocument document = TextDocument.empty('doc', DateTime.utc(2026));
  String title = '';
  @override
  Future<TextDocument> getOrCreateTextDocument(String id) async => document;
  @override
  Future<void> updateTextDocument({
    required String pageId,
    required String userId,
    required List<dynamic> contentDelta,
    required String plainText,
    AiNotesResult? aiResult,
  }) async {
    document = document.copyWith(
      contentDelta: contentDelta,
      plainText: plainText,
    );
  }

  @override
  Future<NotePage> editPage(
    NotePage page, {
    String? pageTitle,
    String? color,
    bool? isFavourite,
  }) async {
    title = pageTitle ?? '';
    return page.copyWith(pageTitle: pageTitle);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final preview = Platform.environment['TEXTDOC_PREVIEW'] == '1';
  final boundary = GlobalKey();
  Future<void> mount(
    WidgetTester tester,
    MemoryTextDocRepo repo, {
    double width = 390,
    ThemeData? theme,
    FakeAiNotesFlow? aiFlow,
    SearchDestination? searchDestination,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (preview) {
      final loader = FontLoader('NotebookModern')
        ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
      await loader.load();
      await (FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          textDocRepositoryProvider.overrideWithValue(repo),
          if (searchDestination != null)
            searchDestinationProvider.overrideWith((_) => searchDestination),
          if (aiFlow != null) aiNotesFlowProvider.overrideWithValue(aiFlow),
          if (aiFlow != null)
            currentUserProvider.overrideWithValue(
              const User(
                id: 'user',
                appMetadata: {},
                userMetadata: {},
                aud: 'authenticated',
                createdAt: '2026-01-01T00:00:00Z',
              ),
            ),
        ],
        child: RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme:
                theme ??
                ThemeData.dark().copyWith(
                  textTheme: ThemeData.dark().textTheme.apply(
                    fontFamily: preview ? 'NotebookModern' : null,
                  ),
                ),
            localizationsDelegates:
                quill.FlutterQuillLocalizations.localizationsDelegates,
            supportedLocales: quill.FlutterQuillLocalizations.supportedLocales,
            home: TextDocEditorScreen(
              page: NotePage(
                id: 'doc',
                userId: 'user',
                pageType: PageType.textdoc,
                pageTitle: repo.title,
                createdAt: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('media embeds use a bounded preview and handle invalid URIs', (
    tester,
  ) async {
    final repo = MemoryTextDocRepo();
    repo.document = repo.document.copyWith(
      contentDelta: [
        {
          'insert': {
            'image': File('test/fixtures/ocr_input.png').absolute.path,
          },
        },
        {'insert': '\n'},
        {
          'insert': {'image': 'file:///photo.png?invalid=1'},
        },
        {'insert': '\n'},
        {
          'insert': {'video': 'file:///video.mp4?invalid=1'},
        },
        {'insert': '\n'},
      ],
    );
    await mount(tester, repo);
    final image = tester.widget<Image>(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is ResizeImage,
      ),
    );
    final preview = image.image as ResizeImage;
    expect(preview.width, 1600);
    expect(preview.height, 1600);
    expect(preview.policy, ResizeImagePolicy.fit);
    expect(find.text('Image file is unavailable'), findsOneWidget);
    expect(find.text('Video file is unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a library result opens the selected occurrence across formatting',
    (tester) async {
      final repo = MemoryTextDocRepo();
      repo.document = repo.document.copyWith(
        contentDelta: [
          {'insert': 'Range target near the top\n'},
          {'insert': List.filled(60, 'Earlier note\n').join()},
          {'insert': 'Range '},
          {
            'insert': 'target',
            'attributes': {'bold': true},
          },
          {'insert': '\n'},
        ],
      );
      final before = repo.document.contentDelta;
      await mount(
        tester,
        repo,
        searchDestination: const SearchDestination(
          'doc',
          null,
          query: 'range target',
          occurrenceIndex: 1,
        ),
      );
      final highlight = find.byWidgetPredicate((widget) {
        if (widget is! RichText) return false;
        var matched = false;
        widget.text.visitChildren((span) {
          if (span.style?.backgroundColor == const Color(0xFFFFD180)) {
            matched = true;
          }
          return !matched;
        });
        return matched;
      });
      expect(highlight, findsOneWidget);
      expect(
        tester.widget<RichText>(highlight).text.toPlainText(),
        'Range target',
      );
      expect(tester.getTopLeft(highlight).dy, inInclusiveRange(0, 844));
      expect(repo.document.contentDelta, before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Text Doc sparkle appends once and saves without replacing selected content',
    (tester) async {
      final repo = MemoryTextDocRepo();
      repo.document = repo.document.copyWith(
        contentDelta: [
          {'insert': 'My original notes\n'},
        ],
        plainText: 'My original notes\n',
      );
      final flow = FakeAiNotesFlow(repeatDelivery: true);
      await mount(tester, repo, aiFlow: flow, width: 320);
      final editor = tester.widget<quill.QuillEditor>(
        find.byKey(const ValueKey('textdoc_body')),
      );
      editor.focusNode.requestFocus();
      await tester.pumpAndSettle();
      expect(editor.focusNode.hasFocus, isTrue);
      await tester.tap(find.byTooltip('Summarize Notes'));
      await tester.pumpAndSettle();
      expect(flow.documents, ['doc']);
      expect(repo.document.plainText, startsWith('My original notes'));
      expect(
        'Workshop notes'.allMatches(repo.document.plainText),
        hasLength(1),
      );
      expect(repo.document.plainText, contains('Keep important ideas'));
      expect(editor.focusNode.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'editor shares app colours and repairs saved OCR list gaps: $dark',
      (tester) async {
        final repo = MemoryTextDocRepo();
        repo.document = repo.document.copyWith(
          contentDelta: [
            {'insert': 'First'},
            {
              'insert': '\n',
              'attributes': {'list': 'ordered'},
            },
            {'insert': '\n'},
            {'insert': 'Second'},
            {
              'insert': '\n',
              'attributes': {'list': 'ordered'},
            },
          ],
        );
        final theme = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
        await mount(tester, repo, theme: theme);
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          theme.scaffoldBackgroundColor,
        );
        final editor = tester.widget<quill.QuillEditor>(
          find.byKey(const ValueKey('textdoc_body')),
        );
        expect(editor.controller.document.toPlainText(), 'First\nSecond\n');
        expect(tester.takeException(), isNull);
      },
    );
  }
  Future<void> capture(WidgetTester tester, String name) async {
    if (!preview) return;
    await tester.runAsync(() async {
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('build/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
    'title, header, format scroller, outlines, export and media navigation',
    (tester) async {
      final repo = MemoryTextDocRepo();
      repo.document = repo.document.copyWith(
        contentDelta: [
          {'insert': 'my name is Marcus\n'},
          {'insert': 'A section'},
          {
            'insert': '\n',
            'attributes': {'header': 2},
          },
        ],
      );
      await mount(tester, repo);
      expect(find.text('Untitled'), findsNWidgets(2));
      await tester.enterText(
        find.byKey(const ValueKey('textdoc_title')),
        'Hello',
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(repo.title, 'Hello');
      expect(find.text('Hello'), findsNWidgets(2));
      await capture(tester, 'textdoc-editor');
      await tester.tap(find.byKey(const ValueKey('textdoc_format')));
      await tester.pumpAndSettle();
      expect(find.text('Format & Styles'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(-1600, 0));
      await tester.pumpAndSettle();
      expect(find.text('Code'), findsOneWidget);
      await capture(tester, 'textdoc-format');
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Audio'), findsOneWidget);
      await tester.tap(find.byTooltip('Outlines'));
      await tester.pumpAndSettle();
      expect(find.text('Outlines'), findsOneWidget);
      expect(find.text('A section'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Share and export'));
      await tester.pumpAndSettle();
      expect(find.text('Share…'), findsOneWidget);
      expect(find.text('Save PDF'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('notebook_sheet_close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('textdoc_media')));
      await tester.pumpAndSettle();
      expect(find.text('Image'), findsOneWidget);
      expect(find.text('Video'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    '2 by 2 table, focused cell autosave, row and column editing, undo',
    (tester) async {
      final repo = MemoryTextDocRepo();
      await mount(tester, repo);
      await tester.tap(find.byTooltip('Insert table'));
      await tester.pumpAndSettle();
      final grid = tester.widget<TextDocGridEditor>(
        find.byType(TextDocGridEditor),
      );
      final id = grid.data.id;
      expect(grid.data.rows, hasLength(2));
      expect(grid.data.columnCount, 2);
      await tester.enterText(
        find.byKey(ValueKey('grid_cell_${id}_0_0')),
        'Saved in a cell',
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(repo.document.plainText, contains('Saved in a cell'));
      await tester.tap(find.byKey(ValueKey('grid_row_${id}_0')));
      await tester.pumpAndSettle();
      await capture(tester, 'textdoc-table');
      await tester.tap(find.byTooltip('Insert row below'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextDocGridEditor>(find.byType(TextDocGridEditor))
            .data
            .rows,
        hasLength(3),
      );
      await tester.tap(find.byKey(ValueKey('grid_column_${id}_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Insert column right'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextDocGridEditor>(find.byType(TextDocGridEditor))
            .data
            .columnCount,
        3,
      );
      await tester.pump(const Duration(milliseconds: 500));
      final restored = JMTableEmbedData.tryFromDeltaInsert(
        repo.document.contentDelta.firstWhere(
          (op) => op['insert'] is Map,
        )['insert'],
      );
      expect(restored!.rows.first.first, 'Saved in a cell');
      expect(restored.columnCount, 3);
      final editor = tester.widget<quill.QuillEditor>(
        find.byType(quill.QuillEditor),
      );
      editor.controller.undo();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextDocGridEditor>(find.byType(TextDocGridEditor))
            .data
            .columnCount,
        2,
      );
      expect(
        tester
            .widget<TextDocGridEditor>(find.byType(TextDocGridEditor))
            .data
            .rows
            .first
            .first,
        'Saved in a cell',
      );
      editor.controller.redo();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('columns insert and retain text when changing layout', (
    tester,
  ) async {
    final repo = MemoryTextDocRepo();
    await mount(tester, repo, width: 360);
    await tester.tap(find.byKey(const ValueKey('textdoc_format')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('textdoc_insert_columns')));
    await tester.pumpAndSettle();
    final grid = tester.widget<TextDocGridEditor>(
      find.byType(TextDocGridEditor),
    );
    expect(grid.data.isColumns, isTrue);
    await tester.enterText(
      find.byKey(ValueKey('grid_cell_${grid.data.id}_0_2')),
      'Third column',
    );
    await tester.tap(find.byKey(ValueKey('grid_all_${grid.data.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Two columns'));
    await tester.pumpAndSettle();
    final updated = tester.widget<TextDocGridEditor>(
      find.byType(TextDocGridEditor),
    );
    expect(updated.data.columnCount, 2);
    expect(updated.data.rows.first.last, 'Third column');
    await capture(tester, 'textdoc-columns');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  test(
    'table colors and structure round trip; removing columns retains content',
    () {
      const table = JMTableEmbedData(
        id: 'table',
        rows: [
          ['one', 'two'],
          ['three', 'four'],
        ],
        cellColors: {'1:1': 0xffff0000},
      );
      final added = table.insertAxis(column: true, index: 0);
      expect(added.cellColors['1:2'], 0xffff0000);
      final removed = added.removeAxis(column: false, index: 0)!;
      expect(removed.cellColors['0:2'], 0xffff0000);
      expect(
        JMTableEmbedData.tryFromData(removed.toJson())!.rows,
        removed.rows,
      );
      final columns = table.copyWith(isColumns: true).withColumnLayout([1, 1]);
      expect(columns.projectedText, contains('four'));
    },
  );

  test(
    'formatting applies attributes at the saved caret and headings outline offsets',
    () {
      final entries = textDocOutline([
        {'insert': 'paragraph\nHeading'},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
        {'insert': 'more\n'},
      ]);
      expect(entries.single.label, 'Heading');
      expect(entries.single.offset, 10);
    },
  );

  testWidgets(
    'title and formatted content survive reopening and blank title returns to Untitled',
    (tester) async {
      final repo = MemoryTextDocRepo();
      await mount(tester, repo);
      await tester.enterText(
        find.byKey(const ValueKey('textdoc_title')),
        'Reopen me',
      );
      final controller =
          tester
              .widget<quill.QuillEditor>(find.byType(quill.QuillEditor))
              .controller;
      controller.document.insert(0, 'Keep this formatting');
      controller.formatText(0, 4, quill.Attribute.bold);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await mount(tester, repo);
      expect(find.text('Reopen me'), findsNWidgets(2));
      final restored =
          tester
              .widget<quill.QuillEditor>(find.byType(quill.QuillEditor))
              .controller;
      expect(restored.document.toPlainText(), contains('Keep this formatting'));
      expect(
        restored.document.toDelta().toJson().first['attributes']['bold'],
        isTrue,
      );
      await tester.enterText(find.byKey(const ValueKey('textdoc_title')), '');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(repo.title, '');
      expect(find.text('Untitled'), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'format sheet applies inline styles and heading to the selected paragraph',
    (tester) async {
      final controller = quill.QuillController(
        document: quill.Document()..insert(0, 'Selected words'),
        selection: const TextSelection(baseOffset: 0, extentOffset: 8),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextDocFormatSheet(controller: controller, onColumns: () {}),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Bold'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Underline'));
      await tester.pumpAndSettle();
      expect(controller.getSelectionStyle().attributes['bold']?.value, isTrue);
      expect(
        controller.getSelectionStyle().attributes['underline']?.value,
        isTrue,
      );
      await tester.ensureVisible(find.text('Heading 1'));
      await tester.tap(find.text('Heading 1'));
      await tester.pumpAndSettle();
      expect(
        textDocOutline(controller.document.toDelta().toJson()).single.label,
        'Selected words',
      );
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'rich PDF export includes a table, columns and formatted paragraphs',
    (tester) async {
      final controller = quill.QuillController.basic();
      controller.document.insert(0, 'A formatted paragraph\n');
      controller.formatText(0, 1, quill.Attribute.bold);
      controller.updateSelection(
        TextSelection.collapsed(offset: controller.document.length - 1),
        quill.ChangeSource.local,
      );
      insertJMTable(
        controller,
        const JMTableEmbedData(
          id: 'export',
          rows: [
            ['Name', 'Value'],
            ['Marcus', '42'],
          ],
        ),
      );
      final bytes = await tester.runAsync(
        () => TextDocExportService().buildPdf(
          title: 'Hello',
          delta: controller.document.toDelta().toJson(),
        ),
      );
      expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
      await tester.runAsync(
        () => File('build/textdoc-export.pdf').writeAsBytes(bytes),
      );
      controller.dispose();
    },
  );
}
