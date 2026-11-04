import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/live_transcript.dart';
import '../repositories/live_transcript_repository.dart';
import '../services/live_transcription_controller.dart';
import 'providers.dart';

final liveTranscriptRepositoryProvider = Provider(
  (ref) => LiveTranscriptRepository(
    currentUserId: () => ref.read(currentUserProvider)?.id,
  ),
);
final savedTranscriptsProvider = FutureProvider.autoDispose
    .family<List<LiveTranscript>, String>((ref, String userId) {
      final currentId = ref.watch(currentUserProvider)?.id;
      if (currentId != userId) return Future.value(<LiveTranscript>[]);
      return ref.read(liveTranscriptRepositoryProvider).list(userId);
    });
final liveTranscriptionProvider = ChangeNotifierProvider.autoDispose
    .family<LiveTranscriptionController, String>((ref, userId) {
      final controller = LiveTranscriptionController(
        userId: userId,
        currentUserId: () => ref.read(currentUserProvider)?.id,
      );
      ref.listen(currentUserProvider.select((user) => user?.id), (_, id) {
        if (id != userId) controller.accountChanged();
      });
      return controller;
    });
