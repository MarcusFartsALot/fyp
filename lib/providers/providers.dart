import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/models.dart';
import '../data/folder_model.dart';
import '../data/page_model.dart';
import '../data/quicknote_model.dart';
import '../data/text_document_model.dart';
import '../data/annotation_model.dart';
import '../services/supabase_service.dart';
import '../services/google_account_service.dart';
import '../services/account_presentation.dart';
import '../services/auth_service.dart';
import '../services/connectivity_service.dart';
import '../services/sync_coordinator.dart';
import '../services/sync_preference_service.dart';
import '../repositories/folder_repository.dart';
import '../repositories/notebook_repository.dart';
import '../repositories/textdoc_repository.dart';
import '../repositories/annotation_repository.dart';

// ── Core Services ─────────────────────────────────────────────────────────

final supabaseServiceProvider = Provider<SupabaseService>(
  (_) => SupabaseService(),
);

// ── Auth ──────────────────────────────────────────────────────────────────

final authServiceProvider = ChangeNotifierProvider<AuthService>((ref) {
  return AuthService(
    Supabase.instance.client.auth,
    clearLocalSession:
        ref.read(authLocalStorageProvider)?.removePersistedSession,
  );
});

final authLocalStorageProvider = Provider<LocalStorage?>((ref) => null);

final authStateProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(supabaseServiceProvider).authStateChanges;
});

/// The signed-in user, kept in sync with [authStateProvider].
///
/// This MUST watch the auth stream rather than read a one-off snapshot of
/// `Supabase.instance.client.auth.currentUser`. A plain `Provider` with no
/// reactive dependency is computed once and cached forever — so a snapshot
/// read here would keep returning whichever user was signed in the very
/// first time something asked for it, even after a sign-out/sign-in as a
/// different account. That mismatch was the root cause of folders leaking
/// between accounts (and appearing to "disappear" — they were actually
/// saved locally under the wrong user_id).
final currentUserProvider = Provider<User?>((ref) {
  final authState = ref.watch(authStateProvider);
  return authState.maybeWhen(
    data: (state) => state.session?.user,
    orElse: () => Supabase.instance.client.auth.currentUser,
  );
});

final googleAccountServiceProvider = Provider<GoogleAccountService>((ref) {
  return GoogleAccountService(Supabase.instance.client);
});

/// Read identities from Auth, never from a user-editable profile flag.
final googleAccountStatusProvider = FutureProvider<GoogleAccountStatus?>((
  ref,
) async {
  if (ref.watch(currentUserProvider) == null) return null;
  return ref.watch(googleAccountServiceProvider).fetchStatus();
});

/// Keep the current account's last known identity status on screen while Auth
/// refreshes. Session identities also provide an immediate first-frame value.
/// A previous account's AsyncValue must never be shown after an account switch.
final googleAccountDisplayProvider = Provider<GoogleAccountStatus?>((ref) {
  final user = ref.watch(currentUserProvider);
  final fetched = ref.watch(googleAccountStatusProvider).valueOrNull;
  if (user == null) return null;
  if (fetched?.userId == user.id) return fetched;
  final identities = user.identities;
  return identities == null
      ? null
      : GoogleAccountStatus.fromIdentities(identities, userId: user.id);
});
// ── Profile ───────────────────────────────────────────────────────────────

final profileProvider = FutureProvider<UserProfile?>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return null;

  final syncPreference = SyncPreferenceService.instance;
  ref.listen<AsyncValue<bool>>(isOnlineProvider, (previous, next) {
    final cameOnline = next.value == true && previous?.value != true;
    if (cameOnline) {
      ref.invalidateSelf();
    }
  });
  await syncPreference.initializeForUser(user.id);
  // Publish the device-local values before any network request. The app can
  // therefore restore theme, text scale, and the sync switch while offline.
  ref.read(appThemeModeProvider.notifier).state = syncPreference.themeMode;
  ref.read(uiTextScaleProvider.notifier).state = syncPreference.uiTextScale;
  ref.read(syncEnabledProvider.notifier).state = syncPreference.isEnabled;

  final service = ref.read(supabaseServiceProvider);
  final profile = await service.getProfile();
  if (profile == null ||
      syncPreference.activeUserId != user.id ||
      ref.read(currentUserProvider)?.id != user.id) {
    return null;
  }

  await syncPreference.adoptRemoteProfile(profile);
  if (syncPreference.hasPendingRemoteUpdate) {
    final pendingValues = syncPreference.pendingRemoteValues;
    try {
      await service.updateProfilePreferences(pendingValues, userId: user.id);
      await syncPreference.markPendingRemoteValuesComplete(
        pendingValues,
        userId: user.id,
      );
    } catch (_) {
      // Local values remain authoritative until connectivity or profile
      // access is restored and this provider retries.
    }
  }

  if (syncPreference.activeUserId != user.id ||
      ref.read(currentUserProvider)?.id != user.id) {
    return null;
  }
  final resolved = syncPreference.resolveProfile(profile);
  ref.read(appThemeModeProvider.notifier).state = resolved.themeMode;
  ref.read(uiTextScaleProvider.notifier).state = resolved.uiTextScale;
  ref.read(syncEnabledProvider.notifier).state = resolved.syncEnabled;
  return resolved;
});

