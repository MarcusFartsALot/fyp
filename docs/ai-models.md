# AI models and comparison

## Current setup

The app reads model addresses from `config/ai-notes.json`. This file is ignored by Git and contains only private HTTPS addresses. The team shares `config/ai-notes.example.json` as the template.

| Component | Location or route |
| --- | --- |
| Android app and endpoint template | FYP project |
| Qwen runtime | Desktop → FYP LLM Lab → `api` |
| BART server, Python environment, weights, and comparison judge | Desktop → FYP LLM Lab → `BART` |
| Qwen on the Windows PC | Private Tailscale root route → `127.0.0.1:8765` |
| Personal BART on the Windows PC | Private Tailscale `/bart` route → `127.0.0.1:8001` |

This PC's app config currently points BART to this Windows PC. Qwen keeps its existing host list. Creating a new recording transcript uses the team's Whisper connection. Comparing an image or a recording with a saved transcript does not require Whisper to run.

## Run on the Windows PC

From the FYP folder, open separate PowerShell terminals for the two models you need.

```powershell
.\tools\ai-notes.ps1 -Action Start
.\tools\ai-notes.ps1 -Action StartBart
```

Use the first command for Qwen and the second for BART. Keep each model's terminal open. Sign in to Tailscale on the phone with the same account as the personal BART PC. Open a third terminal to verify the routes.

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

| Use this BART host | Set `BART_API_URL` to |
| --- | --- |
| Your own PC | Its private base address, such as `"https://your-pc.your-tailnet.ts.net/"`. `ConfigureBart` fills this in for the current PC. |
| The teammate's host configured for team audio | `""`. The app gets the teammate's BART address and short-lived access ticket from the existing team audio connection. The configured teammate must run their BART service. |

Use the base address with no `/bart` suffix. The app adds that path. An explicit URL uses Tailscale identity and needs the host to allow your account. The team audio route uses its existing ticket configuration.

Run `.\tools\ai-notes.ps1 -Action Validate` to see which mode the config selects. After changing the address, rebuild and install the app with `.\tools\ai-notes.ps1 -Action Run`. The installed app uses the addresses packaged at build time. Moving the server folder on the same PC keeps its existing Tailscale address.

## Move Qwen and BART to another computer

Extract the matching **JM Notes AI** ZIP and open the `START_HERE.md` inside it. Both ZIPs contain the Qwen v7 model, BART and the SmolLM2 comparison judge. The setup scripts install Python dependencies on the target computer.

| ZIP | Run after extracting |
| --- | --- |
| **MacBook M4 Dual Model** | Run `bash setup-mac.sh` once. Start `bash start-mac.sh` for Qwen and `bash start-bart-mac.sh` for BART in separate terminals. |
| **Windows CUDA Dual Model** | Run `.\setup-windows.ps1` once. Start `.\start-windows.ps1 -Service Qwen` and `.\start-windows.ps1 -Service BART` in separate PowerShell terminals. |

Qwen uses the bundled Apple Silicon llama.cpp runtime and Metal on the Mac. On Windows it uses CUDA 12.8 and a compatible NVIDIA GPU. BART and the judge run on the CPU in both bundles.

On the new host, expose the Qwen root and BART route through private Tailscale Serve.

```sh
tailscale serve --bg http://127.0.0.1:8765
tailscale serve --bg --set-path=/bart http://127.0.0.1:8001
tailscale serve status
```

When both models move together, edit both entries in `config/ai-notes.json` and use that machine's private HTTPS base address. The app adds the service paths.

```json
{
  "AI_NOTES_API_URLS": "https://your-mac.your-tailnet.ts.net/",
  "BART_API_URL": "https://your-mac.your-tailnet.ts.net/"
}
```

Build and install the app again, then connect the phone to Tailscale with the same account as the host. Qwen still needs internet to verify app sign-in. Sign-in uses the project public client key included in the bundle. [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve), [PyTorch CUDA setup](https://pytorch.org/get-started/previous-versions/)

## Read the comparison

Open **AI summarize → Comparison** and choose images or a saved transcript. Qwen and BART receive the same text. The score table puts Qwen on the left and BART on the right and highlights the higher score for each criterion. The generated summaries are below it. **Judge’s notes** shows the judge's reasons and **How scores are calculated** explains the rubric.

SmolLM2-1.7B-Instruct reviews each summary against the source with the model names hidden. The app uses a custom rubric informed by summarization evaluation research.

| Criterion | Weight | What the judge checks |
| --- | --- | --- |
| Source consistency | 40% | Claims agree with the source |
| Coverage | 30% | Important points and caveats are present |
| Clarity | 20% | The notes are easy to follow |
| Concision | 10% | The notes avoid repetition and unnecessary detail |

Each criterion is out of 5. The weighted total is out of 10. Equal totals can come from different criterion scores. A single comparison describes the current input and judge assessment.

Research and model documentation. [SummEval](https://aclanthology.org/2021.tacl-1.24/), [G-Eval](https://aclanthology.org/2023.emnlp-main.153/), [LLM-as-a-judge](https://arxiv.org/abs/2306.05685), [SmolLM2 model card](https://huggingface.co/HuggingFaceTB/SmolLM2-1.7B-Instruct)

## Cleanup and archive

The project's `.local` folder has no runtime dependencies and remains Git-ignored for temporary work. Research material now lives in **Desktop → FYP LLM Lab → experiments → FYP archive**.

| Archived item | Purpose |
| --- | --- |
| `adaptive-notes` | Earlier summarization experiments and results |
| `lecture-notes-trial`, `study-notes-trial`, `workshop-ocr-trial` | Training comparisons and earlier adapters for FYP evidence |
| `ocr-benchmark` | ML Kit and Paddle OCR comparison samples and scores |
| `report` | Revised report document and PDF preview |

The old comparison-only Python packages, incomplete Mac transfer staging, and temporary report-review extracts were removed from `.local`. The complete MacBook transfer ZIP remains on the Desktop.
