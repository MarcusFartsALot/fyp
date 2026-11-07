# Private AI demo setup

The phone never asks the user for a server address. A developer configures approved model hosts before building the app. REST/JSON remains the API protocol; Tailscale supplies a private network and HTTPS. The PC or laptop still runs the server, so paid cloud hosting is not required for this prototype.

## What has to be running

| Device/service | Required state |
| --- | --- |
| Android phone | Internet access, Tailscale connected, signed into J&M Notes |
| Active PC/laptop | Internet access, Tailscale connected, awake, AI server running |
| Tailscale network | Both devices in the same tailnet, with access to the model host on HTTPS port 443 |
| Model host software | Compatible model/runtime, adapter, source checker, offline cache and Python dependencies |
| Supabase Auth | Reachable from the model host so the server can verify the app user's session |

The phone and computer do **not** need the same Wi-Fi. A phone on mobile data and a laptop on Wi-Fi can communicate through Tailscale. A hotspot is also suitable. Both still need a working internet connection for this implementation. No USB cable, exit node or router port forwarding is needed for generation. If a venue blocks VPN traffic, test a phone hotspot before the presentation.

Do not give other people your account password. Your own devices can use your account; teammates should be invited into the same tailnet with their own accounts and appropriate access rules.

Sources: [Tailscale quickstart](https://tailscale.com/docs/how-to/quickstart), [Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve). Tailscale currently offers a free Personal plan with up to six users; check eligibility and current limits before the demo: [official pricing](https://tailscale.com/pricing). Tailscale provides connectivity, not model compute or model storage.

## Developer-only routing file

The real file is `.local/ai-notes.json`. The whole `.local/` directory is ignored by Git. The committable template is `config/ai-notes.example.json` and contains placeholders only.

From the FYP repository, configure the current PC automatically using its Tailscale hostname:

```powershell
.\tools\ai-notes.ps1 -Action Configure
.\tools\ai-notes.ps1 -Action Validate
.\tools\ai-notes.ps1 -Action Check
```

To configure both machines, use their actual URLs from `tailscale serve status`:

```powershell
.\tools\ai-notes.ps1 -Action Configure `
  -PrimaryUrl 'https://your-pc.your-tailnet.ts.net/' `
  -BackupUrl 'https://your-laptop.your-tailnet.ts.net/'
```

The resulting local file has one setting:

```json
{
  "AI_NOTES_API_URLS": "https://your-pc.your-tailnet.ts.net/,https://your-laptop.your-tailnet.ts.net/"
}
```

Only host URLs belong here. Never add passwords, access tokens, Tailscale auth keys or Supabase service-role keys. The helper rejects additional properties. It validates HTTPS Tailscale URLs and supplies the file to Flutter with `--dart-define-from-file`.

Run or build with that file automatically:

```powershell
.\tools\ai-notes.ps1 -Action Run
.\tools\ai-notes.ps1 -Action Build -Mode debug
# For a smoother presentation after testing:
.\tools\ai-notes.ps1 -Action Build -Mode profile
```

Android Studio users can put `--dart-define-from-file=.local/ai-notes.json` in the Flutter run configuration's additional arguments. The existing `.idea/` ignore rule keeps that IDE configuration local. A full rebuild/restart is needed after changing compile-time settings; hot reload does not change these values.

Changing this file affects the next build. It is not remote configuration. If both addresses were included before installation, that APK can use either machine without asking the user anything. Adding a brand-new host later requires rebuilding and updating the app. Previously saved in-app addresses are no longer read, so an old preference cannot override the build's routing.

## How automatic host selection works

Before any model job is created, the app probes the configured hosts in parallel using authenticated `/v1/health` requests. The first compatible response wins, pending probes are closed and only that host receives the OCR texts. Probes are bounded rather than waiting indefinitely for a sleeping machine.

The selected host stays fixed throughout the job, polling and retries. Work is never silently submitted to a second host midway through generation. If the host goes offline after submission, cancel and start a new request once an approved host is ready. This avoids duplicate generation on two independent servers.

The names PrimaryUrl/BackupUrl establish the configured address list, not a hardware-performance ranking. If both servers are running, whichever health response arrives first can win. For a predictable laptop-only presentation, run only the laptop AI server or configure only its address. A fast health response does not benchmark model speed.

The command-line Check action expects HTTP 401 without a token. That confirms private HTTPS reaches an authentication-protected endpoint; it does not prove model readiness. The app performs the signed-in compatibility check. Always complete a real image-to-notes test before presenting.

## Before running the AI demo

1. Connect the model computer and the phone to the same Tailscale network. Keep the computer awake and start `api/Start_AI_Server.ps1` from your local **FYP LLM Lab** folder.
2. From the Flutter project folder, run `./tools/ai-notes.ps1 -Action Check`. A reachable result means the private URL reaches FastAPI and the server is asking for sign-in.
3. Launch with `./tools/ai-notes.ps1 -Action Run`. If using Android Studio, add `--dart-define-from-file=.local/ai-notes.json` to the Flutter run configuration and restart the app. For an APK, use `./tools/ai-notes.ps1 -Action Build -Mode debug` and install the resulting build.
4. Sign in, open a test document and generate AI study notes from one clear image. To verify Supabase, check that the document has a session, a linked image row and a structured note. Use the image row's `storage_path` to find its file in the private `image-captures` bucket.

| Message or symptom | What to check |
| --- | --- |
| **AI notes is unavailable right now** | The app build has no valid AI service address. Verify `.local/ai-notes.json`, then rebuild or run with the command above. This is the issue that occurred during the phone verification. |
| **Could not connect to AI notes** | The address is configured, but the app's signed-in health check failed. Check the phone's Tailscale connection, the model computer, the running FastAPI service and the app's sign-in session. |
| Generation starts and then fails | Check the model server's console for errors loading the local model, adapter or source checker. Try a clear image with readable text to verify the OCR input. |
| Notes appear in the editor but Supabase history has not appeared | Confirm the app's sync setting and internet connection. With automatic sync off, run manual sync for the document's location. |

Image summarization uses the local Qwen model through FastAPI. The audio option uses the team's separate BART service. The image availability message above comes from the Flutter build configuration before any model request, so an Anthropic key is irrelevant to that message.

## Preparing the laptop

1. Install Tailscale and sign into the same tailnet as the demo phone
2. Check that the laptop can run the existing model runtime. It currently uses CUDA/NVIDIA and a 4-bit model; CPU-only laptops need a separately adapted/tested runtime. The current working PC has an 8 GB NVIDIA GPU, which is a tested reference rather than a universal minimum
3. Copy the Desktop `FYP LLM Lab` folder privately, including model cache, trained adapter, source-checker cache, API code and configuration. The Flutter repository alone does not contain these files
4. Recreate the laptop's Python virtual environment and install compatible training/runtime and API dependencies. Do not assume copying the PC's `.venv` works on another machine
5. Update `experiments/cross-domain-v7-2026-11-06/selection.json` so `selected_adapter` points to the laptop's `training/study_notes/runs/cross-domain-v7/adapter` directory. The current record contains an absolute PC path
6. Run `api/Start_AI_Server.ps1` from the copied lab. It derives the lab directory locally and sets the offline model-cache location
7. In a Windows Administrator terminal, configure private HTTPS on that laptop:

```powershell
tailscale serve --bg --yes http://127.0.0.1:8765
tailscale serve status
```

8. Approve HTTPS/Serve setup if Tailscale requests it. Use the **laptop's** resulting `.ts.net` hostname in the local developer config, then rebuild/install the app
9. Keep the laptop awake, the model server running and Tailscale connected on both devices
10. Test one clear image and then cancellation/retry over the network you will use for the presentation

The laptop has its own hostname. Copying the application/model files does not transfer the desktop's Tailscale URL or make a stopped desktop forward to the laptop. Do not register both machines under the same hostname as a workaround.

The first request on a host loads the model. Run a test before presenting so the existing server can retain its model in memory. A laptop with different hardware can have different latency; measure it rather than relying on the PC's timing.

## Security boundaries

- The local file stays out of Git, but a compiled URL can still be recovered from the APK. It is routing information, not a secret or an authentication mechanism
- A signing/debug keystore signs the Android application; it is not the right place to store routing configuration
- Tailscale authenticates devices and its access rules limit which members can reach the model host
- Tailscale Serve terminates HTTPS and forwards to a server bound only to `127.0.0.1:8765`
- Keep Serve private. Do not enable Funnel, public port forwarding or a public `0.0.0.0` listener
- Supabase sessions remain necessary on every API request. Knowing the URL is insufficient to generate or retrieve another account's jobs
- The app uses normal certificate validation and does not follow redirects with its bearer token
- No static shared model password/API key is added to the app or developer routing file
- Inviting additional users to the tailnet is an explicit demo setup step. This prototype is not a public service for arbitrary app downloads

For a future public deployment, ordinary users should not need Tailscale setup. That would require a reachable managed backend and a separate deployment plan; it is outside this budget prototype.

## Files to maintain

| File | Purpose |
| --- | --- |
| `.local/ai-notes.json` | Real developer-only addresses, ignored by Git |
| `config/ai-notes.example.json` | Safe template for teammates |
| `tools/ai-notes.ps1` | Configure, validate, check, run and build |
| `lib/config/ai_notes_config.dart` | Compile-time endpoint parsing |
| `lib/services/ai_notes_connection.dart` | Bounded host selection and cleanup |
| `lib/services/ai_notes_client.dart` | Authenticated jobs bound to the selected host |

Use `git check-ignore -v .local/ai-notes.json` to verify exclusion. Nothing in the app UI lets an end user edit or add model hosts.
