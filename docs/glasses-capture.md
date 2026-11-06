# Meta glasses image-to-text capture

## Flow and requirements

Text Doc toolbar, or Notebook / Quick Note → Tools → Accessories → Image to text
→ Glasses capture → live preview → phone shutter or glasses short press
→ full-resolution still → shared crop → ML Kit → editable review → insertion

Pair glasses in Meta AI on the same Android phone and enable Developer Mode and
the glasses DAT package. First use requests Nearby devices and camera consent.
Preview requests HIGH / 30 fps / compressed HEVC, without audio. Photos use FULL
resolution and MEDIUM JPEG quality. Preview frames are never substituted for
OCR photos. An accepted shutter plays a short bundled mechanical click through
SoundPool with USAGE_MEDIA, the audio route that worked in earlier phone tests.
MediaActionSound was silent on the test device, so it was removed. The bundled
click is not the former tonal beep. Playback respects media volume and mute;
it does not override Meta firmware sounds or force Bluetooth audio routing.

The chooser reminds users to connect glasses in Meta AI first. An editor-side
camera page appears immediately while the private engine starts. The SDK checks
Bluetooth, registration and device discovery before creating a camera session;
missing/unreachable glasses show one inline recovery state with an Open Meta AI
action. The automatic dialog was removed because it duplicated the same error
underneath. The background now shows one title, explanation and set of actions.
The editor-side launcher also keeps startup failures on one recovery page instead
of popping a default snackbar and closing. Both camera engines share a 64-pixel
primary recovery action. While connecting, only the central status and spinner
are shown, with no duplicate disabled button. User-facing glasses messages
use separate lines for the problem and next action, with no semicolon formatter.
An empty device list is bounded at three seconds instead of continuing into a
transport-reset loop. Preview no longer waits an extra two seconds for optional
physical-button activation; its listener can become active while preview starts.

Live controls use a circular shutter. After either shutter is accepted, the paused
video is removed from the widget tree and the same camera page displays an
illustrated Capture → Receive → Prepare state. It does not open another route or
pretend the last video frame is still live. Connecting shows only the gently
floating glasses, without radio circles. Post-shutter artwork is separate:
a framed document while the still camera takes the photo, document cards moving
to a phone during receipt, and a larger scan/check card during preparation.
These illustrations never overlay the glasses image. The brief Capture state is
shown only while the SDK is actually taking the photo, without an artificial hold.
Every loop resets cleanly and never repeats a shutter command. Percentages
come only from SDK byte progress; no elapsed-time estimate invents completion.
The hold-steady reminder is shown beside the shutter, before capture. Receiving
feedback describes the transfer, without asking the user to hold still again.
There is one Cancel capture action. Stage changes and navigation never wait for
an illustration animation to finish.

The asset assets/glasses_capture.webp is about 23 KB, generated for this project
and resized for UI use. It is one static image with lightweight transforms and a CustomPainter in a
RepaintBoundary, not a runtime 3D model or video. A single controller supplies
either the glasses movement or the current stage illustration; no new animation assets or
per-frame platform messages are added. Continuous motion stops when
reduced motion or TickerMode requires it. The original large generated PNG is
outside the repository; only the optimized asset belongs in source control.

## Runtime ownership

The notes process launches a non-exported GlassesCameraActivity in the private
:glasses_camera process. That process initializes only the camera UI, Meta SDK
and permission plugin; it does not open notes databases or initialize Auth,
sync, OCR or recording plugins. The editor-side camera status remains visible
while the new engine starts: a translucent native theme and transparent TextureView
avoid the empty opaque surface that caused the black opening flash. The actual
camera screen paints its normal theme once ready; connection still takes time.
Before the child finishes, a token-checked photo-ready message updates the editor
handoff to Opening your photo. Old-launch messages are ignored. The return route
has no reverse animation, and the crop page opens before its image decode starts,
so a completed capture does not return to a connecting-glasses screen.

Cancellation sends a token-checked cameraClosing notification before the camera
window finishes, with an Activity-result fallback. The editor-side launch route
is non-opaque and reveals the editor during cancellation cleanup. It retains its
navigation barrier and pending native request until the child actually exits,
rather than flashing the connecting page or releasing the next flow too early.
A photo-ready notification still shows preparation instead of the editor.

