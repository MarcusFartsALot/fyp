# Project guide

Use the [root README](../README.md) to run the app. These guides explain how each feature works. Dated investigation entries record the configuration and results at the time.

## 1. Architecture and data

| Guide | What it explains |
| --- | --- |
| [Project structure](project-structure.md) | Folder responsibilities, document previews and maintenance rules. |
| [Local database](local-database.md) | SQLite storage, schema upgrades and historical annotation recovery. |
| [Document workspace](document-workspace.md) | Document tabs and shared workspace behavior. |

The Flutter interface uses Riverpod providers, repositories and local SQLite storage. Native Android integrations handle glasses, recognition and push delivery. Cloud services and desktop AI are separate integrations; the app is not itself a model host.

## 2. Accounts, library and backup

| Guide | What it explains |
| --- | --- |
| [Authentication](authentication.md) | Login, registration, callbacks, sessions and account ownership. |
| [Google account linking](google-account-linking.md) | Linking/unlinking Google while retaining account continuity. |
| [Home library](home-library.md) | Documents, folders, favourites, Trash and sync behavior. |
| [Library search](library-search.md) | Indexing, text/ink recognition, results and navigation to matches. |
| [Cloud backup](cloud-backup.md) | Google Drive permissions, backups and troubleshooting. |

Local edits flow through the repository and synchronization logic. Supabase manages authentication and cloud data. Google Drive backup is a separate, optional feature; it does not replace Supabase synchronization.

## 3. Editors and capture

| Guide | What it explains |
| --- | --- |
| [Notebook editor](notebook-editor.md) | Handwriting, annotation tools, pages, saving and export. |
| [TextDoc editor](textdoc-editor.md) | Rich text, headings, media and editor interactions. |
| [Glasses capture](glasses-capture.md) | Meta glasses connection, preview, capture, cancellation and file ownership. |
| [Image to text](image-to-text.md) | Camera/gallery/glasses → crop → on-device ML Kit → review/edit → insert. |
| [OCR comparison](ocr-comparison.md) | Recorded ML Kit/Paddle comparison and its sample-specific limits. |

Ordinary OCR lets users correct extracted text before insertion. Google ML Kit is the current recognition engine; the comparison guide is evidence from the earlier investigation, not a second installed OCR pipeline.

## 4. AI and audio

| Guide | What it explains |
| --- | --- |
| [AI study notes](ai-study-notes.md) | Image/audio summary flows, comparison rubric, capture history and retention. |
| [AI models](ai-models.md) | Qwen, Whisper and BART runtimes, startup commands and host switching. |
| [AI demo setup](ai-demo-setup.md) | Required services, Tailscale routing, configuration and demo checks. |
| [Live transcription](live-transcription.md) | Streaming recording, Whisper connection tickets, audio storage and security. |

- Images go through on-device ML Kit. Audio goes through the host's Whisper service. Qwen receives the extracted text and transcripts in the order selected in **Generate Study Notes**.
- Generated notes open in **Summarized Notes** for review before insertion. Insufficient source material opens a **More detail needed** dialog.
- Comparison: the same source → Qwen and BART → summaries plus a local model-based assessment. Scores are experimental judgments, not certified accuracy.

Use the ignored `config/ai-notes.json` for endpoints and share the example template. Model runtimes live outside the app in the extracted **JM Notes AI** bundle. Start the services needed for the selected feature and use Tailscale to connect the phone to the host.

## 5. Notifications

| Guide | What it explains |
| --- | --- |
| [Notifications](notifications.md) | Publishing version updates, recipient/read relationships, Android permission and Firebase setup. |

Supabase dashboard → `notification` → recipient records and in-app inbox. The INSERT webhook calls `push-announcement`, which uses Firebase Cloud Messaging to send optional phone alerts. No app administrator profile is needed. Disabling phone alerts does not disable the inbox.

## Configuration ownership

| Location | Purpose |
| --- | --- |
| `config/ai-notes.json` | Private model endpoint selection; not committed. |
| `android/app/google-services.json` | Android Firebase project configuration; not committed. |
| Supabase Edge Function secrets | Private FCM service account and webhook secret; never bundled into the app. |
| Android app notification settings | System permission and per-channel blocking. |
| In-app Background alerts switch | Device preference; effective only when Android also allows alerts. |
| `supabase/migrations/` | Database change history; retain applied migrations even if later migrations replace part of their schema. |

## Notification maintenance — 18 November 2026

- Consolidated push permission/channel calls in one service shared by the bell and Settings.
- Added a one-time, contextual permission invitation on the first bell visit. Existing saved choices are retained.
- The switch shows effective permission state and refreshes after returning from Android settings.
- Enabling alerts waits for Firebase subscription success; a failure restores the previous preference. Disabling blocks alerts locally immediately, even offline.
- Returning to the app or reopening the inbox reuses healthy notification streams. Failed streams reconnect, and pending read acknowledgments retry.
- The project-wide analyzer is the static-code cleanup check. Runtime performance outside the changed notification path needs device profiling; no general speed increase is claimed.

Read the feature guide for details before changing storage or integrations. Preserve historical migrations and comparison evidence; remove a file only after checking references and runtime use.
