# Project structure and document presentation

Keep features in their existing folders and separate responsibilities rather
than moving unrelated modules or introducing database migrations for UI changes.

| Folder | Responsibility |
|---|---|
| `config/` | App constants and environment configuration |
| `data/` | Persisted models, value objects and document transformations |
| `local/` | SQLite schema, migrations and local queries |
| `repositories/` | Storage access, ownership checks and mutation/sync orchestration |
| `providers/` | Riverpod dependency wiring, cache lifetimes and invalidation |
| `router/` | Routes, authentication redirects and editor loading |
| `screens/` | Feature orchestration and screen layout |
| `search/` | Search indexing, recognition, matching and search-specific state |
| `services/` | Platform integrations, OCR, export, sync and external APIs |
| `theme/` | Shared colors, typography, scaling and document type presentation |
| `widgets/` | Reusable display components and focused interactions |

## Document previews

`widgets/library/` owns the current grid/list cards, artwork and favourite stars.
The unused legacy folder/page cards, editor chrome, debug screen, text dialog
and auth export shim have been removed. OCR ownership and extension points are
listed in [image-to-text.md](image-to-text.md). Automated image-to-summary
processing and its Desktop API are documented in [ai-study-notes.md](ai-study-notes.md).

The preview path is `LibraryPreview` -> `libraryPreviewProvider` ->
`LibraryPreviewRepository` -> `LocalDatabase`. The widget does not query SQLite
or export notebooks. Repository reads check owner, deletion and document type;
loading a preview cannot create a document or trigger cloud synchronization.

`TextDocPreview` uses a read-only Quill editor, the same saved-content decoding
as TextDoc, and shared title styling. Saved headings, inline styles and lists
are preserved. Its surface follows the app theme. Notebook and Quicknote retain
their paper thumbnails. TextDoc includes a small document-type badge.

Preview rendering is a clipped leading excerpt, not a PDF export. Tables have
a static representation; unsupported attachments use icons. It never opens an
attachment, requests focus or fetches remote images. The editor remains the
full document view. The preview cache is keyed by owner, page, type and revision
timestamp; saving TextDoc explicitly invalidates its preview because Home may
remain mounted behind the editor workspace.

All document thumbnails use a clipped book silhouette: nearly square left
corners, rounded right corners and a subtle binding edge. A fixed title area
and bottom-aligned artwork keep books and shorter folder icons on the same
baseline. Favourites/selection indicators are anchored to the artwork itself.
Notebook/Quick Note artwork is the real
first-page render using the same paper/ink rendering as the editor; artificial
cover stripes and fallback ruled paper are not overlaid. PDF/paper colors are
preserved rather than recoloring the user's page to match app chrome.

Actual TextDoc and canvas changes advance the parent page's modification time
and publish a library update. Unchanged saves and simple reads do not. The
local timestamp update is atomic, owner-scoped and monotonic, preserves other
metadata and pending-create status, and queues existing background sync without
blocking local edits. Last Modified defaults to newest first; explicit alternate
sort preferences remain respected. No database schema migration is required.
Favourite-only changes preserve that modification time for documents and folders,
so stars do not reorder the library. Sync acknowledgements compare metadata as
well as timestamps before marking a row synced, preserving newer star changes.

## Maintenance rules

- Add focused provider files instead of extending the central provider file
  for unrelated features. Preserve old exports while migrating consumers.
- Share type labels/icons through `theme/document_type_presentation.dart`.
- Share saved-content repair through `data/textdoc_content.dart`, not separate
  preview/editor parsers. Read-time repairs never write to the database.
- Keep widgets free of direct storage/network work. Use injectable repositories
  and provider overrides for deterministic tests.
- Keep account ownership and cache invalidation explicit when adding new views.
- Preserve existing repository synchronization ordering and local migrations
  when refactoring presentation. Document schema changes separately.

This cleanup refactors the document-preview flow. Existing authentication,
notebook, sync and search modules remain in their current feature boundaries.