An isolated process is necessary because physical testing found an SDK JNI call
blocked in ReceiveCoordinator.registerScopeNative while constructing camera.photo.
A coroutine timeout cannot stop that native lock. Each completed/cancelled camera
process exits before its result is released or another camera starts. Healthy
shutdown gets 400 ms, then the parent terminates only its verified camera child.
A separate child-thread deadline covers blocked Flutter/SDK teardown. Notes,
sessions, pairing and user storage are preserved.

Parent/child messages use a launch token, unique Activity request code and Binder
death tracking. Late results cannot close a newer camera. Rapid duplicate opens
are suppressed. An editor engine recreated over an older camera cancels that
abandoned launch and waits for actual exit before replacing it. Waiting for
closure is bounded; the app never claims a native timeout proved shutdown.

A failed photo ends that attempt. The old removeCamera/reopen-in-place recovery
was removed: it could wait five seconds for a terminal camera and then report
that the previous camera was still closing. Open live camera after a failure
requests a fresh camera process, including when old SDK cancellation is blocked.
No pending photo is resumed in the replacement process. The shared OCR flow also
ignores overlapping open requests and becomes available again after completion
or cancellation. Image review stays guarded until its outgoing viewer animation
has finished, preventing rapid duplicate viewer routes.

## Freshness, files and cancellation

Each collector retains its shutter request. Standard EXIF DateTimeOriginal,
OffsetTimeOriginal and SubSecTimeOriginal establish exposure time. SDK delivery
timestamps are not used as proof of a new exposure. Old exposures and known
duplicates are rejected; missing original capture time reports a failure. Without
an EXIF timezone, the phone timezone applies, so device clock differences can
reject otherwise valid photos.

The parent accepts only a nonempty capture.jpg under that launch's owned cache
directory. Bytes are written through capture.partial and finalized atomically.
The shared crop/review flow owns accepted files and deletes them on completion,
Retake or cancellation. Gallery originals are untouched. Cancel during preview
or transfer closes the camera process and discards its files after process exit.
Transfer has a 60-second inactivity limit and 90-second absolute deadline.

All input sources use the same OcrRegionEditor. Back buttons and system back
gestures ask Discard this scan? before leaving it. Keep cropping preserves the
selection; Discard scan releases its temporary image. Crop handles are inset
28 logical pixels from screen edges to reduce conflicts with Android gestures.
Switching apps while cropping does not discard the scan automatically.
Review receives the exact cropped file supplied to recognition, not the original
camera/gallery image. That file remains owned until the review route finishes;
success, cancellation and errors all release it. The image action opens a
full-screen, zoomable Scanned image viewer with BoxFit.contain, preserving the
whole region and its aspect ratio. It no longer uses the small floating dialog.

Original JPEGs retain their EXIF orientation without full-resolution bitmap
rotation/recompression. Other encodings are normalized to upright JPEG at quality
94, retaining full pixel dimensions. This reduces local preparation work rather
than changing the SDK's incoming radio transfer. A first-editor-start snapshot
cleans abandoned private capture/crop folders left by a crash, off the UI thread.
Only validated cache names are eligible; active roots created afterward, unrelated
files and paths outside cache are excluded. Cleanup is skipped if a camera process
is still present. No images are added to the gallery by this pipeline.

Registration is reused when already registered; recovery does not repeatedly
unregister. Camera grants are remembered within the camera process and invalidated
on denial, registration change or SDK reset. SDK work runs off the UI thread.
Queued cancelled commands do not run later. Recovery permits one SDK reset per
camera process, rather than a reset loop. Battery, heat, power, permission and
compatibility failures have distinct feedback. A DAT runtime-start refusal is
not described as requiring an Android update.

## Code map

All Kotlin files below are under android/app/src/main/kotlin/com/jm/notes/.

