import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jm_notes/router/library_fade_page.dart';
import 'package:jm_notes/screens/home/home_shell.dart';

void main() {
  for (final reducedMotion in [false, true]) {
    testWidgets(
      'all bottom tabs fade in both directions; reduced motion=$reducedMotion',
      (tester) async {
        const tabs = {
          'home': 'Documents',
          'favourites': 'Favourites',
          'settings': 'Settings',
        };
        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            ShellRoute(
              pageBuilder:
                  (_, state, child) => NoTransitionPage<void>(
                    key: state.pageKey,
                    child: HomeShell(child: child),
                  ),
              routes: [
                for (final tab in tabs.keys)
                  GoRoute(
                    path: '/$tab',
                    pageBuilder:
                        (_, state) => LibraryFadePage(
                          key: state.pageKey,
                          reduceMotion: reducedMotion,
                          child: Center(
                            child: Text('$tab content', key: ValueKey(tab)),
                          ),
                        ),
                  ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();
        final navigation = tester.getRect(find.byType(LibraryNavigationBar));
        for (final tab in [
          'favourites',
          'settings',
          'home',
          'settings',
          'favourites',
          'home',
        ]) {
          await tester.tap(find.text(tabs[tab]!));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          final fade = tester.widget<FadeTransition>(
            find
                .ancestor(
                  of: find.byKey(ValueKey(tab)),
                  matching: find.byType(FadeTransition),
                )
                .first,
          );
          expect(
            fade.opacity.value,
            reducedMotion ? 1 : inExclusiveRange(0, 1),
          );
          expect(tester.getRect(find.byType(LibraryNavigationBar)), navigation);
          await tester.pumpAndSettle();
          expect(find.byKey(ValueKey(tab)).hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
}
