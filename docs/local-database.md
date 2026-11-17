# Local database migrations

The app opens `jm_notes_local.db` in its application documents directory.
SQLite schema version 11 retires the old standalone `annotations` table and
its index. New installations never create that table. Existing installations
apply the migration when the updated app first opens the database.

Current notebook and QuickNote annotations remain in `notebook_pages.elements`
(JSON text locally, JSONB in Supabase). TextDoc content remains in
`text_documents.content_delta`. No Supabase migration is required.

## Historical annotation recovery

Before dropping a nonempty legacy table, the migration saves every raw row to:

`<application documents>/jm_notes/legacy_data/annotations-v<old version>-<SHA-256>.json`

The file includes its format version, source SQLite version, and all legacy
columns and values, including pending changes, deleted rows, and rows belonging
to different local accounts. It is written to a temporary file, flushed,
verified, renamed, and verified again before the table is dropped. Existing
recovery files are checked and reused on retry; they are never overwritten.
Empty or already absent tables need no recovery file.

The upgrade runs inside SQLite's upgrade transaction. If archiving fails, the
table and schema version stay unchanged and the database open fails rather
than discarding data. Resolve the storage/permission problem and reopen the
app to retry. An archive may remain after a rolled-back upgrade; it is safe
to retain it.

Recovery files are app-private local records, not a new app feature or sync
queue. They are not loaded into the editor or automatically converted to
canvas elements: old character ranges/comments do not have a reliable mapping
to drawing coordinates. There is no in-app importer. Preserve the JSON file
outside the app before uninstalling or clearing app data if historical recovery
is needed. Any recovery tooling must respect each row's `user_id`.

These files may contain multiple accounts' historical data and are deliberately
excluded from account-scoped Drive backups. Current ZIP/PDF backups continue
to contain the current annotations through `notebook_pages.elements`.

## Verification

Migration tests cover fresh databases, populated/empty/missing legacy tables,
upgrades from v2, recovery-file failures and retries, unchanged canvas JSON,
current ZIP snapshots, and local content deletion. Repository and widget tests
cover canvas editing/saving, sync and remote deletion reconciliation, backup,
and Trash/permanent deletion without the standalone table.
