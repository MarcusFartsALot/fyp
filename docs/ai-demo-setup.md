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

See the [Tailscale quickstart](https://tailscale.com/docs/how-to/quickstart), [Tailscale Serve guide](https://tailscale.com/docs/features/tailscale-serve), and [plan limits](https://tailscale.com/pricing). Inference and model storage stay on the host computer.

## Developer-only routing file

The real file is `config/ai-notes.json` and Git ignores it. Qwen, Whisper and BART share this file. See [model setup and host switching](ai-models.md). The committable template is `config/ai-notes.example.json` and contains placeholders only.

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

The routing file has three service settings:

```json
{
  "AI_NOTES_API_URLS": "https://your-pc.your-tailnet.ts.net/,https://your-laptop.your-tailnet.ts.net/",
  "WHISPER_API_URLS": "https://your-pc.your-tailnet.ts.net/",
  "BART_API_URL": "https://your-pc.your-tailnet.ts.net/"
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

On Android, a normal Android Studio run or `flutter build apk` also packages the host list from `config/ai-notes.json`. An explicit Dart define still takes precedence. After adding or changing a host, build and install the APK again so the phone gets the new list.

Changing this file affects the next build. It is not remote configuration. If both addresses were included before installation, that APK can use either machine without asking the user anything. Adding a brand-new host later requires rebuilding and updating the app. Previously saved in-app addresses are no longer read, so an old preference cannot override the build's routing.

## How automatic host selection works

Before any model job is created, the app probes the configured hosts in parallel using authenticated `/v1/health` requests. The first compatible response wins, pending probes are closed and only that host receives the OCR texts. Probes are bounded rather than waiting indefinitely for a sleeping machine.

The selected host stays fixed throughout the job, polling and retries. Work is never silently submitted to a second host midway through generation. If the host goes offline after submission, cancel and start a new request once an approved host is ready. This avoids duplicate generation on two independent servers.

The names PrimaryUrl/BackupUrl establish the configured address list, not a hardware-performance ranking. If both servers are running, whichever health response arrives first can win. For a predictable laptop-only presentation, run only the laptop AI server or configure only its address. A fast health response does not benchmark model speed.

The Check action shows Tailscale status, the local Windows AI server, and each configured private HTTPS route separately. HTTP 401 is expected for this unauthenticated check. It confirms the request reached the sign-in gate. To check the model itself, generate notes from one image while signed into the app.

## Before running the AI demo

1. Connect the model computer and the phone to the same Tailscale network. On the Windows host, run `./tools/ai-notes.ps1 -Action Start` from the FYP project. Keep the terminal open and the computer awake.
2. From the Flutter project folder, run `./tools/ai-notes.ps1 -Action Check`. A reachable result means the private URL reaches FastAPI and the server is asking for sign-in.
3. Build and install once with Android Studio, or use `./tools/ai-notes.ps1 -Action Build -Mode debug` and transfer the APK to the phone. You can unplug after installation. To verify the wireless route from the phone, open the configured host's `/v1/health` in its browser. The `sign_in_required` response means the phone reached J&M Notes.
4. Sign in, open a test document and generate study notes from a clear image. For a mixed-source demo, also start Whisper, record a clip and check the numbered sources before generating. Open the result in **Summarized Notes**.
5. To verify capture-history sync, tap **Add to document**, then sync the document. Check that the document has a session, a linked image row and a structured note. Use the image row's `storage_path` to find its file in the private `image-captures` bucket.

| Message or symptom | What to check |
| --- | --- |
| **AI notes isn’t set up in this app version** | The build has no valid AI service address. Verify `config/ai-notes.json`, then rebuild or run with the command above. |
| **Could not reach AI notes** | Check Tailscale on both devices and try the health URL from the phone. If the phone browser works, verify that J&M Notes is included in Android Tailscale's app-based split tunneling. If private HTTPS fails, run `tailscale serve status` on the model host. |
| **The AI service is temporarily unavailable** | The private route returned an upstream error. Run the Check action and start the AI server if the local check fails. |
| **Sign in again to create your notes** | The server responded and rejected the app session. Sign in again before retrying. |
| Generation starts and then fails | Check the model server's console for errors loading the local model, adapter or source checker. Try a clear image with readable text to verify the OCR input. |
| **More detail needed** | Add an image with clearer text or a recording with more detail, then generate again. The source selection stays open. |
| Notes appear in the editor but Supabase history has not appeared | Confirm the app's sync setting and internet connection. With automatic sync off, run manual sync for the document's location. |

Qwen summarizes image and audio text through FastAPI. Whisper transcribes audio. BART is used for **AI Comparison**.

## Switching to the MacBook Air

1. Copy the **JM Notes AI - MacBook M4 All Models** bundle to the Mac and follow its `START_HERE.md`. It contains the selected v7 model in an Apple Silicon-compatible format. Sign into the same Tailscale network as the phone.
2. Run `bash start-mac.sh` on the Mac. In another Mac terminal, enable private HTTPS and copy the URL from Serve:

```sh
tailscale serve --bg http://127.0.0.1:8765
tailscale serve status
```

3. On the Windows build PC, add the Mac as a second approved host. With both addresses built into one APK, you can switch computers by keeping the intended AI server running.

```powershell
.\tools\ai-notes.ps1 -Action Configure -BackupUrl 'https://your-mac.your-tailnet.ts.net/'
.\tools\ai-notes.ps1 -Action Check
.\tools\ai-notes.ps1 -Action Build -Mode debug
```

4. Install the updated APK once and test one clear image with the phone on mobile data and Tailscale connected. Keep the chosen computer awake, online, and running its AI server during the demo.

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
| `config/ai-notes.json` | Real developer-only addresses, ignored by Git |
| `config/ai-notes.example.json` | Safe template for teammates |
| `tools/ai-notes.ps1` | Start the Windows server, diagnose connectivity, configure, run and build |
| `lib/config/ai_notes_config.dart` | Compile-time endpoint parsing |
| `lib/services/ai_notes_connection.dart` | Bounded host selection and cleanup |
| `lib/services/ai_notes_client.dart` | Authenticated jobs bound to the selected host |

Use `git check-ignore -v config/ai-notes.json` to verify exclusion. Nothing in the app UI lets an end user edit or add model hosts.
