# TextDoc editor

TextDoc uses the notebook's navy navigation and rounded dark settings sheets.
The title is editable in the document and through the header. An empty title
appears as **Untitled**, including in the page list. The title, rich Delta, and
staged table cell text are saved through the existing offline-first repository.

- Left navigation: Outlines lists the title and Quill headings and jumps to them;
  Audio opens the document's local recording collection.
- Aa: horizontally scrolling paragraph, heading, code and quote styles; bold,
  italic, underline, strike, color, lists, indent and checklist. The columns
  control inserts a three-column text block.
- Table: inserts 2 × 2 cells. Blue handles select the table, a row or a column.
  Floating controls change fill/borders, insert/delete rows or columns, adjust
  cell spacing and delete the table. Cell text is saved while the cell has focus.
- Columns: dashed editable text areas with two/three column and unequal layouts.
  Reducing a layout merges the removed columns' text into the last retained
  column, preserving content.
- Microphone: opens Audio and begins recording after microphone permission.
  Stop saves the clip. The Audio area supports playback, seek, ten-second skips,
  speed/volume, rename/delete, local transcription, copy and transcript search.
  It uses the existing audio services with a separate `textdoc_<page-id>`
  collection. Audio and transcripts are device-local. Generate Notes is disabled
  for TextDoc because summary generation is not connected.
- Share and Export: shares or saves a formatted PDF with title, text styles,
  tables, columns and images. Videos/audio are represented by filenames in PDFs;
  playable media stays in the document. No live collaboration is implied.
- Three dots: intentionally disabled placeholder.
- Bottom media button: Image / Video insertion. Files are copied into app-owned
  storage. Videos open in the device's player. Long-press retains the existing
  OCR/camera/file attachment options.
- Above the keyboard: undo/redo, formatting, indent/outdent, and keyboard dismiss.

Quill treats custom embeds as length one. Table/column data retains the existing
`jm_notes_table` embed type, with optional presentation and styling properties;
older content remains compatible. Structural changes flush pending cell text
before replacing a block so undo restores that text. Embedded taps are isolated
from Quill's paragraph selection handler.

Verification: `test/textdoc_redesign_test.dart` and the TextDoc cases in
`test/notebook_audio_sheet_widget_test.dart` cover navigation, title saving,
cell autosave, structural edits and undo, column layouts, PDF generation,
recording, playback and search. Set `TEXTDOC_PREVIEW=1` to write phone previews
under `build/`. Native microphone permissions and share/save sheets require a
device check.
