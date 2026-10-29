# Image-to-text pipeline

The selected implementation is on-device ML Kit OCR. Android bundles the
Chinese recognizer for Chinese, English and numbers alongside the Latin model.
Image import defaults to English. The crop screen offers English, Malay, Chinese
and Mixed languages; the choice stays with the open editor. English and Malay
map to the Latin model. Chinese and Mixed map to the Chinese-capable model, which
also reads Latin characters and numbers. Mixed is intended for Chinese, English
and Malay on the same page; it is not universal language detection or translation.
Three-language accuracy and photographed handwriting remain unverified on real
samples. Chinese/Mixed choices are Android-only. iOS retains Latin until
its Chinese native dependency is configured and tested. It handles text
detection and recognition together; no separate Paddle, YOLO, face detector,
FastAPI service, API URL, USB forwarding or image upload is needed for OCR.

## User flow

1. Open Image to text in the TextDoc toolbar.
2. Choose a device image or capture a photo. Images are bounded to 2400 pixels
   per side to control memory use.
3. Choose the text language and select the area using four draggable corner handles. The initial
   selection includes the full image; reset restores that selection.
4. ML Kit reads the selected area locally.
5. Review and correct the extracted words. Editable heading, bold, numbered-list,
   bullet-list and body formatting are available.
6. Accept to append below existing document content. A stale selection cannot
   overwrite existing words or embeds. The append is undoable. Cancel leaves
   the document unchanged; an empty result adds nothing.

Image search uses the multilingual Chinese model on Android. Its recognition
version changed so previously cached Latin-only search results are reindexed.
Stroke-based Digital Ink search still uses its existing English language model;
this change does not certify Chinese stroke recognition or photo handwriting.

ML Kit is not a guarantee
of perfect transcription, original layout reconstruction or handwriting
recognition. Review uses neutral instructions and lets users open and zoom the
original photo while editing. Red confidence/quality warnings have been removed,
along with their unused scoring and image-probing code. No blur detection or
automatic accuracy certification is performed. Confirmation is required to add text.
Sharp photos, readable text size, suitable lighting and user
review remain important. Formatting suggestions use conservative rules and
do not generate additional explanatory text.

## Boundary for future summarization

The current flow is image -> selected crop/language -> ML Kit transcription ->
editable review -> accepted document text. Recognition preserves source languages;
it does not translate or summarize them. A future summarizer should consume the
user-accepted text through a separate service and return separate summarized
content. Keep source transcription and summaries distinct. If collecting examples
for later evaluation/training, distinguish raw OCR from user-corrected reference
text; a generated summary is not a reference transcription.

## Code map

- `lib/screens/pages/textdoc/textdoc_editor_screen.dart`: source selection,
  camera permission, OCR lifecycle, review and append orchestration.
- `lib/widgets/pages/ocr_region_editor.dart`: crop UI and owned temporary image.
  A full-image JPEG/PNG selection uses an asynchronous copy rather than another
  GPU crop/PNG encoding pass. An adjusted crop is encoded as PNG and written
  asynchronously. Temporary files never share the source image's directory;
  failed writes clean up their output, and image/codec/picture resources are
  released after route transitions or failures.
- `lib/widgets/pages/ocr_crop_frame.dart`: shaded crop frame, corner resizing,
  drag-to-move interaction and normalized bounds; 44-pixel corner touch targets.
  Corner movement uses a fixed global pointer origin and keeps the image in a
  separate paint layer. Handle drags cannot also move the whole frame.
- `lib/widgets/pages/ocr_language_sheet.dart`: scrollable language choice sheet,
  descriptions and current-selection checkmark. Sheet, chevron and label transitions
  respect the device's reduced-motion setting. The crop action is labelled Extract text.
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
