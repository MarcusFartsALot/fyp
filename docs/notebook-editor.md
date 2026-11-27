# Notebook editor

Notebooks open in Read Only. The main bar includes Pages, Summarize Notes, and the reading-mode switch. Tap Read Only to access annotation tools. The back arrow in the annotation toolbar returns to reading.

## Tools

The picker shows Writing Tools, Eraser, Text, Elements, Images, Shapes, and Laser Pointer in that order, omitting the active category. Fountain, ball, and brush pens, Standard Pencil, and Highlighter belong to Writing Tools. Their adjacent chevrons open settings; switching back to Writing Tools recalls the last writing tool.

- **Eraser:** Precision uses smaller size presets; Standard cuts touched segments while retaining the remaining stroke; Stroke removes a whole touched stroke. Advanced Settings filter pen, pencil, and highlighter independently. Auto-Deselect returns to the last writing tool after an erasure. Clear Page removes annotations after confirmation and supports undo. One eraser sweep is one undo operation; beginning a pinch cancels an unfinished cut.
- **Text:** tap the page to type in place. Controls set Modern, Classic, or Technical font, size, color, bold, italic, underline, strikethrough, alignment, and bulleted or numbered lists. Formatting applies to the whole text box. List markers update during typing and remain separate from saved text. Box presets and Advanced settings control background, border, rounded corners, padding, and opacity. Save commits the edit as one undo operation; Cancel restores the original. Empty new boxes are discarded. Pin prevents moving, resizing, and rotating a text box; unpin to reposition it.
- **Shapes:** the line/arrow, elbow, and curve buttons stay fixed before a divider. Three regular shapes are visible beside them; scroll that group to reveal more. Stroke and color controls stay fixed. Choose a shape and drag on the page. Curved connectors follow the path you draw. A tap inserts a default-size shape. Stroke Settings provide solid/dashed/dotted lines, width, rounded corners, and independent open/filled arrowheads at either end of a connector. Color controls include fill and opacity.
- **Selection:** tap the selection icon in the main bar, then an object. Drag to move, use corner handles to resize, or drag the rotation handle on text and shapes. Directional connectors use draggable anchors instead of a bounding box; drag a smaller midpoint to add a bend. Anchor edits save with the shape, support undo/redo, and are cancelled by a pinch. The floating selection row stays at screen size and sits above or below the selected object to fit the visible canvas. It hides while moving, resizing, rotating, or editing connector points, and returns at the final position after release. A pinch keeps it hidden until both fingers lift; cancelling an edit restores the original object and controls. It provides relevant text or shape settings and Delete; Selection options contains Cut, Copy, Duplicate, Deselect, and 15-degree rotation. Paste is in the notebook's More menu. The clipboard stays within this editor session.
- **Elements:** insert a star, heart, check mark, or editable sticky note from the gallery.
- **Images:** pick an image, then select, move, or resize it.
- **Laser Pointer:** tap the laser icon or the chevron beside it in the main navigation bar to choose Dot or Line. The secondary toolbar only keeps the back-to-reading action for the laser. Both are red, with no color picker. Dot follows the contact without a trail; Line leaves a temporary trail. The pointer fades after release and never enters saved annotations or undo history.

## Ruler and navigation

Ruler lives under Accessories. It remains visible when changing tools. Drag the middle handle to move it, use its end handle or two contacts on the middle handle to rotate, and press its close button to hide it. Start writing near either long edge to constrain that stroke to the ruler. Writing away from the edges remains freehand. The ruler is a temporary straightedge with visual graduations, not a calibrated physical measurement instrument.

Two fingers pan and zoom the paper. A remaining finger after a pinch never resumes drawing. Gestures spanning neighboring pages do not leave stray marks. Reading mode allows scrolling without annotation. Zoom and undo history stay with each page during the session. The canvas extends to the bottom of the screen. Pages provides page navigation; More > View controls provides previous/next page, zoom buttons, and reset zoom without a permanent footer.

