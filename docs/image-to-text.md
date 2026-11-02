# Image to text

All three editors use the same workflow: choose an image source → adjust the
text region and language → recognize on the phone → review and correct → add.
The shared chooser offers camera and gallery, plus **Glasses capture** in
Android debug builds. Its **Capture sample** action uses Meta MockDeviceKit;
physical glasses are not connected by this sample flow.

- `lib/widgets/pages/image_to_text_flow.dart`: shared workflow, permissions,
  source selection, temporary-crop cleanup and review navigation. Its optional
  `imagePath` input also accepts an already rasterized image from a future PDF
  page importer. PDF page selection/rasterization is not added by this change.
- `lib/providers/ocr_provider.dart`: injection point used by every editor.
- `lib/services/glasses_capture_service.dart`: `GlassesCaptureSource` contract,
  sample adapter and owned temporary capture. Inject a real hardware adapter
  through `ImageToTextFlow(glasses: yourSource)` without changing the editors.
- `lib/widgets/pages/glasses_capture_screen.dart`: shared sample preview and
  capture feedback. See `docs/glasses-capture.md` for the native bridge and setup.
- `lib/services/ocr_text_service.dart`: `JMOcrTextService` contract and current
  Google ML Kit implementation. Supply another implementation through
  `ImageToTextFlow(createService: (language) => YourOcrService(...))` in the
  provider to use an API or a different SDK.
- `lib/config/ocr_config.dart`: languages and ML Kit scripts.
- `lib/widgets/pages/ocr_region_editor.dart`, `ocr_crop_frame.dart`,
  `ocr_language_sheet.dart`: region selection and language controls.
- `lib/widgets/pages/ocr_review_screen.dart`: review editor and acceptance.
- `lib/data/structured_ocr.dart`: suggested headings/lists and TextDoc append.
- `lib/services/ocr_canvas_text.dart`: reviewed result → standard canvas text box.

Notebook and Quick Note expose **Tools → Accessories → Image to text**, directly
below Recordings & transcripts. Both use `NotebooksEditorScreen`. Accepted text
is added to the page where scanning began, selected in move mode, with undo and
the normal local save/sync path. Canceling does not insert anything. If the page
changes before acceptance, insertion is stopped rather than targeting another
page. Double-tap a box to edit it with the existing text tools.

Canvas text boxes store plain text and whole-box styles. Their review screen
offers text correction and keeps paragraph breaks and numbered/bullet markers.
TextDoc retains the rich-formatting review controls and appends the accepted
result below existing content. No canvas schema or database migration is needed.

Source availability is decided once in `ImageToTextFlow`, not by per-editor
feature flags. `canvasText` selects the review/insertion format only. Quick Note
delegates to `NotebooksEditorScreen`, so it needs no separate capture logic.

The derived crop is removed after recognition. The glasses adapter's owned
capture stays available for original-image review and is removed after review
or cancellation. Camera/gallery/imported originals are never deleted by this
workflow. Recognition errors and empty results leave the existing note untouched.
