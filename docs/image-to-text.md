# Image to text

All three editors use the same workflow: choose an image source → adjust the
text region and language → recognize on the phone → review and correct → add.
The shared chooser offers camera and gallery, plus **Glasses capture** on
Android. Glasses opens a real Meta DAT live preview, then accepts one photo
from the phone shutter or supported glasses-button input. The app has no
simulator, bundled capture photo or automatic sample insertion. A normal glasses
photo imported and saved to the phone by Meta AI uses **Choose existing image**,
just like any other gallery image. Gallery selection requests the original
without picker resizing or recompression; there is no duplicate Meta import option.

- `lib/widgets/pages/image_to_text_flow.dart`: shared workflow, permissions,
  source selection, explicit glasses-photo Retake, temporary-crop cleanup and review navigation. Its optional
  `imagePath` input also accepts an already rasterized image from a future PDF
  page importer. PDF page selection/rasterization is not added by this change.
- `lib/providers/ocr_provider.dart`: injection point used by every editor.
- `lib/services/glasses_capture_service.dart`: `GlassesCaptureSource` contract,
  `MetaGlassesCaptureSource` adapter, live-camera events and owned temporary capture.
  Another hardware/API adapter can implement the same contract without editor changes.
- `lib/widgets/pages/glasses_capture_screen.dart`: shared live preview, shutter, setup/retry feedback and
  foreground camera lifecycle. See `docs/glasses-capture.md` for the native bridge and setup.
- `lib/services/ocr_text_service.dart`: `JMOcrTextService` contract and current
  Google ML Kit implementation. Supply another implementation through
  `ImageToTextFlow(createService: (language) => YourOcrService(...))` in the
  provider to use an API or a different SDK.
- Scan review and AI study notes share the same ML Kit text reader. It keeps
  ML Kit's block order and line breaks.
- `lib/config/ocr_config.dart`: languages and ML Kit scripts.
- `lib/services/ocr_image_file.dart`: file-backed engine decode; a bounded
  framing preview and original-resolution decode for accepted crop regions.
- `lib/widgets/pages/ocr_region_editor.dart`, `ocr_crop_frame.dart`,
  `ocr_language_sheet.dart`: region selection and language controls.
- `lib/widgets/pages/ocr_review_screen.dart`: review editor and acceptance.
- `lib/data/structured_ocr.dart`: rich-text append and saved list compatibility.
- `lib/services/ocr_canvas_text.dart`: reviewed result → standard canvas text box.

Notebook and Quick Note expose **Tools → Accessories → Image to text**, directly
below Recordings & transcripts. Both use `NotebooksEditorScreen`. Accepted text
is added to the page where scanning began, selected in move mode, with undo and
the normal local save/sync path. Canceling does not insert anything. If the page
changes before acceptance, insertion is stopped rather than targeting another
page. Double-tap a box to edit it with the existing text tools.

The review opens with the recognized text and lets you apply Heading 1, 2, 3
or Body text from the Heading menu. Canvas text boxes keep those paragraph
levels and line breaks. A text annotation can also take a
whole-box heading style under **Text Format → Text box heading**. TextDoc
appends the reviewed rich text below existing content. The canvas stores the
levels inside its existing element data, so the database schema stays the same.

Source availability is decided once in `ImageToTextFlow`, not by per-editor
feature flags. `canvasText` selects the review/insertion format only. Quick Note
delegates to `NotebooksEditorScreen`, so it needs no separate capture logic.

The derived crop is removed after recognition. The glasses adapter's owned
capture stays available for original-image review and is removed after review
or cancellation. Camera/gallery/imported originals are never deleted by this
workflow. Recognition errors and empty results leave the existing note untouched.

Text Doc, Notebook and Quick Note all use on-device ML Kit for recognition.
See the [four-image OCR comparison](ocr-comparison.md) for the benchmark.

Glasses crops offer **Retake photo**. This exits the current crop, cleans its
owned capture, then opens another full-resolution glasses preview. It never
silently switches to a lower-resolution capture path and never retakes
without a user tap. An old cancelled transfer is not a prerequisite for opening
or requesting a new photo; see `docs/glasses-capture.md` for v2 state migration.

## Scan inspection and startup presentation

Zooming the review image changes the display size. Recognition already uses the
accepted crop at its original pixel resolution. For slides shown on a monitor,
use an original screenshot or slide image when available. When using the camera,
crop to the slide edges to exclude toolbar text and capture close enough for
small words to be in focus. Reading order follows ML Kit and can be corrected
in the review.

`lib/widgets/pages/ocr_image_preview.dart` displays the actual crop edge to edge,
with pinch/pan, double-tap zoom, accessible zoom buttons and Fit image reset.
Its viewer decode is capped at 2400 pixels wide; the original crop remains the
OCR input and retains its existing cleanup ownership.

`lib/widgets/common/app_startup.dart` draws a lightweight notebook-writing loop
while the existing initialization runs once. Completion immediately replaces
the animation with the application, without a minimum display time or a root
AnimatedSwitcher holding two navigation trees. Reduced motion uses a static
notebook. Android's launch surface uses the same theme background with a
transparent system icon, so a separate static illustration no longer appears
before the Flutter animation. The obsolete launch-mark drawable and the two redundant launch-background
wrappers were removed; the themes reference the background color directly. The line-drawn pen follows cached
handwriting paths, lifts between lines, clears the ink and returns to the first
line over a 2.6-second cycle. Pixel tests verify motion and a seamless reset.
Initialization starts after the animation's first frame, without holding the
finished application until an animation cycle completes.
