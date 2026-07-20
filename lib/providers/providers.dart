import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/models.dart';
import '../data/folder_model.dart';
import '../services/supabase_service.dart';
import '../services/connectivity_service.dart';
import '../repositories/folder_repository.dart';

// ── Core Services ─────────────────────────────────────────────────────────

final supabaseServiceProvider = Provider<SupabaseService>((_) => SupabaseService());

// ── Auth ──────────────────────────────────────────────────────────────────

final authStateProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(supabaseServiceProvider).authStateChanges;
});

final currentUserProvider = Provider<User?>((ref) {
  return Supabase.instance.client.auth.currentUser;
});

// ── Profile ───────────────────────────────────────────────────────────────

final profileProvider = FutureProvider<UserProfile?>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return null;
  return ref.read(supabaseServiceProvider).getProfile();
});

// ── App Theme ──────────────────────────────────────────────────────────────

enum AppThemeMode { system, light, dark }

final appThemeModeProvider = StateProvider<AppThemeMode>((ref) => AppThemeMode.system);

// ── Folders (Offline-first) ─────────────────────────────────────────────────
//
// Folders are read from local SQLite (instant, works offline) and synced to
// Supabase in the background. See lib/repositories/folder_repository.dart.

final folderRepositoryProvider =
Provider<FolderRepository>((_) => FolderRepository());

final connectivityServiceProvider = Provider<ConnectivityService>((_) {
  final service = ConnectivityService.instance;
  service.startListening();
  return service;
});

final isOnlineProvider = StreamProvider<bool>((ref) {
  return ref.watch(connectivityServiceProvider).onStatusChange;
});

/// Streams the current user's folders straight from local SQLite.
/// Watching this provider also kicks off an initial sync plus a follow-up
/// sync every time connectivity comes back.
final foldersProvider = StreamProvider<List<Folder>>((ref) {
  final user = ref.watch(currentUserProvider);
  final repo = ref.watch(folderRepositoryProvider);

  if (user == null) return Stream.value(const <Folder>[]);

  repo.loadInitial(user.id);

  ref.listen<AsyncValue<bool>>(isOnlineProvider, (previous, next) {
    final cameOnline = next.value == true && previous?.value != true;
    if (cameOnline) repo.syncAll(user.id);
  });

  return repo.watchFolders();
});