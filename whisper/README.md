# Computer Whisper service

The phone captures audio; this computer transcribes with faster-whisper **large-v3-turbo**.
The Audio panel gets its address and a short-lived ticket from Supabase. Users do
not enter IP addresses or server tokens. The computer must be running and reachable.

## Start Whisper

From this folder (this checkout already has `.venv`):

```powershell
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\run.ps1
```

The launcher binds to `127.0.0.1:8000`. Check readiness:

```powershell
Invoke-RestMethod http://127.0.0.1:8000/health
```

Both `model_available` and `authentication_configured` must be true. The ignored
`.env` holds model settings and a generated signing secret. Keep it private and
restart the server after changing it. The Turbo weights download on first use.
To fetch the weights before the demo, run this inside `whisper` after installing
the requirements into its Python environment.

```powershell
.\.venv\Scripts\python.exe -c "from faster_whisper.utils import download_model; print(download_model('large-v3-turbo', cache_dir='models'))"
```

## One-time secure address setup

The updated app needs a real **WSS** destination and the deployed Edge Function
before recording. A backend setting alone does not make a changing LAN IP stable.
Choose a stable tunnel hostname or private VPN hostname.

### Private Tailscale connection

Install/sign in to Tailscale on Windows and Android and connect both to the same
private network. Enable MagicDNS/HTTPS when prompted, then:

```powershell
tailscale serve --bg http://127.0.0.1:8000
tailscale serve status
```

Use the displayed hostname as `wss://YOUR-PC.YOUR-TAILNET.ts.net/ws/transcribe`.
Use private Serve, not public Funnel, and restrict network access to intended users.
Radmin VPN has no Android client, so it does not directly solve phone connectivity.

### Configure Supabase once

After choosing a real hostname, sign into Supabase CLI and run:

```powershell
npx supabase login --agent no --output-format text
.\configure-backend.ps1 -ServerUrl 'wss://YOUR-STABLE-HOST/ws/transcribe'
```

The script reads `WHISPER_TICKET_SECRET` from `.env`, uploads it and `WHISPER_WS_URL`
as Supabase secrets, and deploys `transcription-session`. It never prints the
secret and removes its temporary secrets file. Its default project matches the
app; `-ProjectRef` can override it. Do not put a service-role key or signing secret
in Flutter. No tunnel or remote deployment is created simply by editing source.

Now sign into the FYP app, open a document → Audio, select microphone/language,
and press Record. The backend verifies the signed-in user before issuing a
60-second admission ticket. The PC rejects missing, invalid, expired and replayed
tickets. An admitted recording may continue past the admission deadline. Audio
does not pass through Supabase; only connection setup does.

## Model settings

| Setting | Default |
|---|---|
| `WHISPER_MODEL` | `large-v3-turbo` (multilingual) |
| `WHISPER_DEVICE` | `cuda` |
| `WHISPER_COMPUTE_TYPE` | `int8_float16` |
| `WHISPER_WINDOW_SECONDS` | `5` |
| `WHISPER_INTERVAL_SECONDS` | `1` |
| `WHISPER_OVERLAP_SECONDS` | `1.5` |
| `WHISPER_FIRST_PREVIEW_SECONDS` | `1` |
| `WHISPER_BEAM_SIZE` | `5` (live decoding) |
| `WHISPER_FINAL_BEAM_SIZE` | `5` (remaining audio on stop) |
| `WHISPER_MODEL_DIR` | `models` |
| `WHISPER_TICKET_SECRET` | Required, same random secret as Supabase |

This PC has an RTX 3050 Ti Laptop GPU with 4 GB VRAM. Quantized GPU weights reduce
memory demand, but performance must be measured on the target GPU. Live decoding
uses beam size 5 with deterministic temperature 0 for both live and final decoding. The first
preview is attempted after one second of audio, then refreshed approximately
every second when inference keeps up. Text remains provisional during the first
four seconds and recent words retain 1.5 seconds of correction context. Older
words must also agree at the beginning of two consecutive hypotheses (with nearby
timestamps) before becoming permanent. A revised guess therefore stays editable
until confirmed with more audio. Agreement reduces premature commits but does
not prove recognition correctness.
Stopping uses beam size 5 for the remaining window only; it does not regenerate
previously committed text or upload the saved file again. If an unstable prefix
reaches the rolling window's retention boundary, its latest beam-5 result is
flushed before that audio is removed. The terminal's `boundary_words` count
identifies these forced commits. Memory stays bounded during long recordings.
Test actual speech/noise conditions before claiming an accuracy improvement.

Already queued frames are combined before the next inference, within the bounded
window, rather than processing each outdated interval separately. No queued audio
is discarded. The terminal prints inference milliseconds, window duration and
queued audio seconds and boundary-committed word counts after each pass; text
and audio contents are not logged.
Sustained growth in `queued` means inference is not keeping up. These measurements
are server processing/backlog measurements, not phone-to-screen network latency.
Restart `run.ps1` after changing `.env` to apply settings.

Only one session is admitted at a time. Use one Uvicorn worker. CUDA/cuDNN and
memory failures are explicit; no silent model switching occurs. Optional CPU use
requires both `WHISPER_DEVICE=cpu` and `WHISPER_COMPUTE_TYPE=int8`.

## Moving the folder

The service can live outside the FYP folder; the app connects by URL, not path.
Copy the source, private configuration and optionally `models`, but recreate
`.venv` in its new location:

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m pip install -r requirements-cuda-windows.txt
```

On a fresh installation only, copy `.env.example` to `.env` and generate a secret:

```powershell
.\.venv\Scripts\python.exe -c "import secrets; print(secrets.token_urlsafe(48))"
```

Place it in `WHISPER_TICKET_SECRET` and configure the same secret in Supabase.
Do not overwrite an existing `.env`. Relative model/config paths resolve against
this folder. The optional CUDA wheels supply user-local DLLs; the NVIDIA driver
must already be installed.

## Protocol and checks

`WS /ws/transcribe` requires `Authorization: Bearer TICKET`. Start with 16 kHz,
one channel, `pcm_s16le` and language `en`, `ms`, `zh` or `auto`. Wait for `ready`,
then send complete PCM16 frames no larger than 32,000 bytes. Pause capture with
ping heartbeats; stop using `{"type":"stop"}`. Events include `partial`,
`segment_final`, `metrics`, `completed` and `error`. Stop processes the last short
window. Audio buffers and receive queues are bounded.

The server does not save recordings. The app stores WAV/text with the document.
The old shared-token and unused summary APIs have been removed.

```powershell
.\.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
.\.venv\Scripts\python.exe -m pytest tests -q
node --test ..\supabase\functions\transcription-session\handler.test.mjs
```

References: [faster-whisper](https://github.com/SYSTRAN/faster-whisper),
[Supabase auth](https://supabase.com/docs/guides/functions/auth),
[Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve).