| File | Purpose |
| --- | --- |
| GlassesCameraLauncher.kt | Editor-side launch ownership, validated result and confirmed process exit |
| GlassesCameraActivity.kt | Private camera entry point, minimal plugin registration and exit deadline |
| GlassesCaptureStorage.kt | Scoped cleanup of abandoned capture and crop cache folders |
| GlassesCaptureBridge.kt | Camera channel, Bluetooth permissions, registration and operation lifecycle |
| GlassesCameraPermission.kt | Bounded access checks and connection recovery |
| GlassesSdkExecutor.kt | Serialized SDK calls, deadlines and discarded-result cleanup |
| GlassesLiveSession.kt | Preview, physical shutter, full-resolution still handoff and teardown |
| GlassesPhotoCapture.kt / GlassesPhotoInbox.kt | Shutter scope, receive deadlines and freshness admission |
| GlassesPhotoFreshness.kt | EXIF exposure-time parsing |
| GlassesPhotoFile.kt / GlassesPhotoOrientation.kt | Atomic image output and orientation |
| GlassesPreviewDecoder.kt / GlassesVideoPackets.kt | Asynchronous HEVC preview and crop-safe texture |
| GlassesCaptureFeedback.kt | Accepted-shutter acknowledgement sound |
| lib/widgets/pages/glasses_camera_host.dart | Minimal Dart camera-process entry point |
| lib/widgets/pages/glasses_camera_launcher_screen.dart | Immediate editor-side camera status and launch cancellation |
| lib/widgets/pages/glasses_camera_widgets.dart | Connection guidance, round shutter and transfer states |
| lib/widgets/pages/glasses_capture_illustration.dart | Small asset, isolated animation, reduced-motion and ticker lifecycle |
| lib/widgets/pages/glasses_capture_screen.dart | Camera UI, lifecycle, cancellation and fresh-process retry |
| lib/services/glasses_capture_service.dart | Typed hardware boundary, channels and file ownership |
| lib/widgets/pages/image_to_text_flow.dart | Shared chooser, crop, OCR and review across all three editors |
| lib/services/ocr_image_file.dart | Bounded preview decode, original-resolution crop |
| lib/widgets/pages/ocr_image_preview.dart | Full-screen zoomable preview of the exact recognized crop |
| lib/services/ocr_text_service.dart | ML Kit recognition, independent of the connection |

Channels: jm_notes/glasses_launcher (editor), jm_notes/glasses_host (result),
jm_notes/glasses_capture and jm_notes/glasses_capture/progress (camera process).
SDK dependencies are pinned to 1.0.1. Developer Mode uses application/client 0/0;
assigned deployment credentials belong in ignored android/local.properties.

## Preview quality and research

Meta's current Android streaming guidance lists HIGH as 720 × 1280 and valid
rates of 2, 7, 15, 24 and 30 FPS. The app now requests HIGH at 30 FPS for smoother
framing, following the user's choice. PREVIEW_FRAME_RATE in GlassesLiveSession.kt
is the single setting used by configuration and startup diagnostics. The SDK can
still adapt delivery or lose frames; a 30 FPS request is not a measured guarantee.

Live preview is a video stream over Bluetooth even when the user only saves a
photo. Increasing frame rate can use more bandwidth and/or increase compression
within the link budget. On capture, the app stops the Stream and waits for its
terminal state before creating the standalone Photo request. PhotoResolution.FULL
and PhotoQuality.MEDIUM are unchanged; preview frame rate does not set the still
image's resolution or encoding quality. Preview frames are not saved as videos
or substituted for the captured photo.

Meta's response in issue 174 recommends compressed video, an off-main-thread
MediaCodec decoder, and comparing lower rate/resolution combinations for text.
This app already follows those recommendations. New five-second diagnostic
samples record incoming pictures, rendered pictures, payload bytes and pending
frames; first-frame startup time is logged separately. These measurements make
future comparisons of requested versus delivered rates possible without changing
the product UI. The former HIGH/7 measurements below belong to the earlier build.

Android Wi-Fi transport is not exposed by the current integration. Issue 181 was
closed with a future-roadmap response, rather than an implemented Android switch.
The pinned 1.0.1 release already contains Meta's HEVC corruption/stutter fixes.
Higher frame rate is now explicitly chosen for smooth framing, not as an OCR
accuracy improvement. The separate full-resolution still remains the OCR input. Process isolation is retained because
Meta also acknowledges unresolved native cleanup failures in issue 220.

## Startup refinement and resource audit

The native static notebook artwork was removed because it preceded a different
Flutter notebook and looked like two splash screens. The native launch surface
now uses only the theme background and a transparent icon. Flutter draws one
restrained notebook-writing loop while actual initialization is pending. There
is no minimum splash duration. Reduced motion still shows a static pose.
All 171 Dart source files are reachable from the app entry point. No unrelated
source, font licenses, test fixtures, note data or sync code were removed. The
unused launch-mark drawable and redundant launch-background wrappers were deleted.
The three startup tests, 51 native tests, full analyzer and debug build passed.
A 26-frame preview of the complete loop was rendered and inspected. The updated
APK was installed on RMX3780 with adb install -r, preserving application data.

