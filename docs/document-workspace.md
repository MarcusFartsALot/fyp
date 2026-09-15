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

Notebook and QuickNote use one document-wide zoom and pan state from 25% to 500%.
Both pinch directions scale the entire page stack and its open 16 dp gutters;
there is no per-page zoom or separator line. The document point beneath the pinch
midpoint follows the fingers, including horizontal and vertical panning. Changing
pages preserves the current document magnification. Zoom buttons and reset control
the same shared view, while floating selection controls remain at screen size.

Below fit-width, releasing all contacts returns the stack to fit-width over 280 ms
with ease-out motion. Magnification above fit-width stays in place after release.
A new pinch can interrupt the return; system reduced-motion settings make it
immediate. TextDoc has no canvas pinch zoom.

The expanded viewport renders neighboring pages during the overview while each
paper, annotation coordinate system and PDF raster keeps its original layout size.
This avoids resizing/reloading PDF backgrounds. Both `pinch.mp4` and
`pinchmechanics.mp4` were inspected for the shared stack motion, magnification,
panning, automatic return and open page gaps.

Validation: all 317 tests passed in `build/document-zoom-full-final.log`, with
native PDFium enabled. Static analysis reported no issues in
`build/document-zoom-analysis-clean.log`. Checks cover shared magnification on
adjacent pages, the moving pinch midpoint, horizontal and vertical panning,
retained zoom after page navigation, automatic return, interrupting the return,
correct drawing coordinates at 200%, selection controls and cross-page contacts.
Phone previews include `build/notebook-document-zoom.png` (magnified ruled and
squared pages together) and `build/notebook-pinch-out.png` (document overview),
plus the existing `build/workspace-notebook.png`, `build/workspace-quicknote.png`
and `build/workspace-textdoc.png`.

Coverage includes mixed scrolling tabs, save failures, Android Back, duplicate
prevention, deleted/foreign pages, reduced motion, actual Quill state across both
canvas editors, immediate QuickNote creation in Home and folders, initial paper,
and legacy text preservation. Native Android frame pacing and remote sync require
device/backend verification; the supplied phone previews are Flutter widget renders.
