# Live transcription implementation

The pre-existing Notebook recorder uses on-device `whisper_ggml`. That flow is
preserved. The new standalone Live Transcription page uses a computer server and
can be opened from **Documents → Create New → Live Transcription**. Saved
transcripts are available from its history button. Setup is in
[whisper/README.md](../whisper/README.md).

## Integration and storage

The project uses Riverpod, GoRouter, account-aware repositories and local SQLite.
The new feature follows those boundaries: interchangeable audio sources feed one
WebSocket service and controller; both share the page and transcript repository.
The existing `AudioTranscriptionException` is reused for user-facing failures.
The Notebook on-device engine and photo/OCR mock integration remain independent.

SQLite version 9 adds `live_transcripts` to the existing database. Its composite
primary key is `(user_id, id)`; all reads/deletes are owner scoped. Records include
title, source, UTC creation time, duration, language, transcript, optional summary
and optional note ID. A repository checks the active account before access and
after asynchronous reads/writes. Account changes invalidate the live session and
hide its text. No existing tables or authentication behavior are changed.

This table intentionally has no sync queue and is not included in backupSnapshot.
Saving a transcript does not create a remotely synchronized note or enable cloud
sync. Existing synchronization preferences and existing Notebook recordings are
untouched. Associating transcripts with regular library documents or opting them
into cloud backup is a future explicit integration.

## Phone and glasses

Phone capture uses installed `record 6.2.1` / `record_android 1.5.2`, PCM16 mono at
16 kHz. The native bridge selects `TYPE_BUILTIN_MIC`. Bluetooth management is
disabled for this flow. Because record only warns when `setPreferredDevice`
fails, each chunk's actual recording configuration is checked before forwarding.
Silenced/unavailable/ambiguous/external routes fail with an actionable message.
The strict route checks still require validation on the actual target phones.

`meta_wearables_dat_flutter` was investigated but is not installed. Its documented
1.0.0 release is unofficial, pins DAT 1.0.0 and asks for Android API 31. This project
already uses the official native DAT 1.0.1 with API 29, so the implementation
extends the native platform-channel approach without adding a competing bridge.

The cached DAT 1.0.1 AAR signatures were inspected with javap. They expose
`Permission.MICROPHONE`, `AudioCodec.PCM`, `AudioSampleRate.RATE_16000`,
`camera.stream.audioStream`, registration and camera sessions. The debug-only
adapter uses those APIs, checks registration/compatibility/connection, requests
Android and DAT permissions, selects a specific connected device, configures
16 kHz mono, and tears down collectors/camera/session on stop/error. Pause releases
the DAT session; resume creates a fresh one while keeping the backend connection.
The `jmnotesdat` callback scheme is separate from the app's authentication scheme.

DAT audio requires a camera stream and is experimental. This debug build uses
developer-mode application/client IDs of zero; enable Developer Mode in Meta AI,
register the app, and obtain Camera and Audio Streaming access as required by
Wearables Developer Center. Video is not displayed, transmitted to Whisper or
saved, but the glasses camera session is active. Tell participants when recording.
Release/profile adapters report unavailable; they do not attempt Bluetooth audio
as a substitute. There is no claim of physical Ray-Ban microphone validation.
MockDeviceKit photo success does not validate microphone frames.

