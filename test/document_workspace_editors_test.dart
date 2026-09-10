import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jm_notes/data/notebook_model.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/providers/providers.dart';
import 'package:jm_notes/repositories/notebook_repository.dart';
import 'package:jm_notes/screens/pages/notebooks/notebooks_editor_screen.dart';
import 'package:jm_notes/screens/pages/quicknote/quicknote_editor_screen.dart';
import 'package:jm_notes/screens/pages/textdoc/textdoc_editor_screen.dart';
import 'package:jm_notes/services/quicknote_canvas.dart';
import 'package:jm_notes/widgets/pages/document_workspace.dart';
import 'textdoc_redesign_test.dart' show MemoryTextDocRepo;

void main() {
  testWidgets(
    'real editors share tabs and retain TextDoc content and QuickNote tool mode',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final preview = Platform.environment['WORKSPACE_PREVIEW'] == '1';
      if (preview) {
        for (final family in ['NotebookModern', 'Roboto', 'Inter', 'Arial']) {
          await (FontLoader(family)..addFont(
            rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
          )).load();
        }
        await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      }
      final now = DateTime.utc(2026);
      NotePage page(String id, String type) => NotePage(
        id: id,
        userId: 'user',
        pageType: type,
        createdAt: now,
        updatedAt: now,
      );
      final text = page('doc', PageType.textdoc);
      final quick = page('quick', PageType.quicknote);
      final book = page('book', PageType.notebook);
      final records = [text, quick, book];
      var id = 0;
      NotebookSnapshot snapshot(NotePage p) => NotebookSnapshot(
        notebook: Notebook.empty(
          p.id,
          now,
          defaultPaperTemplate: PaperTemplate.ruledNarrow,
        ),
        pages: initialQuickNotePages(
          pageId: p.id,
          text: '',
          now: now,
          newId: () => 'page-${id++}',
        ),
      );
      final textRepo = MemoryTextDocRepo();
      final boundary = GlobalKey();
      final workspaceKey = GlobalKey<DocumentWorkspaceState>();
      late GoRouter router;
      router = GoRouter(
        initialLocation: '/home',
        routes: [
          ShellRoute(
            builder:
                (context, state, child) => DocumentWorkspace(
                  key: workspaceKey,
                  userId: 'user',
                  pageId: state.pathParameters['id'],
                  resolvePage:
                      (id) async => records
                          .firstWhere((p) => p.id == id)
                          .copyWith(
                            pageTitle: id == 'doc' ? textRepo.title : null,
                          ),
                  editorBuilder:
                      (p) => switch (p.pageType) {
                        PageType.textdoc => TextDocEditorScreen(page: text),
                        PageType.quicknote => QuickNoteEditorScreen(
                          page: quick,
                        ),
                        _ => NotebooksEditorScreen(page: book),
                      },
                  onHome: () => context.go('/home'),
                  onOpen: (p) => context.go('/doc/${p.id}'),
                  child: child,
                ),
            routes: [
              GoRoute(
                path: '/home',
                builder:
                    (context, state) => Scaffold(
                      body: Column(
                        children: [
                          for (final p in records)
                            TextButton(
                              onPressed: () => context.go('/doc/${p.id}'),
                              child: Text('Open ${p.id}'),
                            ),
                        ],
                      ),
                    ),
              ),
              GoRoute(
                path: '/doc/:id',
                builder: (_, _) => const SizedBox.shrink(),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            textDocRepositoryProvider.overrideWithValue(textRepo),
            notebookProvider(
              quick,
            ).overrideWith((_) => Stream.value(snapshot(quick))),
            notebookProvider(
              book,
            ).overrideWith((_) => Stream.value(snapshot(book))),
            notebookSyncErrorProvider.overrideWith((_) => const Stream.empty()),
          ],
          child: RepaintBoundary(
            key: boundary,
            child: MaterialApp.router(
              routerConfig: router,
              debugShowCheckedModeBanner: false,
              theme: ThemeData.light().copyWith(
                textTheme: ThemeData.light().textTheme.apply(
                  fontFamily: 'NotebookModern',
                ),
              ),
              localizationsDelegates:
                  quill.FlutterQuillLocalizations.localizationsDelegates,
              supportedLocales:
                  quill.FlutterQuillLocalizations.supportedLocales,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> capture(String name) async {
        if (!preview) return;
        await tester.runAsync(() async {
          final image = await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/$name.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await tester.tap(find.text('Open doc'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('textdoc_title')),
        'Hello tabs',
      );
      final controller =
          tester
              .widget<quill.QuillEditor>(find.byType(quill.QuillEditor))
              .controller;
      controller.replaceText(
        0,
        0,
        'My idea stays here.\n',
        const TextSelection.collapsed(offset: 19),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor_back')));
      await tester.pumpAndSettle();
      expect(textRepo.title, 'Hello tabs');
      expect(textRepo.document.plainText, contains('My idea stays here.'));
      await tester.tap(find.text('Open quick'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notebook_read_only')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor_back')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open book'));
      await tester.pumpAndSettle();
      expect(workspaceKey.currentState!.pages.length, 3);
      await capture('workspace-notebook');
      await workspaceKey.currentState!.select('quick');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notebook_annotation_toolbar')),
        findsOneWidget,
      );
      await capture('workspace-quicknote');
      await workspaceKey.currentState!.select('doc');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<quill.QuillEditor>(find.byType(quill.QuillEditor))
            .controller,
        same(controller),
      );
      expect(
        find.text('My idea stays here.', findRichText: true),
        findsWidgets,
      );
      expect(find.text('Hello tabs'), findsWidgets);
      await capture('workspace-textdoc');
      // Undo is retained in the mounted Quill controller across both editor types.
      controller.undo();
      expect(
        controller.document.toPlainText(),
        isNot(contains('My idea stays here.')),
      );
      await tester.tap(find.byKey(const ValueKey('editor_back')));
      await tester.pumpAndSettle();
      textRepo.title = 'Renamed from Home';
      await tester.tap(find.text('Open doc'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('textdoc_title')))
            .controller!
            .text,
        'Renamed from Home',
      );
      await tester.tap(find.byKey(const ValueKey('editor_back')));
      await tester.pumpAndSettle();
      expect(textRepo.title, 'Renamed from Home');
      expect(tester.takeException(), isNull);
    },
  );
}
