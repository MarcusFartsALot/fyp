# Glasses capture for all documents

## Try it

Use an Android 10+ debug build:

- Text Doc: **Image to text** in its toolbar
- Notebook or Quick Note: **Tools → Accessories → Image to text**, below
  **Recordings & transcripts**

Then choose **Glasses capture → Capture sample**. No real glasses, Meta AI
pairing, Bluetooth permission or Meta account is needed for this mock flow.

The sample is explicitly labelled **Simulated input**. It uses Meta's official
MockDeviceKit 1.0.1, not a live connection to physical glasses. The bundled
sample page is the controlled input to that mock camera. After capture:

1. Adjust the normal crop frame
2. Tap **Extract text** (the existing on-device ML Kit recognizer)
3. Review/edit the result and its formatting
4. Text Doc: **Add below existing content**; Notebook/Quick Note: **Add text box**

Expected words include `FIELD NOTES`, `Glasses to notes`, `Capture an image`,
`Select the text region`, and `PROJECT REMINDER`. OCR output is recognized from
pixels, not a hard-coded transcript. Text Doc appends the result; Notebook and
Quick Note insert a selected, movable text box on the page where scanning
started. Both use their existing edit/save/undo paths.

## Ownership

| File | Responsibility |
|---|---|
| `assets/samples/glasses_note.png` | Controlled camera input |
| `lib/widgets/pages/glasses_capture_screen.dart` | Preview, capture action and retry feedback |
| `lib/services/glasses_capture_service.dart` | Flutter platform channel and temporary image ownership |
| `android/app/src/debug/kotlin/com/jm/notes/GlassesCaptureBridge.kt` | Enable mock environment, pair simulated glasses, power/unfold/wear, create session, attach camera, capture photo, cleanup |
| `lib/widgets/pages/image_to_text_flow.dart` | Source chooser, crop, OCR, review and temporary-file cleanup |
| `lib/screens/pages/textdoc/textdoc_editor_screen.dart` | Append accepted text |
| `lib/screens/pages/notebooks/notebooks_editor_screen.dart` | Notebook/Quick Note insertion as an editable, movable text box |
| `lib/widgets/notebook/notebook_tool_sheets.dart` | Image to text accessory below Recordings & transcripts |
| `lib/services/ocr_text_service.dart` | Existing ML Kit engine |

SDK dependencies are pinned and debug-only. Release/profile variants have an
empty bridge; the capture entry is absent outside Android debug builds. The app's
minimum Android version is now 10/API 29 to match the SDK requirement. The SDK
package includes arm64-v8a, armeabi-v7a, x86 and x86_64 native libraries.

Verified on a physical Huawei nova 5T running Android 10/API 29: official mock
photo capture succeeded, ML Kit recognized the sample headings and all four
steps, and the output rendered in an editable Text Doc after existing text.
This smoke check does not substitute for manually checking crop/review gestures.
Host widget tests in `test/image_to_text_sources_test.dart` check all three
input routes, sub-slop corner movement and cancellation cleanup using the same
sample image. `test/ocr_region_editor_test.dart` covers every corner, reset,
language selection, narrow layouts and the system-back transition. These are
gesture/layout checks, not a phone frame-time benchmark.

The native bridge has a 20-second capture timeout and rejects concurrent captures.
Closing the screen cancels pending capture. Photo/camera/session and owned mock
state are released, and temporary input/output files are deleted after review
or cancellation. Gallery/camera files outside this flow are never deleted.

The capture screen ignores late results during its back transition, and leaving
during sample preparation prevents a native capture from starting. Successful
capture releases native SDK state before returning the image without sending an
extra cancellation request. Repeated image cleanup shares one operation. The
sample preview is decoded at display size; the original file is retained for OCR.
`test/glasses_capture_screen_test.dart` covers double taps, back during capture,
late results and retry. `test/glasses_capture_test.dart` covers cancellation during
preparation, file ownership, rejected output paths and repeated cleanup.

## Real glasses later

There is no separate crop implementation for the sample. Camera, gallery and
glasses all call `selectOcrRegion` in `ocr_region_editor.dart`, which uses
`OcrCropFrame` in `ocr_crop_frame.dart`. Crop coordinates are normalized to the
image dimensions; the sample's aspect ratio changes how large it appears on
screen. Drag updates now rebuild only the crop frame, keeping the language
picker, header and action button out of per-pointer rebuilds.

The source boundary is `GlassesCaptureSource` in `glasses_capture_service.dart`:

```text
Camera / gallery -------------------\
                                     > shared crop -> ML Kit -> review -> insert
MockGlassesCaptureSource -> image ---/
Real glasses adapter ------> image -/
```

For real hardware:

1. Implement `GlassesCaptureSource` with actual DAT registration, permissions,
   session/camera capture and cancellation in the native bridge
2. Return a `GlassesCapture` containing an owned temporary directory and photo
   path; keep it alive through crop and review
3. Inject that implementation through `ImageToTextFlow(glasses: yourSource)`
4. Update the capture screen's sample-specific preview/copy and enable the
   hardware entry and SDK dependencies for the intended build variants

The crop, OCR, review and document insertion code can stay unchanged. Currently
`MockGlassesCaptureSource` loads the bundled sample and passes it through Meta's
mock camera API; it does not connect over Bluetooth or capture a live photo.
Mock success does not validate real pairing, focus, latency, microphone quality
or firmware compatibility. This sample is photo-only.

Official references:

- [Meta Android SDK](https://github.com/meta/meta-wearables-dat-android)
- [Standalone photo and mock capture](https://github.com/meta/meta-wearables-dat-android/blob/main/plugins/mwdat-android/skills/camera-capture/SKILL.md)

## Isolated physical-device verification

`tool/glasses_capture_smoke.dart` is a standalone in-memory Text Doc smoke check that runs
actual native mock capture and ML Kit automatically. Build it with the uppercase
Gradle project property `GLASSESCAPTUREHARNESS=true` to use `com.jm.notes.glassesdemo`.
That legacy package identifier is deliberately retained so updates target the
already-installed isolated app; feature files, classes and UI use capture names.
The build manifest MUST be checked before installing; it must have that separate
package ID. Never use `flutter test` on a user's installed app package: the
integration-test runner can uninstall the package during teardown.

PowerShell:

```powershell
$env:ORG_GRADLE_PROJECT_GLASSESCAPTUREHARNESS = 'true'
flutter build apk --debug -t tool/glasses_capture_smoke.dart
# Verify merged AndroidManifest package is com.jm.notes.glassesdemo first
adb -s <device-id> install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s <device-id> shell am start -n com.jm.notes.glassesdemo/com.jm.notes.MainActivity
Remove-Item Env:ORG_GRADLE_PROJECT_GLASSESCAPTUREHARNESS
```

For normal interactive use, rebuild with `-t lib/main.dart` and without that
property. Use only explicit `adb install -r`; never an uninstall fallback.

The smoke entry point automatically recognizes the sample to verify the native
capture → OCR → editor connection. To test crop and review manually, follow the
Text Doc, Notebook or Quick Note paths above in the normal app. Restart after
installing changes: native channel renames and asset changes need a new APK,
not just hot reload.
