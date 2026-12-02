import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jm_notes/data/page_model.dart';
import 'package:jm_notes/router/library_fade_page.dart';
import 'package:jm_notes/widgets/pages/document_workspace.dart';
import 'package:jm_notes/widgets/pages/glasses_recording_host.dart';

NotePage document(String id, String type) => NotePage(
  id: id,
  userId: 'user',
  pageType: type,
  pageTitle: id,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

class _Editor extends StatefulWidget {
  const _Editor(this.page, this.saved, this.fail);
  final NotePage page;
  final Map<String, String> saved;
  final bool Function() fail;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final controller = TextEditingController();
  int counter = 0;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    DocumentWorkspaceScope.maybeOf(context)!.register(widget.page.id, () async {
      if (widget.fail()) return false;
      widget.saved[widget.page.id] = controller.text;
      return true;
    });
    return Scaffold(
      body: Column(
        children: [
          DocumentHeader(
            pageId: widget.page.id,
            title: widget.page.displayTitle,
            onHome: () {},
          ),
          Text('Editor ${widget.page.id}'),
          TextButton(
            onPressed:
                () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder:
                        (_) => Scaffold(
                          appBar: AppBar(title: const Text('Crop preview')),
                          body: const Text('Adjust region'),
                        ),
                  ),
                ),
            child: const Text('Open crop preview'),
          ),
          TextField(
            key: ValueKey('input_${widget.page.id}'),
            controller: controller,
          ),
          TextButton(
            onPressed: () => setState(() => counter++),
            child: Text('Count $counter'),
          ),
        ],
      ),
    );
  }
}