// ── App-wide profile preferences ──────────────────────────────────────────

final appThemeModeProvider = StateProvider<AppThemeMode>(
  (_) => SyncPreferenceService.instance.themeMode,
);

final uiTextScaleProvider = StateProvider<UiTextScale>(
  (_) => SyncPreferenceService.instance.uiTextScale,
);

final syncEnabledProvider = StateProvider<bool>((ref) {
  return SyncPreferenceService.instance.isEnabled;
});

final manualSyncInProgressProvider = StateProvider<bool>((_) => false);

final syncCoordinatorProvider = Provider<SyncCoordinator>((_) {
  return SyncCoordinator();
});

/// App-lifetime synchronization, independent of which library/editor is open.
/// Refreshing a token must not recreate the local document streams.
final automaticSyncProvider = Provider<void>((ref) {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  final enabled = ref.watch(syncEnabledProvider);
  if (userId == null || !enabled) return;
  final coordinator = ref.read(syncCoordinatorProvider);
  void synchronize() {
    unawaited(coordinator.synchronizeNow(userId, manual: false));
  }

  ref.listen<AsyncValue<bool>>(isOnlineProvider, (previous, next) {
    if (next.valueOrNull == true && previous?.valueOrNull != true) {
      synchronize();
    }
  });
  ref.listen<AsyncValue<AuthState>>(authStateProvider, (_, next) {
    if (next.valueOrNull?.event == AuthChangeEvent.tokenRefreshed &&
        ref.read(isOnlineProvider).valueOrNull == true) {
      synchronize();
    }
  });
  if (ref.read(isOnlineProvider).valueOrNull == true) synchronize();
});

// ── Folders (Offline-first) ─────────────────────────────────────────────────
//
// Folders are read from local SQLite (instant, works offline) and synced to
// Supabase in the background. See lib/repositories/folder_repository.dart.

final folderRepositoryProvider = Provider<FolderRepository>(
  (_) => FolderRepository(),
);

final connectivityServiceProvider = Provider<ConnectivityService>((_) {
  final service = ConnectivityService.instance;
  service.startListening();
  return service;
});

final isOnlineProvider = StreamProvider<bool>((ref) {
  return ref.watch(connectivityServiceProvider).onStatusChange;
});

/// Emits a message every time a folder fails to push to Supabase (e.g. an
/// RLS policy rejection or a foreign key violation). Listen to this with
/// `ref.listen` (not `ref.watch`) in a widget to pop a SnackBar — it's an
/// event stream, not a value to render.
final syncErrorProvider = StreamProvider<String>((ref) {
  return ref.watch(folderRepositoryProvider).syncErrors;
});

/// Streams the current user's folders straight from local SQLite.
/// Cloud synchronization is owned by automaticSyncProvider.
final foldersProvider = StreamProvider<List<Folder>>((ref) {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  final repo = ref.watch(folderRepositoryProvider);

  if (userId == null) return Stream.value(const <Folder>[]);
  repo.loadInitial(userId);

  // Defensive second line of defense: FolderRepository's stream is a single
  // app-lifetime broadcast controller, so a slow in-flight push/pull from a
  // *previous* account could in theory still land on it right after an
  // account switch. Filtering here guarantees the UI never shows another
  // user's folders even in that edge case.
  return repo.watchFolders().map(
    (folders) => folders.where((f) => f.userId == userId).toList(),
  );
});