Hold a thumbnail in Pages, or use its three-dot button, to edit, change its paper template, or delete that page. Actions target the held page. Deletion requires confirmation; the last page cannot be deleted. Thumbnails render actual annotations.

## Saving and fonts

Changes save locally after a short pause, when changing pages, when leaving, and when the app becomes inactive. Writes are serialized by page ID. Failed writes retain their drafts and offer Retry save. Leaving is blocked if saving fails. Routine save-status subtitles are omitted from tabs to keep their layout stable. Forced process termination before a write finishes is outside the save guarantee.

Text and shape styles are stored with each element. Older documents use compatible defaults; legacy shape fills remain opaque. Modern uses bundled Roboto; Classic and Technical use bundled [Noto Serif](https://github.com/google/fonts/tree/main/ofl/notoserif) and [Noto Sans Mono](https://github.com/google/fonts/tree/main/ofl/notosansmono). Their license files are in assets/fonts. These choices work offline.

**Summarize Notes** uses images and recordings selected from the current document workflow. Review the generated summary and choose a target page to add it. See [AI study notes](ai-study-notes.md).

## Verification

Run flutter test. Notebook regression coverage includes tool grouping, eraser filters and splitting, text formatting and cancellation, live lists, keyboard layout, shape drawing/manipulation, connector anchors and saved paths, floating selection placement, separate shape scrolling, ruler snapping, red-only laser modes, page actions, saving failures, and pinch cancellation.

Set NOTEBOOK_PREVIEW=1 and run test/notebook_editor_regression_test.dart to render build/notebook-*.png previews with actual fonts. Before a device demo, check real touch and stylus input, keyboard opening/closing, rapid page changes, and backgrounding/reopening after editing. This is an independent notebook implementation, not full Goodnotes feature parity.

## Share, export, and page management

The last two main-bar buttons open Share and Export and More. They remain visible while the tools to their left can scroll on narrow screens.

Share sends the complete notebook as an annotated PDF through the system share sheet. Export This Page and Export All open a PDF save dialog; Print opens the system print dialog. Exports use the current editor snapshot, including unsaved annotations, and preserve original PDF page sizes, A4/A5/Letter paper sizes, orientation, and page rotation. Pages are flattened to images: the result preserves appearance but does not retain separately editable annotations or searchable PDF text. Missing PDFs/images cause an explicit export error instead of a silently incomplete document.

Presentation modes use the device's existing screen-mirroring controls. Entire Screen retains the editor. Presenter Page opens a page presentation that allows zooming; Full Page fits the whole page. Presentation controls hide after three seconds and return when the screen is touched. These modes do not discover external displays or create a live collaboration session.

More provides Search, Add Page, Favorites, Copy Page, Rotate Page, Outline, paper-template changes, Go to Page, selective annotation removal, Clear Page, and recoverable Page Trash. Search covers typed annotations and selectable PDF text; it does not OCR scanned pages. Favorites and outline entries can be filtered in Go to Page. Changing the template applies to paper pages; imported pages retain their PDF backgrounds. Page Trash preserves content and supports Restore; the existing Delete action in Pages remains a permanent deletion with confirmation.

Page properties are version-tolerant page_settings entries in the existing elements JSON payload. They sync with annotations without requiring additional database columns. Clear and erasing preserve these properties. Older app versions preserve this entry but do not apply the new properties.

PDF backgrounds use a bounded shared bitmap cache and reuse open documents. Annotation edits and tool changes do not invalidate it. A page retains its bitmap while a higher-resolution render is loading, and cached pages display immediately when remounted. First visits and pages evicted from the bounded cache still require rendering.

Additional checks: test/notebook_pdf_background_test.dart covers reuse, disposal, failed renders, and resolution changes; test/notebook_export_test.dart covers painted output, rotation, and PDF structure. test/notebook_pdf_native_test.dart exercises a real PDFium library when NOTEBOOK_TEST_PDFIUM points to its native library (add its directory to PATH on Windows). Standard test runs can skip that native integration check. System sharing, printing, and real device mirroring still need device verification. Restart the app after adding the printing plugin; hot reload does not load new native plugins.
