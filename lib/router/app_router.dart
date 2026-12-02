import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'library_fade_page.dart';
import '../data/folder_model.dart';
import '../data/page_model.dart';
import '../providers/providers.dart';
import '../local/local_database.dart';
import '../widgets/pages/document_workspace.dart';
import '../widgets/pages/glasses_recording_host.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/signup_screen.dart';
import '../screens/auth/forgot_password_screen.dart';
import '../screens/auth/update_password_screen.dart';
import '../screens/auth/auth_callback_error_screen.dart';
import '../screens/auth/signup_confirmation_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/search/library_search_screen.dart';
import '../screens/home/home_shell.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/folders/folder_detail_loader.dart';
import '../screens/pages/notebooks/notebooks_editor_loader.dart';
import '../screens/pages/quicknote/quicknote_editor_loader.dart';
import '../screens/pages/textdoc/textdoc_editor_loader.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final auth = ref.read(authServiceProvider);
  Page<void> documentsPage(BuildContext context) {
    final userId = auth.auth.currentUser!.id;
    // Home and editor URLs share one live library below the retained editors.
    // A stable page key preserves its scroll position and loaded thumbnails.
    return LibraryFadePage(
      key: ValueKey('documents_library_$userId'),
      child: HomeScreen(userId: userId),
      reduceMotion: MediaQuery.disableAnimationsOf(context),
    );
  }

  final router = GoRouter(
    initialLocation: '/home',
    redirect: (context, state) {
      if (auth.callbackError != null) {
        return state.fullPath == '/auth/callback-error'
            ? null
            : '/auth/callback-error';
      }
      final isLoggedIn = auth.hasSession;
      final isAuthRoute = state.fullPath?.startsWith('/auth') ?? false;

      final isRecoveryRoute = state.fullPath == '/auth/update-password';
      if (auth.isRecovering && !isRecoveryRoute) return '/auth/update-password';
      if (isRecoveryRoute) {
        // The screen shows an expired-link message unless Auth confirmed a
        // recovery event. An ordinary logged-in session isn't a reset token.
        return null;
      }
      final isConfirmationRoute = state.fullPath == '/auth/email-confirmed';
      if (auth.signupEmailConfirmed && !isLoggedIn) {
        return isConfirmationRoute ? null : '/auth/email-confirmed';
      }
      if (isConfirmationRoute) return isLoggedIn ? '/home' : '/auth/login';

      if (!isLoggedIn && !isAuthRoute) {
        return '/auth/login';
      }
      if (isLoggedIn && isAuthRoute) {
        return '/home';
      }
      return null;
    },
    refreshListenable: auth,
    routes: [
      GoRoute(
        path: '/auth/callback-error',
        builder: (_, __) => const AuthCallbackErrorScreen(),
      ),
      GoRoute(
        path: '/auth/email-confirmed',
        builder: (_, __) => const SignupConfirmationScreen(),
      ),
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
      GoRoute(
        path: '/auth/forgot-password',
        name: 'forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/auth/update-password',
        name: 'update-password',
        builder: (context, state) => const UpdatePasswordScreen(),
      ),

      ShellRoute(
        builder: (context, state, child) {
          final userId = auth.auth.currentUser!.id;
          return GlassesRecordingHost(
            key: ValueKey(userId),
            userId: userId,
            pageId: state.pathParameters['pageId'],
            child: DocumentWorkspace(
              key: ValueKey('workspace_$userId'),
              userId: userId,
              pageId: state.pathParameters['pageId'],
              resolvePage: LocalDatabase.instance.getPageById,
              editorBuilder:
                  (page) => _pageEditorLoaderFor(
                    pageType: page.pageType,
                    pageId: page.id,
                    initialPage: page,
                  ),
              onHome: () => context.go('/home'),
              onOpen:
                  (page) => context.go(
                    '/pages/${page.pageType}/${page.id}',
                    extra: page,
                  ),
              child: child,
            ),
          );
        },
        routes: [
          GoRoute(
            path: '/search',
            name: 'search',
            builder:
                (context, state) =>
                    LibrarySearchScreen(userId: auth.auth.currentUser!.id),
          ),
          // Folder detail — pushed on top of the shell (gets its own back
          // button) rather than living inside the bottom-nav shell, since it
          // isn't a primary tab. The Folder object is handed through via
          // `extra`; folder_detail_loader falls back to a lookup if it's null.
          GoRoute(
            path: '/folders/:folderId',
            name: 'folder-detail',
            pageBuilder: (context, state) {
              final folderId = state.pathParameters['folderId']!;
              final extraFolder = state.extra as Folder?;
              return LibraryFadePage(
                key: state.pageKey,
                reduceMotion: MediaQuery.disableAnimationsOf(context),
                child: FolderDetailLoader(
                  folderId: folderId,
                  initialFolder: extraFolder,
                ),
              );
            },
          ),

          // Main shell with bottom nav
          ShellRoute(
            // The workspace owns editor fades. A default Material route here
            // would add a second slide/zoom when returning to Documents.
            pageBuilder:
                (context, state, child) => NoTransitionPage<void>(
                  key: state.pageKey,
                  child: HomeShell(child: child),
                ),
            routes: [
              GoRoute(
                path: '/home',
                name: 'home',
                pageBuilder: (context, state) => documentsPage(context),
              ),
              // Editors are painted by DocumentWorkspace above this library.
              // Keep the real library visible under both ends of their fades.
              GoRoute(
                path: '/pages/:pageType/:pageId',
                name: 'home-page-detail',
                pageBuilder: (context, state) => documentsPage(context),
              ),
              GoRoute(
                path: '/folders/:folderId/pages/:pageType/:pageId',
                name: 'page-detail',
                pageBuilder: (context, state) => documentsPage(context),
              ),
              GoRoute(
                path: '/favourites',
                name: 'favourites',
                pageBuilder:
                    (context, state) => LibraryFadePage(
                      key: state.pageKey,
                      reduceMotion: MediaQuery.disableAnimationsOf(context),
                      child: HomeScreen(
                        userId: auth.auth.currentUser!.id,
                        favouritesOnly: true,
                      ),
                    ),
              ),
              GoRoute(
                path: '/settings',
                name: 'settings',
                pageBuilder:
                    (context, state) => LibraryFadePage(
                      key: state.pageKey,
                      reduceMotion: MediaQuery.disableAnimationsOf(context),
                      child: const SettingsScreen(),
                    ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

Widget _pageEditorLoaderFor({
  required String pageType,
  required String pageId,
  NotePage? initialPage,
}) => switch (pageType) {
  PageType.textdoc => TextDocEditorLoader(
    pageId: pageId,
    initialPage: initialPage,
  ),
  PageType.quicknote => QuickNoteEditorLoader(
    pageId: pageId,
    initialPage: initialPage,
  ),
  PageType.notebook => NotebooksEditorLoader(
    pageId: pageId,
    initialPage: initialPage,
  ),
  _ => const Scaffold(body: Center(child: Text('Unsupported page type'))),
};
