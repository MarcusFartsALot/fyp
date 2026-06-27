// lib/providers/providers.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/models.dart';
import '../services/supabase_service.dart';
import '../services/audio_recording_service.dart';
import '../services/whisper_service.dart';
import '../services/ai_summarization_service.dart';

// ── Core Services ─────────────────────────────────────────────────────────

final supabaseServiceProvider = Provider<SupabaseService>((_) => SupabaseService());
final whisperServiceProvider = Provider<WhisperService>((_) => WhisperService());
final aiSummarizationServiceProvider = Provider<AiSummarizationService>((_) => AiSummarizationService());
final audioRecordingServiceProvider = Provider<AudioRecordingService>((_) => AudioRecordingService());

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

class RecordingNotifier extends StateNotifier<RecordingState> {
  RecordingNotifier(this._recordingService) : super(const RecordingState());

  final AudioRecordingService _recordingService;

  Future<void> startRecording() async {
    try {
      await _recordingService.startRecording();
      state = state.copyWith(isRecording: true, isPaused: false, errorMessage: null);

      _recordingService.durationStream.listen((d) {
        state = state.copyWith(duration: d);
      });

      _recordingService.amplitudeStream.listen((a) {
        state = state.copyWith(amplitude: a.clamp(-60, 0));
      });
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  Future<RecordingResult?> stopRecording() async {
    final result = await _recordingService.stopRecording();
    state = const RecordingState();
    return result;
  }

  Future<void> pauseRecording() async {
    await _recordingService.pauseRecording();
    state = state.copyWith(isPaused: true);
  }

  Future<void> resumeRecording() async {
    await _recordingService.resumeRecording();
    state = state.copyWith(isPaused: false);
  }

  Future<void> cancelRecording() async {
    await _recordingService.cancelRecording();
    state = const RecordingState();
  }

  void setProcessing(bool processing) {
    state = state.copyWith(isProcessing: processing);
  }
}

final recordingProvider =
StateNotifierProvider<RecordingNotifier, RecordingState>((ref) {
  return RecordingNotifier(ref.read(audioRecordingServiceProvider));
});

// ── App Theme ──────────────────────────────────────────────────────────────

enum AppThemeMode { system, light, dark }

final appThemeModeProvider = StateProvider<AppThemeMode>((ref) => AppThemeMode.system);