# Local Whisper server

This folder is a standalone Python service. The Android app captures audio; this
computer runs faster-whisper. It can live at `fyp-test/whisper` or, for example,
`C:\whisper` with identical behavior. The app connects by URL, not filesystem path.
Keep it here for version control and convenient development. If copying it,
copy the source and configuration, recreate `.venv`, and optionally copy `models/`.
Do not copy a virtual environment between paths or machines. Relative model and
`.env` paths resolve against this folder, independent of your terminal location.

## Windows setup

This development checkout already has `.venv`, the Small model and the optional
NVIDIA runtime wheels prepared and verified. Here you can start with `run.ps1`.
Use the setup below after copying the folder or preparing another computer.

Use Python 3.11 or 3.12. In PowerShell, from this folder:

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
# For NVIDIA GPU inference if CUDA 12/cuDNN 9 are not already available:
.\.venv\Scripts\python.exe -m pip install -r requirements-cuda-windows.txt
Copy-Item .env.example .env
.\run.ps1
```

No activation is needed. If the Python launcher is unavailable, install Python
or run your installed Python executable with `-m venv .venv`. If PowerShell policy
does not allow the script, use the equivalent command from this folder:

```powershell
.\.venv\Scripts\python.exe -m uvicorn server.app:app --host 0.0.0.0 --port 8000 --workers 1 --ws-max-size 65536 --ws-max-queue 16
```

The initial start downloads the pretrained multilingual Small model. Subsequent
starts reuse `models/`. It warms up inference before reporting the model ready.
The optional NVIDIA wheels install DLLs inside `.venv`; the server adds their
directories to its own DLL search path, without changing system settings. A
compatible NVIDIA driver must already be installed. The observed development
machine reports **RTX 3050 Ti Laptop, 4 GB**, which differs from the RTX 3060 in
the requirements. Measure available memory before selecting a larger model.

Check readiness:

```powershell
Invoke-RestMethod http://127.0.0.1:8000/health
ipconfig
```

Find the computer's active Wi-Fi IPv4 address. On Android open **Documents →
Create New → Live Transcription**, enter
`ws://YOUR_COMPUTER_IP:8000/ws/transcribe`, and tap **Check connection**. Both
devices must be on the same reachable network. `127.0.0.1` on the phone means the
phone itself. An Android emulator normally reaches its host using `10.0.2.2`.
If Windows asks, allow the server on your trusted private network; do not expose
port 8000 through your router. Guest Wi-Fi may isolate clients.

The URL can also be supplied at Flutter build time:

```powershell
flutter run --dart-define=WHISPER_URL=ws://YOUR_COMPUTER_IP:8000/ws/transcribe
```

Debug Android builds permit cleartext local traffic. Release builds require
`wss://`. Outside a trusted LAN use TLS, authentication, and a suitably secured
reverse proxy; the development server is not a public deployment configuration.
Set `WHISPER_API_TOKEN` and enter the matching token in the app if desired. It is
sent in an Authorization header, never a URL; the app does not persist the token.

## Configuration

Edit `.env`, then restart the server. Defaults:

| Variable | Default | Purpose |
|---|---|---|
| `WHISPER_MODEL` | `small` | Multilingual model; can use `medium` or a compatible local model path |
| `WHISPER_DEVICE` | `cuda` | Explicit `cpu` fallback is available |
| `WHISPER_COMPUTE_TYPE` | `float16` | Use `int8` with CPU; GPU `int8_float16` reduces memory |
| `WHISPER_WINDOW_SECONDS` | `5` | Rolling audio window target |
| `WHISPER_INTERVAL_SECONDS` | `1.5` | Inference cadence in captured audio seconds |
| `WHISPER_OVERLAP_SECONDS` | `1.5` | Provisional tail retained for revisions |
| `WHISPER_MODEL_DIR` | `models` | Download cache relative to this folder |
| `WHISPER_API_TOKEN` | empty | Optional development token |
| `SUMMARY_URL` | empty | Separate custom summarisation endpoint |

