// lib/providers/providers.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/models.dart';
import '../services/supabase_service.dart';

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

// ── Notebooks ─────────────────────────────────────────────────────────────

final notebooksProvider = FutureProvider<List<Notebook>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.read(supabaseServiceProvider).getNotebooks();
});

// ── Pages ──────────────────────────────────────────────────────────────────

final notebookPagesProvider =
FutureProvider.family<List<NotePage>, String>((ref, notebookId) async {
  return ref.read(supabaseServiceProvider).getPagesForNotebook(notebookId);
});

final allPagesProvider = FutureProvider<List<NotePage>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.read(supabaseServiceProvider).getAllPages();
});

final bookmarkedPagesProvider = FutureProvider<List<NotePage>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.read(supabaseServiceProvider).getBookmarkedPages();
});

// ── Current Note ──────────────────────────────────────────────────────────

final currentNoteProvider =
FutureProvider.family<StructuredNote?, String>((ref, pageId) async {
  return ref.read(supabaseServiceProvider).getCurrentNote(pageId);
});

// ── Tags ──────────────────────────────────────────────────────────────────

final tagsProvider = FutureProvider<List<Tag>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.read(supabaseServiceProvider).getTags();
});

final pageTagsProvider =
FutureProvider.family<List<Tag>, String>((ref, pageId) async {
  return ref.read(supabaseServiceProvider).getPageTags(pageId);
});

// ── Audio / Image Captures ─────────────────────────────────────────────────

final audioCapturesProvider =
FutureProvider.family<List<AudioCapture>, String>((ref, pageId) async {
  return ref.read(supabaseServiceProvider).getAudioCaptures(pageId);
});

final imageCapturesProvider =
FutureProvider.family<List<ImageCapture>, String>((ref, pageId) async {
  return ref.read(supabaseServiceProvider).getImageCaptures(pageId);
});

// ── Search ─────────────────────────────────────────────────────────────────

final searchQueryProvider = StateProvider<String>((ref) => '');

final searchResultsProvider = FutureProvider<List<NotePage>>((ref) async {
  final query = ref.watch(searchQueryProvider);
  if (query.trim().isEmpty) return [];
  return ref.read(supabaseServiceProvider).searchPages(query);
});

// ── Recording State ────────────────────────────────────────────────────────

class RecordingState {
  final bool isRecording;
  final bool isPaused;
  final Duration duration;
  final double amplitude;
  final bool isProcessing;
  final String? errorMessage;

  const RecordingState({
    this.isRecording = false,
    this.isPaused = false,
    this.duration = Duration.zero,
    this.amplitude = 0.0,
    this.isProcessing = false,
    this.errorMessage,
  });

  RecordingState copyWith({
    bool? isRecording,
    bool? isPaused,
    Duration? duration,
    double? amplitude,
    bool? isProcessing,
    String? errorMessage,
  }) =>
      RecordingState(
        isRecording: isRecording ?? this.isRecording,
        isPaused: isPaused ?? this.isPaused,
        duration: duration ?? this.duration,
        amplitude: amplitude ?? this.amplitude,
        isProcessing: isProcessing ?? this.isProcessing,
        errorMessage: errorMessage,
      );
}

// ── App Theme ──────────────────────────────────────────────────────────────

enum AppThemeMode { system, light, dark }

final appThemeModeProvider = StateProvider<AppThemeMode>((ref) => AppThemeMode.system);