Official references:
[DAT audio streaming](https://github.com/facebook/meta-wearables-dat-android/blob/main/plugins/mwdat-android/skills/audio-streaming/SKILL.md),
[DAT registration and permissions](https://github.com/facebook/meta-wearables-dat-android/blob/main/plugins/mwdat-android/skills/permissions-registration/SKILL.md),
[Flutter bridge package](https://pub.dev/packages/meta_wearables_dat_flutter).

## UI and lifecycle

The page offers phone/glasses selection, connection checks, language selection,
start/pause/resume/stop, captured-audio duration, finalized and provisional text,
editing, local save, discard and explicit summary generation. Auto-scroll follows
only when already near the latest content. Backgrounding pauses capture; the user
resumes manually. Unexpected loss of frames or transport stops capture and keeps
visible text marked as interrupted. Retrying creates a fresh session, avoiding
duplicated automatic replay. Navigation asks before discarding unsaved work.

The custom summarisation model was absent from the existing app (Notebook had a
placeholder). A separate configurable `SUMMARY_URL` adapter is implemented; no
model is fabricated or automatically called during recording. Configure and test
that endpoint to enable actual summaries.

## Verification on the development computer

- Backend: 27 automated tests pass, including a simulated hour of bounded audio,
  short-window flushing, overload, error handling and WER/CER calculations.
- Flutter: 8 controller/transport/repository tests and a 360-pixel-wide screen
  test pass. The screen test exercises recording presentation and local save.
  30 relevant existing Notebook audio, authentication and library tests also pass.
- GPU: real Whisper Small/CUDA/FP16 recognized a generated 7.08-second English
  speech fixture through the WebSocket endpoint. It returned the expected full
  sentence, with three inference windows measured at approximately 677, 277 and
  235 ms. These are a single synthetic smoke test, not representative accuracy
  or end-to-end microphone latency benchmarks.
- The debug Android APK compiled. Physical phone routing, live glasses PCM,
  Malay/Mandarin quality, noisy rooms and actual long lectures remain unverified.
- `flutter analyze --no-pub lib test` reports no issues. A whole-root analysis
  also picks up a pre-existing visible-for-testing warning in the ignored
  `build/cloud_backup_preview_test.dart`; that unrelated preview file was not edited.
- The configured custom summarisation model is not supplied in this repository.
  Its adapter exists, but real summary output has not been verified.

## Changed/created files

Modified existing files:

- `pubspec.yaml`, `pubspec.lock`: promote installed web_socket_channel 3.0.3 to a direct dependency.
- `lib/local/local_database.dart`: version 9 migration and local transcript queries.
- `lib/router/app_router.dart`: protected transcription route.
- `lib/screens/home/home_screen.dart`: Create New entry.
- `android/app/src/debug/AndroidManifest.xml`: trusted-LAN cleartext, DAT developer metadata and callback.
- `android/app/src/main/kotlin/com/jm/notes/notes/MainActivity.kt`: bridge setup, activity/permission callbacks and cleanup.

New Flutter files:

- `lib/config/transcription_config.dart`
- `lib/data/live_transcript.dart`
- `lib/providers/transcription_provider.dart`
- `lib/repositories/live_transcript_repository.dart`
- `lib/services/audio_input_service.dart`
- `lib/services/live_transcription_controller.dart`
- `lib/services/transcription_websocket_service.dart`
- `lib/screens/transcription/live_transcription_screen.dart`
- `lib/screens/transcription/saved_transcripts_screen.dart`

New Android files:

- `android/app/src/main/kotlin/com/jm/notes/notes/AudioRouteBridge.kt`
- `android/app/src/debug/kotlin/com/jm/notes/GlassesAudioBridge.kt`
- `android/app/src/profile/kotlin/com/jm/notes/GlassesAudioBridge.kt`
- `android/app/src/release/kotlin/com/jm/notes/GlassesAudioBridge.kt`

New server/tooling files:

- `whisper/.gitignore`, `whisper/.env.example`
- `whisper/requirements.txt`, `whisper/requirements-dev.txt`, `whisper/requirements-cuda-windows.txt`
- `whisper/run.ps1`, `whisper/README.md`, `whisper/evaluate.py`
- `whisper/server/__init__.py`, `whisper/server/config.py`, `whisper/server/cuda_runtime.py`
- `whisper/server/engine.py`, `whisper/server/streaming.py`, `whisper/server/app.py`
- `whisper/tests/test_streaming.py`, `whisper/tests/test_protocol.py`, `whisper/tests/test_evaluation.py`

New Flutter tests/documentation:

- `test/live_transcription_test.dart`
- `test/transcription_websocket_test.dart`
- `test/live_transcription_screen_test.dart`
- `docs/live-transcription.md` (this file)

Local `.venv`, downloaded model weights and synthetic speech fixtures under
`.build` are ignored development artifacts, not source files to commit.