void main() {
  late GoRouter router;
  late Map<String, NotePage> records;
  late Map<String, String> saved;
  bool fail = false;
  Future<void> mount(
    WidgetTester tester, {
    bool reducedMotion = false,
    Completer<NotePage?>? pendingPage,
    Future<NotePage?> Function(String)? resolve,
  }) async {
    records = {
      'Notebook': document('Notebook', PageType.notebook),
      'QuickNote': document('QuickNote', PageType.quicknote),
      'TextDoc': document('TextDoc', PageType.textdoc),
      'Fourth': document('Fourth', PageType.notebook),
    };
    saved = {};
    fail = false;
    Page<void> libraryPage() => LibraryFadePage(
      key: const ValueKey('library'),
      reduceMotion: reducedMotion,
      child: Scaffold(
        body: Column(
          children: [
            const Text('Library'),
            for (final id in records.keys)
              TextButton(
                onPressed: () => router.go('/doc/$id'),
                child: Text('Open $id'),
              ),
          ],
        ),
      ),
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    router = GoRouter(
      initialLocation: '/home',
      routes: [
        ShellRoute(
          builder:
              (context, state, child) => DocumentWorkspace(
                userId: 'user',
                pageId: state.pathParameters['id'],
                resolvePage:
                    resolve ??
                    (id) async =>
                        pendingPage != null && id == 'Notebook'
                            ? await pendingPage.future
                            : records[id],
                editorBuilder: (page) => _Editor(page, saved, () => fail),
                onHome: () => context.go('/home'),
                onOpen: (page) => context.go('/doc/${page.id}'),
                child: child,
              ),
          routes: [
            GoRoute(
              path: '/folder',
              pageBuilder:
                  (_, state) => CustomTransitionPage<void>(
                    key: state.pageKey,
                    child: const Scaffold(body: Text('Folder')),
                    transitionsBuilder:
                        (_, animation, _, child) =>
                            FadeTransition(opacity: animation, child: child),
                  ),
            ),
            GoRoute(
              path: '/search',
              builder: (_, _) => const Scaffold(body: Text('Search')),
            ),
            ShellRoute(
              pageBuilder:
                  (_, state, child) => NoTransitionPage<void>(
                    key: state.pageKey,
                    child: Scaffold(
                      body: child,
                      bottomNavigationBar: const SizedBox(
                        height: 48,
                        child: Text('Documents navigation'),
                      ),
                    ),
                  ),
              routes: [
                GoRoute(
                  path: '/home',
                  pageBuilder: (_, state) => libraryPage(),
                ),
                GoRoute(
                  path: '/doc/:id',
                  pageBuilder: (_, state) => libraryPage(),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reducedMotion),
              child: child!,
            ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String id) async {
    await tester.tap(find.text('Open $id'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<GlassesRecordingHost>(find.byType(GlassesRecordingHost))
          .page
          ?.id,
      id,
    );
  }

  Future<void> home(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('editor_back')));
    await tester.pumpAndSettle();
    expect(find.text('Library'), findsOneWidget);
    expect(
      tester
          .widget<GlassesRecordingHost>(find.byType(GlassesRecordingHost))
          .page,
      isNull,
    );
    // A route may exist in the tree while its Navigator transition is stuck
    // transparent. Hit testing verifies that the actual library is visible.
    expect(
      find.text('Open ${records.keys.first}').hitTestable(),
      findsOneWidget,
    );
  }

  testWidgets(
    'Home retains editors; four mixed tabs scroll and preserve state',
    (tester) async {
      await mount(tester);
      await open(tester, 'TextDoc');
      await tester.enterText(
        find.byKey(const ValueKey('input_TextDoc')),
        'Unsaved idea',
      );
      await tester.tap(find.text('Count 0'));
      await home(tester);
      expect(saved['TextDoc'], 'Unsaved idea');
      for (final id in ['Notebook', 'QuickNote', 'Fourth']) {
        await open(tester, id);
        if (id != 'Fourth') await home(tester);
      }
      final state = tester.state<DocumentWorkspaceState>(
        find.byType(DocumentWorkspace),
      );
      expect(state.pages.length, 4);
      await tester.drag(
        find.byKey(const ValueKey('document_tabs')),
        const Offset(650, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('document_tab_TextDoc')));
      await tester.pumpAndSettle();
      expect(find.text('Editor TextDoc'), findsOneWidget);
      expect(find.text('Count 1'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('input_TextDoc')))
            .controller!
            .text,
        'Unsaved idea',
      );
      expect(state.pages.length, 4);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed saves block Home, tab switching and closing without losing edits',
    (tester) async {
      await mount(tester);
      await open(tester, 'Notebook');
      await home(tester);
      await open(tester, 'TextDoc');
      await tester.enterText(
        find.byKey(const ValueKey('input_TextDoc')),
        'Keep this',
      );
      fail = true;
      await tester.tap(find.byKey(const ValueKey('editor_back')));
      await tester.pumpAndSettle();
      expect(find.text('Editor TextDoc'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('document_tab_Notebook')));
      await tester.pumpAndSettle();
      expect(find.text('Editor TextDoc'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('close_document_TextDoc')));
      await tester.pumpAndSettle();
      expect(find.text('Editor TextDoc'), findsOneWidget);
      fail = false;
      await tester.tap(find.byKey(const ValueKey('close_document_TextDoc')));
      await tester.pumpAndSettle();
      expect(saved['TextDoc'], 'Keep this');
      expect(find.text('Editor Notebook'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('close_document_Notebook')));
      await tester.pumpAndSettle();
      expect(find.text('Library'), findsOneWidget);
    },
  );

  testWidgets(
    'system Back saves and returns Home; reopening does not duplicate a tab',
    (tester) async {
      await mount(tester);
      await open(tester, 'QuickNote');
      await tester.enterText(
        find.byKey(const ValueKey('input_QuickNote')),
        'Quick thought',
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Library'), findsOneWidget);
      expect(saved['QuickNote'], 'Quick thought');
      await open(tester, 'QuickNote');
      final state = tester.state<DocumentWorkspaceState>(
        find.byType(DocumentWorkspace),
      );
      expect(state.pages.length, 1);
      expect(find.text('Quick thought'), findsOneWidget);
    },
  );

  testWidgets(
    'system Back dismisses a pushed crop without leaving or saving the editor',
    (tester) async {
      await mount(tester);
      await open(tester, 'TextDoc');
      await tester.enterText(
        find.byKey(const ValueKey('input_TextDoc')),
        'Keep editing',
      );
      await tester.tap(find.text('Open crop preview'));
      await tester.pumpAndSettle();
      expect(find.text('Crop preview'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Crop preview'), findsNothing);
      expect(find.text('Editor TextDoc'), findsOneWidget);
      expect(saved, isEmpty);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('input_TextDoc')))
            .controller!
            .text,
        'Keep editing',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('removed and foreign documents cannot remain in open tabs', (
    tester,
  ) async {
    await mount(tester);
    await open(tester, 'Notebook');
    records.remove('Notebook');
    await home(tester);
    final state = tester.state<DocumentWorkspaceState>(
      find.byType(DocumentWorkspace),
    );
    expect(state.pages, isEmpty);
    records['Foreign'] = NotePage(
      id: 'Foreign',
      userId: 'another',
      pageType: PageType.textdoc,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    router.go('/doc/Foreign');
    await tester.pumpAndSettle();
    expect(find.text('Could not open this document'), findsOneWidget);
    expect(
      tester
          .widget<GlassesRecordingHost>(find.byType(GlassesRecordingHost))
          .page,
      isNull,
    );
    expect(state.pages, isEmpty);
  });

  testWidgets(
    'switching to a retained tab visibly animates while preserving its editor',
    (tester) async {
      await mount(tester);
      await open(tester, 'Notebook');
      await home(tester);
      await open(tester, 'TextDoc');
      await tester.tap(find.byKey(const ValueKey('document_tab_Notebook')));
      await tester.pump();
      await tester.pump();
      final fade = tester.widget<FadeTransition>(
        find.byKey(const ValueKey('document_fade_Notebook')),
      );
      final start = fade.opacity.value;
      await tester.pump(const Duration(milliseconds: 80));
      expect(fade.opacity.value, greaterThan(start));
      expect(fade.opacity.value, lessThan(1));
      expect(
        tester
            .widget<FadeTransition>(
              find.byKey(const ValueKey('document_fade_TextDoc')),
            )
            .opacity
            .value,
        1,
      );
      expect(find.text('Saved on device'), findsNothing);
      final notebookPane = find.byKey(const ValueKey('document_pane_Notebook'));
      final stack = tester.widget<Stack>(
        find.ancestor(of: notebookPane, matching: find.byType(Stack)).first,
      );
      expect(
        stack.children.where((child) => child.key != null).last.key,
        const ValueKey('document_pane_Notebook'),
      );
      await tester.pumpAndSettle();
      expect(fade.opacity.value, 1);
      expect(find.text('Editor Notebook'), findsOneWidget);
    },
  );

  testWidgets(
    'closing the active tab covers Home while its neighbour resolves',
    (tester) async {
      Completer<NotePage?>? pending;
      await mount(
        tester,
        resolve:
            (id) async =>
                id == 'Notebook' && pending != null
                    ? await pending.future
                    : records[id],
      );
      await open(tester, 'Notebook');
      await home(tester);
      await open(tester, 'TextDoc');
      pending = Completer<NotePage?>();
      await tester.tap(find.byKey(const ValueKey('close_document_TextDoc')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      double opacity(String id) =>
          tester
              .widget<FadeTransition>(find.byKey(ValueKey('document_fade_$id')))
              .opacity
              .value;
      expect(opacity('TextDoc'), 1);
      expect(opacity('Notebook'), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(opacity('Notebook'), 1);
      expect(find.text('Editor TextDoc'), findsNothing);
      pending.complete(records['Notebook']);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('all document types fade in and out without moving the editor', (
    tester,
  ) async {
    await mount(tester);
    for (final id in ['Notebook', 'QuickNote', 'TextDoc']) {
      await tester.tap(find.text('Open $id'));
      await tester.pump();
      await tester.pump();
      final fadeFinder = find.byKey(ValueKey('document_fade_$id'));
      final fade = tester.widget<FadeTransition>(fadeFinder);
      final origin = tester.getTopLeft(find.text('Editor $id'));
      await tester.pump(const Duration(milliseconds: 80));
      expect(fade.opacity.value, inExclusiveRange(0, 1));
      expect(tester.getTopLeft(find.text('Editor $id')), origin);
      expect(fade.child, isA<RepaintBoundary>());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor_back')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(fade.opacity.value, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(find.text('Open $id').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'library remains painted during a slow open and both ends of the fade',
    (tester) async {
      final pending = Completer<NotePage?>();
      await mount(tester, pendingPage: pending);
      await tester.tap(find.text('Open Notebook'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Library'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Open Notebook').hitTestable(), findsNothing);
      pending.complete(records['Notebook']);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('Library'), findsOneWidget);
      expect(find.text('Editor Notebook'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor_back')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('Library'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Open Notebook').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pushed folder and search can open editors and return Home repeatedly',
    (tester) async {
      await mount(tester);
      for (final route in ['/folder', '/search', '/folder']) {
        unawaited(router.push<void>(route));
        await tester.pumpAndSettle();
        router.go('/doc/TextDoc');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await home(tester);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'retained tab starts fading before a delayed metadata read; titles stay aligned',
    (tester) async {
      Completer<NotePage?>? delayed;
      await mount(
        tester,
        resolve:
            (id) async =>
                id == 'Notebook' && delayed != null
                    ? await delayed.future
                    : records[id],
      );
      await open(tester, 'Notebook');
      await home(tester);
      await open(tester, 'TextDoc');
      final titleBefore = tester.getTopLeft(find.text('Notebook')).dy;
      delayed = Completer<NotePage?>();
      await tester.tap(find.byKey(const ValueKey('document_tab_Notebook')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final fade = tester.widget<FadeTransition>(
        find.byKey(const ValueKey('document_fade_Notebook')),
      );
      expect(fade.opacity.value, inExclusiveRange(0, 1));
      expect(find.text('Editor Notebook'), findsOneWidget);
      expect(saved.containsKey('TextDoc'), isTrue);
      final surface = tester.widget<Container>(
        find.byKey(const ValueKey('document_tab_surface_Notebook')).last,
      );
      expect(surface.clipBehavior, Clip.antiAlias);
      expect(
        (surface.decoration! as BoxDecoration).borderRadius,
        documentTabRadius,
      );
      delayed.complete(records['Notebook']);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Notebook')).dy, titleBefore);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pressed tabs fill their rounded surface and close remains separate',
    (tester) async {
      await mount(tester);
      await open(tester, 'Notebook');
      await home(tester);
      await open(tester, 'TextDoc');
      final tab = find.byKey(const ValueKey('document_tab_Notebook'));
      final surface = find.byKey(
        const ValueKey('document_tab_surface_Notebook'),
      );
      expect(tester.getRect(tab), tester.getRect(surface));
      expect(tester.widget<InkWell>(tab).borderRadius, documentTabRadius);
      final state = tester.state<DocumentWorkspaceState>(
        find.byType(DocumentWorkspace),
      );
      // Hold in the upper part of the tab, outside the previous text-only target.
      final press = await tester.startGesture(
        tester.getTopLeft(tab) + const Offset(12, 3),
      );
      await tester.pump(const Duration(milliseconds: 650));
      expect(state.activeId, 'TextDoc');
      expect(tester.takeException(), isNull);
      await press.up();
      await tester.pumpAndSettle();
      expect(state.activeId, 'Notebook');
      await tester.tap(find.byKey(const ValueKey('close_document_Notebook')));
      await tester.pumpAndSettle();
      expect(state.activeId, 'TextDoc');
      expect(state.pages.map((page) => page.id), ['TextDoc']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reduced motion removes workspace animation durations', (
    tester,
  ) async {
    await mount(tester, reducedMotion: true);
    await open(tester, 'Notebook');
    expect(
      tester
          .widget<FadeTransition>(
            find.byKey(const ValueKey('document_fade_Notebook')),
          )
          .opacity
          .value,
      1,
    );
    expect(find.text('Saved on device'), findsNothing);
  });
}
