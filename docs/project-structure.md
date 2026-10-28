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
