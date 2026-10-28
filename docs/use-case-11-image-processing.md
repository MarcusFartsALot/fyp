# Image-to-text pipeline

The selected implementation is on-device ML Kit Latin OCR. It handles text
detection and recognition together; no separate Paddle, YOLO, face detector,
FastAPI service, API URL, USB forwarding or image upload is needed for OCR.

## User flow

1. Open Image to text in the TextDoc toolbar.
2. Choose a device image or capture a photo. Images are bounded to 2400 pixels
   per side to control memory use.
3. Select the text area using four draggable corner handles. The initial
   selection includes the full image; reset restores that selection.
4. ML Kit reads the selected area locally.
5. Review and correct the extracted words. Editable heading, bold, numbered-list,
   bullet-list and body formatting are available.
6. Accept to append below existing document content. A stale selection cannot
   overwrite existing words or embeds. The append is undoable. Cancel leaves
   the document unchanged; an empty result adds nothing.

ML Kit reads the Latin script in this implementation. It is not a guarantee
of perfect transcription, original layout reconstruction or handwriting
recognition. Sharp photos, readable text size, suitable lighting and user
review remain important. Formatting suggestions use conservative rules and
do not generate additional explanatory text.

## Code map

- `lib/screens/pages/textdoc/textdoc_editor_screen.dart`: source selection,
  camera permission, OCR lifecycle, review and append orchestration.
- `lib/widgets/pages/ocr_region_editor.dart`: crop UI and temporary PNG.
- `lib/services/ocr_text_service.dart`: ML Kit detector/recognizer; native
  resources close after success or failure and block paragraphs are preserved.
- `lib/widgets/pages/ocr_review_screen.dart`: editable rich-text review.
- `lib/data/structured_ocr.dart`: formatting suggestions, ordered-list spacing
  and append without replacement.

The selected crop's temporary directory is removed after recognition. This
OCR flow does not upload the source image. Existing document storage, backups
and synchronization are separate application features.

## Decision evidence

The on-phone comparison on 29 October 2026 (Huawei YAL-L21, Android 10)
measured median times of 0.121 seconds for ML Kit, 0.980 seconds for mobile
Paddle, and 0.738 seconds for Paddle detection followed by ML Kit. The hybrid
did not improve transcription accuracy on those controls.

This was a small pilot: four synthetic variations of one printed English page,
three repetitions each. It does not prove accuracy on independent real photos,
handwriting or other languages. The temporary benchmark images, raw output,
hardware dumps and reports were removed during repository cleanup. This is a
summary of the pilot, not a retained reproducible benchmark dataset. The
experimental PC server, benchmark apps and obsolete setup instructions have
also been removed from the active project.

The implemented scope is text-region selection and OCR, not general object
detection. Update the FYP report to reflect this selected architecture if it
still describes a mandatory YOLO or FastAPI stage.
