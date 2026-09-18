# Library search

The Documents search button opens `/search`. Search covers the signed-in user's
saved local library, including notes inside folders. Results are grouped into
Titles, Folders, and Written Notes. Filters distinguish Quicknotes, Notebooks,
Text Docs, and folders. The total counts unique documents and folders; the page
count counts matching pages once, even if several words match on a page.

Text Docs contribute typed text and table cells. Quicknotes and notebooks
contribute text elements and page outlines, plus recognized ink, image text, and
PDF page text. Trashed/deleted documents and notebook sheets are excluded.
Tapping a matching notebook or Quicknote sheet opens that specific sheet,
including when its editor is already open in a document tab. Text Docs open at
document level because their editor is continuous text rather than numbered
notebook sheets.

## Recognition and storage

- `SearchSource` loads content and manages the cache. `LocalSearchSource` uses
  the existing account-scoped SQLite snapshot; no Supabase migration is needed.
- `SearchRecognizer` handles recognition independently from the UI and storage.
  `MlKitSearchRecognizer` uses ML Kit Latin text recognition for rendered pages
  and local images, and ML Kit English digital ink recognition for saved pen and
  pencil strokes on Android/iOS. No note content is sent to an OCR server.
- English handwriting requires a one-time model download, which may use mobile
  data. A download failure does not stop typed/title/folder search. Retry indexing
  restarts recognition when the model or missing local assets become available.
- SQLite schema version 7 adds `search_cache`, keyed by user and sheet/document
  ID. It stores recognized text, normalized bounding boxes and small previews.
  This rebuildable cache is excluded from cloud backup and sync. Content, asset
  modification times and recognizer version invalidate stale entries. Partial
  recognition saves previews but retries recognition next time.
- Indexing starts when Search opens. Existing typed content is usable while
  recognition runs sequentially. Closing Search stops scheduling further work;
  an in-flight native call can finish without publishing or caching its result.

Recognition accuracy varies with handwriting and image quality. Digital ink
highlights the recognized line; image OCR uses word boxes, or line boxes for
phrases. Drawings can be mistaken for text. Photos of handwriting rely on image
OCR and are less reliable than the original saved pen strokes. Only the top ink
candidate is indexed. This is literal, case-insensitive substring search, not
semantic search or spelling correction. Remote images/PDFs must first be
available locally; the index does not fetch arbitrary URLs. Web/desktop keep
typed search, but these mobile ML Kit plugins cannot perform native OCR there.

## Replacing the SDK with an API

Implement `SearchRecognizer`, then replace `searchRecognizerProvider` in
`lib/search/search_controller.dart`. Return `RecognitionResult` with recognized
`SearchText` spans and optional preview PNG bytes. Bounding rectangles must be
normalized to the displayed (including rotated) page: `0..1` coordinates relative
to the whole page. Use `bounds: null` for plain text without a page location.
Return `complete: false` for recoverable partial results. Change `version` when
the model/language or interpretation changes so existing cache entries rebuild.

Keep API credentials on a backend rather than inside the app. An API adapter
would introduce note uploads, so add user-facing consent and appropriate data
handling before enabling it. No API keys are needed by the current local SDK.

## Development checks

After adding the native ink plugin, stop and rebuild the app (hot reload is not
enough). On a physical Android/iOS device, allow the handwriting model to finish
downloading, then search a known handwritten word and tap its page preview.
Automated tests cover extraction, account filtering, grouping/counts, cache
invalidation, cancellation, small-screen and large-text layouts, navigation and
preview refresh. Device testing is still needed to assess real OCR accuracy.

Run `flutter test test/search_test.dart test/library_search_screen_test.dart`.
Set `SEARCH_PREVIEW=1` to render the search UI snapshots into `build/` during the
widget tests; those fixtures use deterministic recognized text, not native OCR.

## Android indexing fixes

The app pins text recognition 0.15.1 and digital ink 0.14.2, with their compatible
commons dependency. Digital ink 0.15.0 has confirmed Android channel and model
manager regressions (upstream issues #885 and #886); the newer fixed releases
require a newer Dart toolchain. Do not upgrade that plugin in isolation.

Search also creates its temporary OCR directory with
`(await getTemporaryDirectory()).createTemp('jm-search-')`. Its parent must exist before
writing page images. Model checks, downloads, recognition and cleanup now have
bounded waits; Android ink cleanup releases the detector without acknowledging
its method call, so that missing reply cannot block the next page.

Failures now retain the note, page number and a safe reason. “See details” shows
whether the problem is the app build, language download, missing/unreadable
content, preview generation or local storage. Retry is offered for recoverable
problems. Successful retries clear the warnings. Native errors and document text
are not printed in diagnostic logs. Rebuild the app fully after updating these
native dependencies; hot reload keeps the old installed plugin.
## Search inside a Quick Note or Notebook

More > Search opens a Notes-only panel scoped to the currently open document.
The editor flushes pending edits before taking the search snapshot. Results show
the visible page number, a highlighted context snippet, and a highlighted page
preview; selecting a result scrolls the existing editor to that sheet. Clear
keeps the panel open; Cancel leaves the current page unchanged. The separate
Go to Page tool remains available.

This panel uses the same recognizer, cache keys and fingerprints as library
search. It does not scan other documents or prune their cached entries. Outlines
are excluded from this panel. Typed results are immediately usable while OCR
runs; page-specific partial failures can be expanded and retried. Results load
lazily and the search controls remain visible above the keyboard, with app
theme and text-size preferences respected.

Run flutter test test/notebook_search_test.dart test/notebook_editor_regression_test.dart
for scoped-cache, retry, navigation, latest-edit and layout regressions.
Set NOTEBOOK_SEARCH_PREVIEW=1 for rendered UI fixtures in build/; OCR in these
tests is deterministic. Real handwriting accuracy still needs device testing.