Only one transcription session is admitted at a time to limit GPU memory use.
Use one Uvicorn worker: multiple workers load separate models. Inference runs in
a worker thread, so health and WebSocket receive remain responsive. Failed CUDA
loading, missing DLLs and insufficient memory are reported; the service does not
silently change compute devices. For CPU testing set `WHISPER_DEVICE=cpu` and
`WHISPER_COMPUTE_TYPE=int8` together.

## Protocol and privacy

`GET /health` reports model/device availability, busy state and summary support.
`WS /ws/transcribe` receives:

```json
{"type":"start","sample_rate":16000,"channels":1,"format":"pcm_s16le","language":"auto"}
```

Wait for `{"type":"ready","sample_rate":16000}` before sending binary PCM.
Each binary frame must contain complete little-endian signed 16-bit samples,
mono, at 16 kHz, with no WAV header and at most 32,000 bytes. Supported language
settings are `auto`, `en`, `ms`, `zh`. Pause by stopping capture; the app sends
`ping` control messages to keep an idle paused session alive. Resume on the same
socket. Paused time is excluded from duration. Stop with `{"type":"stop"}`.

Responses are `partial`, `segment_final`, `metrics`, `completed` and `error`.
Partials replace the provisional tail; finalized segments have monotonically
increasing IDs and timestamps. `completed` contains the authoritative full text.
The final short window is processed even if the recording lasts less than four
seconds. An empty recording completes with empty text.

The first inference normally needs around four seconds of audio plus processing
time. Words behind the overlap horizon are committed using word timestamps and
boundary matching; the remaining hypothesis can change. This is experimental
windowed transcription, not guaranteed instantaneous or error-free recognition.
Audio stays bounded to the window plus at most two seconds of frame/cadence
slack; the receive queue is capped at 15 seconds and rejects overload. Text grows
incrementally. Network failure never triggers automatic replay or source changes.

The server does not write audio or transcript files. The app saves transcript
text only when asked and does not save audio in this new flow. SQLite records are
account scoped and excluded from existing Supabase/Drive backup queues.

`POST /summarize` is an explicit, separate operation. When `SUMMARY_URL` is set,
it forwards `{"text":"..."}` to that service and expects `{"summary":"..."}`.
Use your own local summarisation model endpoint. Whisper remains speech
recognition only. No cloud summariser is selected by default.

## Testing and FYP evaluation

```powershell
.\.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
.\.venv\Scripts\python.exe -m pytest -q
```

Tests use a fake inference engine so they do not download a model or require a
GPU. They cover protocol validation, short/empty recordings, stable segments,
overlap, Chinese text, bounded long-session buffers, overload, model failure,
concurrent sessions, authentication and health responsiveness during inference.

Replay a consented, separately recorded WAV at capture speed against the running
server. This is opt-in and writes the transcript and timing events to your chosen
output file:

```powershell
.\.venv\Scripts\python.exe evaluate.py --audio sample.wav --reference reference.txt --source phone --language en --output result.json
```

Use equivalent scripts and distances for `--source glasses`, `--language ms` and
`--language zh`. `auto` also needs its own evaluation. Scores are normalized,
case-insensitive WER and CER with punctuation removed; Chinese should primarily
use CER because space-delimited WER is not meaningful without a segmentation
convention. The script records inference times and median/95th percentile delay
from a finalized word's timestamp to receipt. Replay timings do not measure
physical microphone/Bluetooth acquisition latency. Compare those separately with
a synchronized reference clock. Record GPU memory separately with:

```powershell
nvidia-smi --query-gpu=timestamp,name,memory.used,utilization.gpu --format=csv -l 1
```

For each source and language test quiet/noisy speech, short clips, pauses,
disconnects, Bluetooth attachments, backgrounding, and 30–60 minute lectures.
Use the same speaker/script/distance conditions and report measured results;
automated logic tests are not an accuracy or hardware benchmark.

References: [faster-whisper](https://github.com/SYSTRAN/faster-whisper),
[NVIDIA Windows cuDNN 9.5 installation](https://docs.nvidia.com/deeplearning/cudnn/backend/v9.5.1/installation/windows.html).
