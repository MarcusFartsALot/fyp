# AI models and comparison

## Current setup

The app reads model addresses from `config/ai-notes.json`. This file is ignored by Git and contains only private HTTPS addresses. The team shares `config/ai-notes.example.json` as the template.

| Component | Location or route |
| --- | --- |
| Android app and endpoint template | FYP project |
| Qwen server, cache and trained adapter | `JM Notes AI/Qwen` |
| Whisper transcription service and platform model caches | `JM Notes AI/Whisper` |
| BART server, weights and comparison judge | `JM Notes AI/BART` |
| Qwen on the Windows PC | Private Tailscale root route → `127.0.0.1:8765` |
| Personal BART on the Windows PC | Private Tailscale `/bart` route → `127.0.0.1:8001` |
| Personal Whisper on the Windows PC | Private Tailscale `/whisper` route → `127.0.0.1:8000` |

The app can combine ML Kit text and Whisper transcripts in one Qwen request. BART is available through **AI Comparison**. The app saves generated notes for review and queues capture history when the user adds the result to the document.

## Run on the Windows PC

Run `setup-windows.ps1` from the extracted Windows bundle first. From the FYP folder, open separate PowerShell terminals for the services you need.

```powershell
.\tools\ai-notes.ps1 -Action Start
.\tools\ai-notes.ps1 -Action StartWhisper
.\tools\ai-notes.ps1 -Action StartBart
```

Start Qwen for normal image and audio summaries. Start Whisper for new transcriptions and BART for comparison. Keep their terminals open. Sign in to Tailscale on the phone with the same account as the personal host.

On your Windows Desktop, the helper looks for **JM Notes AI Library/JM Notes AI** first, then **JM Notes AI**. Add `-ModelDirectory 'D:\path\to\JM Notes AI'` to a start command if you extracted the bundle elsewhere. You can also run `start-windows.ps1 -Service Qwen` from inside the bundle and substitute `Whisper` or `BART` for the other services.

```powershell
.\tools\ai-notes.ps1 -Action Check
```

On a new BART host, set up the private proxy once and configure the app with that host's Tailscale address.

```powershell
tailscale serve --bg --set-path=/bart http://127.0.0.1:8001
.\tools\ai-notes.ps1 -Action ConfigureBart
```

## Switch BART with one line

Edit only `BART_API_URL` in `config/ai-notes.json`.

List up to three private HTTPS base addresses in one string, in preference order.

```json
{
  "BART_API_URL": "https://your-mac.your-tailnet.ts.net/,https://your-pc.your-tailnet.ts.net/"
}
```

Keep the other config entries and rebuild the Android app after changing the list. The app adds the `/bart` path.

| Use this BART host | Set `BART_API_URL` to |
| --- | --- |
| Your own PC | Its private base address, such as `"https://your-pc.your-tailnet.ts.net/"`. `ConfigureBart` fills this in for the current PC. |
| The teammate's host configured for team audio | `""`. The app gets the teammate's BART address and short-lived access ticket from the existing team audio connection. The configured teammate must run their BART service. |

Use the base address with no `/bart` suffix. The app adds that path. An explicit URL uses Tailscale identity and needs the host to allow your account. The team audio route uses its existing ticket configuration.

Run `.\tools\ai-notes.ps1 -Action Validate` to see which mode the config selects. After changing the address, rebuild and install the app with `.\tools\ai-notes.ps1 -Action Run`. The installed app uses the addresses packaged at build time. Moving the server folder on the same PC keeps its existing Tailscale address.

## Move the services to another computer

Extract the matching **All Models** ZIP and open `START_HERE.md`. Both ZIPs contain separate Qwen, Whisper and BART folders, including the required model weights. The setup scripts install Python dependencies on the target.

| ZIP | Run after extracting |
| --- | --- |
| **MacBook M4 All Models** | Run `bash setup-mac.sh` once. Start `bash start-mac.sh`, `bash start-whisper-mac.sh` and optionally `bash start-bart-mac.sh` in separate terminals. |
| **Windows CUDA All Models** | Run `.\setup-windows.ps1` once. Start `.\start-windows.ps1 -Service Qwen`, `.\start-windows.ps1 -Service Whisper` and optionally `.\start-windows.ps1 -Service BART`. |

Qwen uses the bundled Apple Silicon llama.cpp runtime and Metal on the Mac. Whisper uses MLX on Apple Silicon and faster-whisper on Windows. The Windows inference services use CUDA 12.8 on a compatible NVIDIA GPU. BART and the judge use CPU in both bundles. The Mac setup uses Python 3.13 for Qwen/BART and Python 3.12 for Whisper.

On the new host, expose the Qwen root and BART route through private Tailscale Serve.

