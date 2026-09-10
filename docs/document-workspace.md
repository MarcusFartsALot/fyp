# Shared document workspace

Notebook, QuickNote and TextDoc now share the blue document header. The status bar
and inactive tabs use navy `#203260`; the active tab joins the `#284C7C` toolbar,
matching the supplied reference. Open documents
remain mounted in a session-local workspace when the user returns Home or changes
tabs, retaining editor controllers, undo history, notebook tool mode and viewports.
The horizontally scrolling tab row has no two-document limit. Selecting a tab
reveals it automatically; closing one saves it and selects an adjacent tab.
Home leaves the tabs open. Signing out removes the authenticated workspace.

Switches and closes flush the active editor's pending changes before navigating.
Failed saves keep the editor and its draft open. Android Back returns Home through
the same save path. Inactive editors cannot request keyboard focus, are offstage,
and have tickers disabled. Tab changes use a 220 ms ease-out opacity transition,
and selected tabs use the same duration. System reduced-motion settings disable
these animations. Tabs are retained during the current app session; after an app
restart documents can be reopened from Home.

QuickNote creation in Home and folders skips the notebook setup dialog and creates
one empty narrow-ruled sheet. The same notebook editor provides all drawing tools,
additional pages, paper changes, imports and exports. QuickNotes keep their
existing parent page type and use notebook/notebook_pages records for their canvas.
Notebook synchronization includes QuickNote canvases and downloads missing canvas
records when syncing existing pages.

Legacy QuickNote text is copied into editable text elements only when the canvas
has no pages. Initialization checks and inserts within one SQLite transaction so
reopening or concurrent loaders cannot duplicate or replace existing paper.
Long text is split across pages without losing Unicode or blank lines. Original
quicknotes rows and attachment manifests/files remain untouched; More → Original
QuickNote opens the retained text and attachments. New recordings use the normal
notebook Audio panel. The existing remote notebooks schema must allow a notebook
record to reference a quicknote parent page; this checkout has no base schema or
credentials for verifying a deployed subtype trigger.

Notebook and QuickNote support two-finger zoom from 25% to 500%. Below fit-width,
paper is centered horizontally on a contrasting workspace, and each page's layout
height shrinks with its zoom so its edges and neighboring pages can be seen. A
scrolled page reveals its top gutter when it becomes small enough to fit. Content
coordinates and PDF raster dimensions remain stable, and contacts in the side
gutters scroll without drawing. Per-page zoom is retained when changing pages or
tabs. TextDoc keeps its normal editing layout without canvas pinch zoom.

Validation: all 218 tests passed in `build/pinch-full-tests.log`, with native
PDFium enabled. Static analysis of the changed files reported no issues in
`build/pinch-analysis-final.log`. Pinch checks cover complete paper visibility,
frame-by-frame gestures, gutter contacts, drawing coordinates, scrolled pages
and navigation after zooming. Phone previews are `build/workspace-notebook.png`,
`build/workspace-quicknote.png`, `build/workspace-textdoc.png` and
`build/notebook-pinch-out.png`.

Coverage includes mixed scrolling tabs, save failures, Android Back, duplicate
prevention, deleted/foreign pages, reduced motion, actual Quill state across both
canvas editors, immediate QuickNote creation in Home and folders, initial paper,
and legacy text preservation. Native Android frame pacing and remote sync require
device/backend verification; the supplied phone previews are Flutter widget renders.
