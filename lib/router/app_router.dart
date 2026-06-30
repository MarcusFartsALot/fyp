// lib/router/app_router.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../providers/providers.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/signup_screen.dart';
import '../screens/home/home_shell.dart';
import '../screens/notebooks/notebooks_screen.dart';
import '../screens/notebooks/notebook_detail_screen.dart';
import '../screens/notebooks/create_notebook_screen.dart';
import '../screens/pages/page_editor_screen.dart';
import '../screens/pages/capture_session_screen.dart';
import '../screens/search/search_screen.dart';
import '../screens/bookmarks/bookmarks_screen.dart';
import '../screens/settings/settings_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authStateProvider);

  return GoRouter(
    initialLocation: '/notebooks',
    redirect: (context, state) {
      final isLoggedIn = Supabase.instance.client.auth.currentUser != null;
      final isAuthRoute = state.fullPath?.startsWith('/auth') ?? false;

      if (!isLoggedIn && !isAuthRoute) {
        return '/auth/login';
      }
      if (isLoggedIn && isAuthRoute) {
        return '/notebooks';
      }
      return null;
    },
    refreshListenable: GoRouterRefreshStream(
      authState.when(
        data: (state) => Stream.value(state),
        loading: () => const Stream.empty(),
        error: (_, __) => const Stream.empty(),
      ),
    ),
    routes: [
      // Auth routes
      GoRoute(
        path: '/auth/login',
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/auth/signup',
        name: 'signup',
        builder: (context, state) => const SignUpScreen(),
      ),

      // Main shell with bottom nav
      ShellRoute(
        builder: (context, state, child) => HomeShell(child: child),
        routes: [
          GoRoute(
            path: '/notebooks',
            name: 'notebooks',
            builder: (context, state) => const NotebooksScreen(),
          ),
          GoRoute(
            path: '/search',
            name: 'search',
            builder: (context, state) => const SearchScreen(),
          ),
          GoRoute(
            path: '/bookmarks',
            name: 'bookmarks',
            builder: (context, state) => const BookmarksScreen(),
          ),
          GoRoute(
            path: '/settings',
            name: 'settings',
            builder: (context, state) => const SettingsScreen(),
          ),
        ],
      ),

      // Create notebook
      // IMPORTANT: this static route MUST be declared before
      // '/notebooks/:notebookId' below. go_router matches routes in
      // declaration order, and a dynamic segment like :notebookId will
      // happily match the literal "new" if it comes first — sending the
      // string "new" into Supabase queries that expect a UUID.
      GoRoute(
        path: '/notebooks/new',
        name: 'create-notebook',
        builder: (context, state) => const CreateNotebookScreen(),
      ),

      // Notebook detail
      GoRoute(
        path: '/notebooks/:notebookId',
        name: 'notebook-detail',
        builder: (context, state) {
          final notebookId = state.pathParameters['notebookId']!;
          final notebookName = state.uri.queryParameters['name'] ?? 'Notebook';
          final colorHex = state.uri.queryParameters['color'] ?? '#4F8EF7';
          return NotebookDetailScreen(
            notebookId: notebookId,
            notebookName: notebookName,
            notebookColorHex: colorHex,
          );
        },
      ),

      // Page editor (view/edit structured notes)
      GoRoute(
        path: '/pages/:pageId',
        name: 'page-editor',
        builder: (context, state) {
          final pageId = state.pathParameters['pageId']!;
          final title = state.uri.queryParameters['title'] ?? 'Note';
          return PageEditorScreen(pageId: pageId, pageTitle: title);
        },
      ),

      // Capture session (audio recording + image upload)
      GoRoute(
        path: '/pages/:pageId/capture',
        name: 'capture-session',
        builder: (context, state) {
          final pageId = state.pathParameters['pageId']!;
          final notebookId = state.uri.queryParameters['notebookId'] ?? '';
          return CaptureSessionScreen(
            pageId: pageId,
            notebookId: notebookId,
          );
        },
      ),
    ],
  );
});

// Adapter to make GoRouter work with Riverpod auth streams
class GoRouterRefreshStream extends ChangeNotifier {
  GoRouterRefreshStream(Stream stream) {
    stream.listen((_) => notifyListeners());
  }
}