// ── Pages (Offline-first) ───────────────────────────────────────────────────
//
// Same shape as folders: local SQLite is the source of truth, synced to
// Supabase in the background. See lib/repositories/textdoc_repository.dart.

final textDocRepositoryProvider = Provider<TextDocRepository>(
  (_) => TextDocRepository(),
);

final textDocSyncErrorProvider = StreamProvider<String>((ref) {
  return ref.watch(textDocRepositoryProvider).syncErrors;
});

/// Streams local pages for one folder; cloud sync runs independently.
final pagesForFolderProvider = StreamProvider.family<List<NotePage>, String>((
  ref,
  folderId,
) {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  final repo = ref.watch(textDocRepositoryProvider);

  if (userId == null) return Stream.value(const <NotePage>[]);
  repo.loadInitial(userId);

  return repo.watchPages().map(
    (pages) =>
        pages
            .where((p) => p.userId == userId && p.folderId == folderId)
            .toList(),
  );
});

/// Avatar from the current account's Google identity, with metadata fallback.
final libraryAvatarProvider = FutureProvider<String?>((ref) async {
  final user = ref.watch(currentUserProvider);
  final status = ref.watch(googleAccountDisplayProvider);
  return status?.isLinked == true
      ? status?.photoUrl ?? googleProfilePhoto(user)
      : null;
});

/// All owned documents, including pages inside folders, for Favourites.
final libraryPagesProvider = StreamProvider<List<NotePage>>((ref) {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (userId == null) return Stream.value(const []);
  final repo = ref.watch(textDocRepositoryProvider);
  repo.loadInitial(userId);
  return repo.watchPages().map(
    (pages) =>
        pages.where((p) => p.userId == userId && p.deletedAt == null).toList(),
  );
});

/// Pages that live directly on Home rather than inside a folder.
final homePagesProvider = StreamProvider<List<NotePage>>((ref) {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  final repo = ref.watch(textDocRepositoryProvider);

  if (userId == null) return Stream.value(const <NotePage>[]);
  repo.loadInitial(userId);

  return repo.watchPages().map(
    (pages) =>
        pages
            .where((page) => page.userId == userId && page.folderId == null)
            .toList(),
  );
});

/// Loads a page's draft content once (not a live stream — the editor's
/// TextEditingController is the source of truth while editing; this just
/// supplies the initial value). Re-fetch by invalidating this provider if
/// you need the latest saved content again later.
final textDocumentProvider = FutureProvider.autoDispose
    .family<TextDocument, String>((ref, pageId) {
      return ref
          .watch(textDocRepositoryProvider)
          .getOrCreateTextDocument(pageId);
    });

final quickNoteProvider = FutureProvider.autoDispose.family<QuickNote, String>((
  ref,
  pageId,
) {
  return ref.watch(textDocRepositoryProvider).getOrCreateQuickNote(pageId);
});

// ── Notebooks (Offline-first) ───────────────────────────────────────────

final notebookRepositoryProvider = Provider<NotebookRepository>(
  (_) => NotebookRepository(),
);

final notebookSyncErrorProvider = StreamProvider<String>((ref) {
  return ref.watch(notebookRepositoryProvider).syncErrors;
});

final notebookProvider = StreamProvider.autoDispose
    .family<NotebookSnapshot, NotePage>((ref, page) {
      final repository = ref.watch(notebookRepositoryProvider);
      repository.loadInitial(pageId: page.id, userId: page.userId);

      return repository.watchNotebook(page.id);
    });

// ── Annotations (Offline-first) ─────────────────────────────────────────────

final annotationRepositoryProvider = Provider<AnnotationRepository>(
  (_) => AnnotationRepository(),
);

final annotationSyncErrorProvider = StreamProvider<String>((ref) {
  return ref.watch(annotationRepositoryProvider).syncErrors;
});

/// Streams annotations for one specific page.
final annotationsForPageProvider =
    StreamProvider.family<List<Annotation>, String>((ref, pageId) {
      final userId = ref.watch(currentUserProvider.select((user) => user?.id));
      final repo = ref.watch(annotationRepositoryProvider);

      if (userId == null) return Stream.value(const <Annotation>[]);
      repo.loadInitial(userId);

      return repo.watchAnnotations().map(
        (annotations) =>
            annotations
                .where((a) => a.userId == userId && a.pageId == pageId)
                .toList(),
      );
    });
