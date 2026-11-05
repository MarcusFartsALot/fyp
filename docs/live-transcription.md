# Document audio transcription

**Audio → Record** captures 16 kHz mono PCM16, saves a local WAV, and streams it
to computer-hosted faster-whisper. The default is multilingual **large-v3-turbo / CUDA /
int8_float16**. Inference runs on the PC, not the phone or Supabase.

## Connection and security

The signed-in app calls the Supabase `transcription-session` Edge Function. It
verifies the caller with Supabase Auth and returns the configured WSS address and
a signed, 60-second admission ticket. The PC checks HS256 signature, issuer,
audience, expiry, subject, scope and ticket ID. Each ticket is admitted once per
running server process. A recording already admitted can continue past expiry;
every new recording/retry obtains a fresh ticket. The app opens the microphone
only after the server sends `ready`.

`WHISPER_WS_URL` is configured in Supabase secrets. `WHISPER_TICKET_SECRET` exists
only in Supabase secrets and the ignored PC `whisper/.env`. No shared secret is
embedded in Flutter, stored in preferences or passed in query strings. The Audio
panel no longer has address/token fields. Authorized clients necessarily receive
the address; TLS and ticket verification provide security, not hiding the URL.

The selected Tailscale Serve hostname avoids router DHCP changes. The launcher
binds to loopback by default. Both devices must join the private Tailscale network. Radmin has no Android client.
See [setup instructions](../whisper/README.md). The live deployment requires a
real WSS hostname and Supabase access; source changes alone do not deploy it.

## Recording and storage

The card shows finalized text, a green provisional tail, streaming state, timer,
Pause/Resume, Stop and Save. Stop saves to the document; Save also opens its
Transcript tab. Pause excludes idle time from duration. Backgrounding pauses
capture. Server failure preserves local audio and received text; saved PCM WAV
clips can be retranscribed through the PC.

`SourceNotebookAudioRecorder` tees microphone audio into WAV storage and the
transport. `RemoteWhisperTranscriptionService` adapts WebSocket events to the
document repository. Phone capture verifies built-in microphone routing. The
experimental Ray-Ban Meta DAT source remains debug-only, requires registration
and developer mode, and runs a camera/audio session. Physical hardware and
recognition accuracy need separate evaluation.

## Removed duplicates

Removed the unreachable standalone transcription/history screens, their
controller/provider/repository, the unused on-device Whisper engine and tests,
`whisper_ggml` and its Gradle workaround/transitive dependencies, the duplicate
recorder, manual address/token settings and unused summary API/endpoint.

Document clips/playback/transcripts and unrelated features remain. The v9 SQLite
table-creation migration is retained for upgrade compatibility without deleting
existing rows; its unused runtime CRUD/model code is gone. Model caches and the
virtual environment are ignored local assets. The unused Small cache was removed
after Medium downloaded and passed local GPU inference validation.

## Verification

Backend tests cover bounded streaming, failures, scoring and signed tickets.
Edge Function tests cover verified identity, secure configuration, denied users
and authentication outages. Flutter tests cover document recording, playback,
pause/resume/save, narrow layouts and backend-session validation. GPU timing and
recognition accuracy must be measured separately: larger weights do not guarantee
real-time speed or improved word error rate for a particular speaker.

Historical Medium benchmark: on this PC, the generated 11.25-second English sample processed in 3.56 seconds,
with median window inference around 0.55 seconds (Medium, CUDA int8_float16).
An overlapping compound-word suffix bug found during that check was fixed and
regression-tested. The resulting generated sample matched its reference; this
does not measure real microphone accuracy or a representative word error rate.

Turbo validation on the same generated 11.25-second English sample: 2.94 seconds
of processing, median window inference 0.43 seconds, CUDA int8_float16. The
output used "data sets" instead of "datasets" (WER 7.69%, normalized CER 0%).
This is a synthetic speed/smoke check, not a multilingual accuracy benchmark.