```sh
tailscale serve --bg http://127.0.0.1:8765
tailscale serve --bg --set-path=/bart http://127.0.0.1:8001
tailscale serve --bg --set-path=/whisper http://127.0.0.1:8000
tailscale serve status
```

Set each entry in `config/ai-notes.json` to the relevant machine's private HTTPS base address. Qwen and Whisper each accept up to three comma-separated hosts. The app adds the service paths. An empty `WHISPER_API_URLS` uses the existing team transcription ticket route.

```json
{
  "AI_NOTES_API_URLS": "https://your-mac.your-tailnet.ts.net/",
  "BART_API_URL": "https://your-mac.your-tailnet.ts.net/",
  "WHISPER_API_URLS": "https://your-mac.your-tailnet.ts.net/"
}
```

Build and install the app again, then connect the phone to Tailscale with the same account as the host. Qwen still needs internet to verify app sign-in. Sign-in uses the project public client key included in the bundle. [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve), [PyTorch CUDA setup](https://pytorch.org/get-started/previous-versions/)

## Read the comparison

The BART API health check confirms routing. The judge loads separate SmolLM2 weights on its first evaluation and scores the two summaries in sequence on CPU. If scoring stalls, run this from a device signed into the allowed Tailscale account. Use the Mac's actual private address.

```sh
HOST=https://your-mac.your-tailnet.ts.net
curl --fail-with-body --max-time 10 "$HOST/bart/health"
curl --fail-with-body --max-time 210 -w '\nHTTP %{http_code} in %{time_total}s\n' \
  -H 'Content-Type: application/json' \
  -d '{"source":"The team tests each release before publishing.","bart":"The team tests before publishing.","qwen":"Each release is tested before publication."}' \
  "$HOST/bart/comparison-judge"
```

Check the BART terminal while the second command runs. If health succeeds and the judge fails, check for missing model weights, a model download, memory pressure, or a scoring error shown in that terminal. A 404 from the judge endpoint indicates that the running server needs the comparison-enabled BART bundle or that the proxy route needs correction. After three minutes without a scoring response the phone shows an error and keeps both summaries for **Retry evaluation**. The server may still be finishing the previous evaluation.

Open **Summarize Notes → AI Comparison** and choose images or saved transcripts. Qwen and BART receive the same text. The score table puts Qwen on the left and BART on the right and highlights the higher score for each criterion. The generated summaries are below it. **Judge’s notes** shows the judge's reasons and **How scores are calculated** explains the rubric.

SmolLM2-1.7B-Instruct reviews each summary against the source with the model names hidden. The app uses a custom rubric informed by summarization evaluation research.

| Criterion | Weight | What the judge checks |
| --- | --- | --- |
| Source consistency | 40% | Claims agree with the source |
| Coverage | 30% | Important points and caveats are present |
| Clarity | 20% | The notes are easy to follow |
| Concision | 10% | The notes avoid repetition and unnecessary detail |

Each criterion is out of 5. The weighted total is out of 10. Equal totals can come from different criterion scores. A single comparison describes the current input and judge assessment.

Research and model documentation. [SummEval](https://aclanthology.org/2021.tacl-1.24/), [G-Eval](https://aclanthology.org/2023.emnlp-main.153/), [LLM-as-a-judge](https://arxiv.org/abs/2306.05685), [SmolLM2 model card](https://huggingface.co/HuggingFaceTB/SmolLM2-1.7B-Instruct)

## Evaluate Whisper

Both All Models ZIPs include the original `Whisper/evaluate.py` from the supplied MacWisper folder. It replays a WAV recording against a running Whisper server and compares the output with a human reference transcript. It reports word error rate, character error rate and transcription timing. Run the script with `--help` using the installed Whisper Python environment to see the arguments.

This script measures results. The supplied folder contains no fine-tuning code or custom training checkpoint. Its existing streaming logic and MLX decoding options are preserved in the transferred server. The Windows backend uses faster-whisper with voice activity detection enabled.

## Cleanup and archive

Model files and research artifacts are kept outside the app repository. The Windows bundle stores research material under `experiments/FYP archive`.

| Archived item | Purpose |
| --- | --- |
| `adaptive-notes` | Earlier summarization experiments and results |
| `lecture-notes-trial`, `study-notes-trial`, `workshop-ocr-trial` | Training comparisons and earlier adapters for FYP evidence |
| `ocr-benchmark` | ML Kit and Paddle OCR comparison samples and scores |
| `report` | Revised report document and PDF preview |

The old comparison-only Python packages, incomplete Mac transfer staging, and temporary report-review extracts were removed from `.local`. The full Windows and Mac transfer ZIPs can be stored in **JM Notes AI Library** outside the repository.
