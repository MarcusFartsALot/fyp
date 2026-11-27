# AI study notes

The **Summarize Notes** menu is shared by Text Docs, Notebooks and Quick Notes. **Generate Study Notes** accepts images and recordings in one selection. **AI Comparison** runs shared text through Qwen and BART. **Image to text** is the standalone crop-and-review tool.

## Compare BART and Qwen

Open **Summarize Notes → AI Comparison** in a document. Select **From images** to use
the existing camera, gallery, or glasses image flow and ML Kit OCR. Select
**From recordings** to use the saved Whisper transcripts in that document. If the
recording has no transcript yet, create one through **Audio**
with the Whisper service running.

Review the shared source text, then tap **Run comparison**. Both models receive
the same source. The score table puts Qwen on the left and BART on the right.
It shows criterion scores out of 5 and a weighted total out of 10. Equal
totals apply to the current source and can result from different criterion
scores. The two summary texts appear separately below the table. Use a shorter source if the complete text and
summary exceed the judge's context window. Keep both model services running
and restart BART after updating the [BART host](ai-models.md).

SmolLM2-1.7B-Instruct grades each summary independently against the same source
and rubric, with candidate names hidden. **How scores are calculated** in the
app links to the evaluation research. The backend implements a custom
study-note rubric. Source consistency (faithfulness, 40%) follows the idea of
factual agreement with the source. Coverage (30%) and concision (10%) assess
which important details are retained and whether the summary repeats them.
Clarity (20%) assesses readability and organization. The published studies
provide evaluation concepts. The app uses its own weights, prompt and local
judge. [SummEval](https://aclanthology.org/2021.tacl-1.24/),
[G-Eval](https://aclanthology.org/2023.emnlp-main.153/),
[LLM-as-a-judge research](https://arxiv.org/abs/2306.05685),
[Judge model](https://huggingface.co/HuggingFaceTB/SmolLM2-1.7B-Instruct)

## Generating notes from images and recordings

1. From the FYP project, run `./tools/ai-notes.ps1 -Action Start` and keep the PC awake
2. Connect the phone and PC to the same Tailscale tailnet. If the app cannot reach AI notes, run `./tools/ai-notes.ps1 -Action Check` in a second terminal
3. Open a document, tap sparkle, then **Generate Study Notes**
4. Add images from **Gallery**, **Camera** or **Glasses**, and select recordings in the order you want the summarizer to read them. **Add audio** opens the recorder and queues each new clip when you finish recording.
5. The numbers on the image thumbnails and recording rows show their shared selection order. Tap either type to deselect it, or tap it again to put it last. Tap **Generate Study Notes** when the numbers match your preferred order.

The normal generation screen shows one looping writing animation and **Creating your notes**. It does not display infrastructure names, model/OCR stages or fake percentages. Cancel stays available. Reduced motion is respected. The animation introduces no minimum wait and remains visible during the outgoing fade so the selection screen does not flash after saving.

Successful results are saved in **Summarized Notes**. Use **Add to document** to insert a result. Text Docs append formatted headings, lists and text below existing content. Notebooks and Quick Notes let you choose a page and use new sheets for overflow. Job IDs protect retries from duplicate insertion.

If the input has too little usable text, **More detail needed** opens with a **Back to sources** button. The current selection stays available to edit. Brief factual input can receive one automatic retry when Qwen explicitly reports insufficient material. An insufficient result stays out of saved notes.

Start with 1–3 clear English images. The model produces English notes. Unclear handwriting, other languages, equations and diagrams need separate evaluation. Good OCR and source checks do not guarantee a correct summary.

## Pipeline

```text
Images -> accepted image regions and on-device ML Kit text
Recordings -> saved or newly generated Whisper transcripts
  -> shared selection order
  -> authenticated REST/JSON over private Tailscale HTTPS
  -> existing trained Qwen3-4B adapter and source checker on PC
  -> formatted notes
  -> saved summary for the originating document
  -> optional document insertion and capture-history sync
```

ML Kit detects text regions and recognizes their words in one pass. The same
reader supplies scan review and AI image input, preserving ML Kit's text,
line breaks and block order. The AI request and capture history receive the
same text. Qwen structures the generated notes on the PC.
[ML Kit text recognition](https://developers.google.com/ml-kit/vision/text-recognition/v2)

See the [OCR comparison](ocr-comparison.md) for the recognition and
section-grouping results.

Long inputs are partitioned without silent truncation. Small image texts are packed together to reduce model calls. When several batches are required, checked notes are assembled in source order, without a second generative synthesis pass. Overlapping topics can therefore repeat between batches. Charts and non-text visual meaning are not inferred.

## Wireless setup

The model addresses are in the Git-ignored `config/ai-notes.json` file and are supplied at build time. Before a Qwen job starts, it chooses an available approved host and keeps that host for the entire request. `BART_API_URL` accepts up to three comma-separated private HTTPS addresses in preference order. BART summary and scoring requests try the next configured host if the previous one is unreachable or returns an unavailable route. [Model setup and host switching](ai-models.md)

Use `tools/ai-notes.ps1` to configure, validate, check, run or build. See [ai-demo-setup.md](ai-demo-setup.md) for exact PC/laptop migration steps, required services, free-plan details and security boundaries. No real private hostname belongs in the committable guide or example.

## Audio handoff for teammates

Recordings and transcripts belong to their originating document.

| File | Responsibility |
| --- | --- |
| `lib/widgets/pages/ai_notes_flow.dart` | Select images and recordings, transcribe missing clips and submit ordered text |
| `lib/widgets/notebook/notebook_ai_sheet.dart` | Select saved transcripts for Comparison |
| `lib/services/bart_comparison_service.dart` | BART summary and judge calls used by Comparison |
| `lib/services/notebook_audio_storage.dart` | Document-scoped recording and transcript storage |

The accepted result passes through the same owner-checked document insertion callbacks as image notes. Qwen summarizes normal recording transcripts. BART supplies the comparison baseline. Configured Whisper hosts handle transcription. An empty Whisper or BART setting uses the respective team audio ticket route.

## Supabase capture history

When AI notes are added to a document, SQLite saves the document content and queues one capture session in the same transaction. The app uploads that history after the parent document syncs. Automatic sync follows the account's sync setting. A manual sync includes capture history for the selected documents.

| Destination | Saved data |
| --- | --- |
| `capture_sessions` | Originating document, device type and session times |
| `image_captures` | Source order, camera/gallery/glasses origin, image metadata and OCR text |
| `audio_captures` | Source order, recording size, duration and file reference |
| `structured_notes` | Session link, raw output, formatted content, version and available model metadata |
| Private Storage buckets `image-captures` and `audio-captures` | Source files under `owner/document/session/source` |

Uploads retry using the same IDs and object paths. After Supabase confirms the note, the app removes its local upload copies. Cancelling before saving leaves the gallery originals and saved recordings intact and queues no capture history.

The audio transcript stays with its local recording. The live audio capture table has no column for transcript text.

### Deletion and retention

| Action | Current behavior |
| --- | --- |
| Move a document to Trash | The document stays restorable. The structured note, session and source files remain in Supabase. |
| Permanently delete a document | The app removes its uploaded files and deletes the `pages` row. The database's cascading relationships remove the structured note and the capture rows. |
| Edit or erase the generated text inside a document | This edits the document. The structured note remains a record of the generation. |

To keep image capture logs after permanent document deletion, the session needs an account owner that remains available once its document is gone. A proposed migration would add an owner to `capture_sessions`, keep existing session and image IDs, and change their document links so the logs can survive without the document. The generated note would still be deleted with the document. The app would also stop removing the retained image file on document deletion. This change requires approval before any table or column is edited.

Deleting only a `structured_notes` row while the document remains can already leave its session, image rows and files intact. The editor currently has no separate action to delete an individual AI history record.

To review a synced image now, look up its `image_captures` row and open its `storage_path` in the private `image-captures` bucket. The path is an object key under `owner/document/session/source`. The dashboard can inspect the file with project access.

The upload code is in `lib/repositories/capture_history_repository.dart`. The migration and ownership policies are in `supabase/migrations/20261106141829_ai_capture_history.sql`.

## Flutter code map

| File | Responsibility |
| --- | --- |
| `lib/widgets/pages/ai_notes_flow.dart` | Shared source menu, photo acquisition, audio handoff, cancellation and automatic save orchestration |
| `lib/widgets/pages/ai_notes_presentation.dart` | Source controls, image previews and vector writing animation |
| `lib/services/ai_image_batch.dart` | Owned image cache, limits and whole-image ML Kit OCR |
| `lib/services/ai_notes_client.dart` | Account-bound jobs, polling, retry identity, cancellation and user-facing errors |
| `lib/config/ai_notes_config.dart` | Validated compile-time private host list |
| `lib/services/ai_notes_connection.dart` | Bounded selection before submitting a job |
| `lib/data/ai_notes.dart` | Markdown parsing and Quill formatting |
| `lib/services/ai_notes_canvas_layout.dart` | Paginated movable canvas text boxes |
| `lib/providers/ai_notes_provider.dart` | Current account/session wiring |
| `lib/screens/pages/textdoc/textdoc_editor_screen.dart` | Text Doc append and serialized autosave |
| `lib/screens/pages/notebooks/notebooks_editor_screen.dart` | Notebook and Quick Note insertion |
| `lib/local/local_database.dart` | Owner-checked atomic canvas-page append |

## Desktop backend

Qwen backend files and weights are in `JM Notes AI/Qwen` in the external model bundle. BART and Whisper occupy sibling folders.

| Lab path | Responsibility |
| --- | --- |
| `api/run_server.py` | Windows Qwen entry point called by the bundle's `start-windows.ps1` |
| `api/app.py` | Validated REST endpoints |
| `api/auth.py` | Verify bearer sessions through Supabase Auth |
| `api/jobs.py` | Queue, ownership, idempotency, expiry and cancellation |
| `api/engine.py` | Input partitioning, model calls and checked output |
| `training/study_notes/notes_runtime.py` | Existing model runtime with cooperative generation cancellation |

Server-local configuration contains the existing Supabase URL/public client key. Every request requires a verified session. No service-role key is embedded in Flutter. Source images are not uploaded to the PC.

All REST endpoints require `Authorization: Bearer <current Supabase access token>`:

| Method | Endpoint | Purpose |
| --- | --- | --- |
| GET | `/v1/health` | Compatibility and authentication check |
| POST | `/v1/jobs` | Ordered source texts, document UUID and request UUID |
| GET | `/v1/jobs/{job_id}` | Stage/counts and completed result |
| DELETE | `/v1/jobs/{job_id}` | Cancel/release an owned job |
| DELETE | `/v1/requests/{request_id}` | Cancel even if the create response was lost |

Returned job/document IDs and source count must match before insertion. The server derives account ownership from verified Auth. It does not write documents directly; the phone rechecks its account and saves through the existing repositories.

## Limits and recovery

- Up to 20 selected images and recordings combined. Images have a 25 MB limit each and a 200 MB combined limit.
- The request can contain up to 20 text parts, with limits of 40,000 UTF-16 code units per part and 180,000 total. Long source texts can be split into multiple parts.
- One GPU worker, four active jobs overall and two per account
- Short HTTP requests with background model jobs, rather than one long HTTP response
- Completed/cancelled results expire after 20 minutes; abandoned active work is cancelled after 30 minutes
- Cancellation prevents late insertion and asks the PC to stop; native OCR/model loading/source checking may finish their current operation first
- Phone-owned copies are removed after reads finish; gallery originals remain untouched
- Abandoned workspaces older than one day are reclaimed when a new batch is created
- Killed app/server processes do not durably resume jobs or insert results automatically on restart
- Retry polls the same known job; a lost create response reuses its request UUID
- Save failures allow saving again without regenerating or duplicating notes

Keep the generation screen open for this foreground prototype. The first request loads the models. One saved OCR smoke sample took approximately 43 seconds including cold startup; this is a single measurement, not a latency or accuracy guarantee.

## Validation

```powershell
flutter analyze --no-pub
flutter test --no-pub test/ai_notes_connection_test.dart test/ai_notes_test.dart test/ai_notes_presentation_test.dart test/textdoc_redesign_test.dart test/notebook_editor_regression_test.dart
```

Use a test document for live generation. Check both input orders, insufficient-source feedback, cancellation, and reopening saved results.
