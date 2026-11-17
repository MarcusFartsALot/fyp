# Home library

Home uses Documents, Favourites, and Settings navigation. Search, Notifications, and the signed-in account avatar occupy the upper-right capsule. The existing cloud backup sheet is available beside the view menu. There are no subscription, Shared, or Marketplace controls.

The filter offers All, Documents, and Folders. The view menu offers item selection, Grid/List, and sorting by creation date, modification date, name, or type. Selecting the active sort reverses its direction. View, filter, and sorting preferences are saved per account. Multi-selection supports adding/removing favourites; rename, delete, and open retain the existing repository actions.

## Favourite storage

Documents and folders now both use `is_favourite boolean NOT NULL DEFAULT false` in Supabase and `isFavourite` in Dart. The SQL renames existing `is_bookmarked` columns while preserving stars, or adds the field if absent. If both names exist, it combines their starred values before dropping the obsolete column without CASCADE. SQLite upgrades to version 7 and copies legacy values once without replacing rows. Edits save locally first and use the existing sync queue.

Run [202609150001_library_favourites.sql](../supabase/migrations/202609150001_library_favourites.sql) in the project's Supabase SQL Editor before testing folder or document sync with the new app. Rebuild the app after running the SQL so its field names match. It is idempotent and leaves row ownership policies unchanged. This migration has been prepared locally, not applied to the hosted project.

Documents displays root documents and folders. Favourites includes starred folders and starred documents from any folder belonging to the signed-in account. Folder document rows also expose a star.

Favourite-only changes preserve the content modification time and library order.
Pulls merge the server's favourite value into synced local metadata even when
that timestamp is unchanged. Pending local choices remain queued until their
upload succeeds; updates must return the affected row before being marked synced.

## Sync completeness and remote deletions

Folder, document, subtype and notebook-page downloads traverse immutable IDs in
bounded batches until an empty response, including when the server's row cap is
smaller than the requested batch. Subtype ID filters are also split into bounded
groups. Failed or repeated batches abort reconciliation.

Missing local items are checked individually against the owned remote row before
removal. SQLite verifies the original metadata and pending child/capture work in
one transaction; concurrent edits, account changes and unselected items prevent
removal. A missing folder is removed only after its selected, confirmed-deleted
children are reconciled and no local children remain. Local attachment files are
retained for recovery. These changes require no database migration.

## Previews and account UI

Grid and list show the actual creation date. Notebook/QuickNote thumbnails render the locally saved first page using the editor's export renderer, including paper, annotations, and locally cached PDF content. TextDoc thumbnails show saved text and table content. Missing local content falls back to a paper/book preview. Preview generation does not initiate cloud downloads or uploads; remote-only content appears after it has been opened and cached.

The avatar uses Google identity metadata when available, then profile initials. Its grouped profile sheet opens account details, Settings, Manage Notebook Templates, Cloud & Backup, Trash Bin, and an in-app User Guide. About is a disabled placeholder. Subscription, report-issue, and app-store rating entries are omitted. Notifications shows sync notices observed while the library is open, or an empty state. It does not claim to provide a server push-notification service.

## Validation

Library tests cover account boundaries, favourites inside folders, combined search/filtering, sort dates, folder serialization, view persistence, selection, and grid/list interaction. Responsive tests cover 320–800 px widths and text scales up to 2.0. Rendered previews are saved under `build/home-*.png` when running the optional `CAPTURE_LIBRARY=1` widget test.

## Folders, templates, and Trash

Folder previews use layered artwork in both layouts. The default folder is plain blue; custom colours and icons, including a red apple folder, appear directly on the folder front. Opening a folder uses the same library browser, preview cards, search, sort, grid/list preferences, and account controls as Home. Empty folders show an illustration and the New action. Items created today display Today. QuickNote creates narrow-ruled paper immediately in the current folder.

Manage Notebook Templates supports creating, editing, and deleting named paper presets (paper size, orientation, and ruling), then applying a preset in the notebook creation dialog. Presets are saved on this device separately for each account; they are not synced to Supabase. Removing a preset does not change existing notebooks.

Moving a document or folder to Trash retains its local contents and queues the existing deleted_at metadata for sync. This also applies to items that have never been uploaded. Restoring clears deleted_at and queues the change; restoring a folder makes its documents accessible again. Documents individually trashed before their folder remain in Trash. Permanent deletion is a separate confirmed, online action that removes the item's uploaded files, remote metadata, and local content. It relies on the project's existing ownership policies and cascading content foreign keys. Existing deleted_at columns are reused; no additional template/Trash schema migration is required.

Local repository tests verify retention/restoration for synced and unsynced items; widget tests cover template creation/application and profile/folder navigation. The full suite passed 366 tests, including optional rendered profile and empty-folder captures. Hosted Supabase permanent deletion and cross-device restoration still need verification with a signed-in account; this environment has no authenticated hosted test session.