## Verification: 6 November 2026

87 targeted Flutter tests and 51 Android JVM tests passed for the latest flow.
Coverage includes a single connection indicator, native cancellation while
cleanup is still pending, stale handoff-token rejection, startup without a
minimum delay, reduced motion, full-width image inspection, zoom/pan/reset,
and narrow-screen layouts with large text. The final analyzer, Android build
and whitespace checks passed. Startup, connection and scanned-image layouts
were rendered and inspected in light and dark themes.

The update was installed on RMX3780 with adb install -r, preserving app data.
The updated live preview was observed with the hold-steady reminder before
the shutter. The user confirmed that cancelling during receipt now returns
directly to the editor without flashing the connecting screen. This confirms
the reported navigation issue on the test phone, rather than every DAT timing case.

## Verification: 5 November 2026

80 targeted Flutter tests and 51 Android JVM tests passed. Edited Dart analysis,
Android debug build and whitespace checks passed. Coverage includes scope/file
ownership, cancellation and freshness, cropped review across all three sources,
EXIF orientation, duplicate scan/viewer guards, real-progress preservation,
reduced motion and large-text layouts in portrait and landscape. Pixel-based animation checks
verify that each of the four loops changes visually and returns to its starting
frame after one cycle. Reduced motion stops the decoration. The new transfer and
preparation pages were rendered and visually inspected in light and dark.

Installed on RMX3780 using adb install -r, preserving app data. The previous HIGH/7 physical
capture logged a 720 × 1280 preview with 36 incoming and 36 rendered frames over
5.058 seconds, with no queued packets at that sample. The full-resolution capture
completed in 11.296 seconds, including 9.441 seconds in still setup/receipt and
1.707 seconds saving/preparing its 272,404-byte source image. Its private camera
process exited and the photo reached review. These are one scene's measurements,
not a controlled before/after performance claim. The user's review was left intact.

The subsequent HIGH/30 animation revision was also installed with adb install -r.
The phone test confirmed requestedFps=30 and 720 × 1280. Steady windows recorded
150 incoming / 149 rendered frames in 5.002 seconds, 151 / 151 in 5.016 seconds,
and 148 / 148 in 5.005 seconds, all with pending=0. This confirms approximately
30 FPS delivery/rendering on this phone after startup; it is not a guarantee for
every device or radio condition. One completed capture on this revision took
14.728 seconds, including 12.830 seconds through receipt and 1.743 seconds saving,
and its isolated camera exited with an accepted photo. Different scene sizes
prevent treating this as a rate-controlled comparison with the earlier capture.

Earlier physical testing verified ordinary completion/reopening and mid-transfer
cancellation. Automated tests cover additional races; the visual polish did not
repeat every hardware failure scenario. A glasses-side DAT failure can still need
a glasses restart or Meta support. No code uninstalls the glasses package, clears
notes or resets pairing as a recovery shortcut. Do not infer guaranteed radio
reliability from a passing device run.

## References

- [Meta camera lifecycle](https://github.com/meta/meta-wearables-dat-android/blob/main/plugins/mwdat-android/skills/camera-capture/SKILL.md)
- [Meta runtime connection issue 192](https://github.com/meta/meta-wearables-dat-android/issues/192)
- [Android component processes](https://developer.android.com/guide/components/processes-and-threads)
- [FlutterFragmentActivity embedding](https://api.flutter.dev/javadoc/io/flutter/embedding/android/FlutterFragmentActivity.html)
- [Meta streaming configuration](https://github.com/meta/meta-wearables-dat-android/blob/main/plugins/mwdat-android/skills/camera-streaming/SKILL.md)
- [Meta advice on preview bandwidth and decoding, issue 174](https://github.com/meta/meta-wearables-dat-android/issues/174)
- [Android Wi-Fi request and roadmap response, issue 181](https://github.com/meta/meta-wearables-dat-android/issues/181)
- [Native cleanup failure report and maintainer response, issue 220](https://github.com/meta/meta-wearables-dat-android/issues/220)
- [SDK release notes](https://github.com/meta/meta-wearables-dat-android/blob/main/CHANGELOG.md)
