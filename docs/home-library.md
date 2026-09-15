# Home library

Home uses Documents, Favourites, and Settings navigation. Search, Notifications, and the signed-in account avatar occupy the upper-right capsule. The existing cloud backup sheet is available beside the view menu. There are no subscription, Shared, or Marketplace controls.

The filter offers All, Documents, and Folders. The view menu offers item selection, Grid/List, and sorting by creation date, modification date, name, or type. Selecting the active sort reverses its direction. View, filter, and sorting preferences are saved per account. Multi-selection supports adding/removing favourites; rename, delete, and open retain the existing repository actions.

## Favourite storage

Documents already store `pages.is_bookmarked`; no second favourite column is needed. Folders now use `folders.is_bookmarked boolean NOT NULL DEFAULT false`. SQLite upgrades to version 6 without replacing existing rows. Edits save locally first and use the existing sync queue.

Run [202609150001_library_favourites.sql](../supabase/migrations/202609150001_library_favourites.sql) in the project's Supabase SQL Editor before testing folder sync with the new app. It is idempotent and leaves row ownership policies unchanged. This migration has been prepared locally, not applied to the hosted project.

Documents displays root documents and folders. Favourites includes starred folders and starred documents from any folder belonging to the signed-in account. Folder document rows also expose a star.

## Previews and account UI

Grid and list show the actual creation date. Notebook/QuickNote thumbnails render the locally saved first page using the editor's export renderer, including paper, annotations, and locally cached PDF content. TextDoc thumbnails show saved text and table content. Missing local content falls back to a paper/book preview. Preview generation does not initiate cloud downloads or uploads; remote-only content appears after it has been opened and cached.

The avatar uses Google identity metadata when available, then profile initials. Its sheet opens account settings. Notifications shows sync notices observed while the library is open, or an empty state. It does not claim to provide a server push-notification service.

## Validation

Library tests cover account boundaries, favourites inside folders, combined search/filtering, sort dates, folder serialization, view persistence, selection, and grid/list interaction. Responsive tests cover 320–800 px widths and text scales up to 2.0. Rendered previews are saved under `build/home-*.png` when running the optional `CAPTURE_LIBRARY=1` widget test.
