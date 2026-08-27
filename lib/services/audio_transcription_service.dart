import 'dart:typed_data';

/// App-facing speech-to-text boundary.
///
/// Implementations may run locally or remotely. Notebook code depends only on
/// this interface so recording, persistence, and UI logic stay independent of
/// the transcription engine.
abstract interface class JMAudioTranscriptionService {
  Future<String> transcribe({required String audioPath, String? language});
}

/// Optional boundary for transcription that runs while microphone audio flows.
///
/// The caller prepares the model before opening the microphone, starts one
/// session, feeds 16 kHz mono PCM16 chunks, and stops it for the final text.
/// File transcription remains available as a fallback for saved recordings.
abstract interface class JMLiveAudioTranscriptionService {
  Future<void> prepareLiveTranscription();

  Future<JMLiveAudioTranscriptionSession> startLiveTranscription({
    String? language,
  });
}

abstract interface class JMLiveAudioTranscriptionSession {
  /// Full transcript so far. Each value replaces the previous value.
  Stream<String> get partials;

  void addAudio(Uint8List pcm16Bytes);

  Future<String> stop();
}

/// Optional lifecycle contract for transcription services that own resources.
abstract interface class JMDisposableAudioTranscriptionService {
  Future<void> dispose();
}

/// A stable, user-safe transcription failure.
class AudioTranscriptionException implements Exception {
  const AudioTranscriptionException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AudioTranscriptionFileException extends AudioTranscriptionException {
  const AudioTranscriptionFileException(super.message);
}

class AudioTranscriptionModelException extends AudioTranscriptionException {
  const AudioTranscriptionModelException(super.message);
}
