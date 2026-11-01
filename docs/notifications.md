# Notifications (use case 7)

Settings has a separate Notifications section. Background alerts default to off
until the user opts in. The preference and the most recent 100 notifications are
stored locally per account, as described by the report's local-storage requirement.
This implementation follows the newer product request: turning alerts off never
disables the inbox or unread bell dot.

## Code map

- `lib/data/app_notification.dart`: serializable notification entries.
- `lib/services/notification_service.dart`: bounded inbox, read state, queued local
  writes, repeated-message suppression, permission and lifecycle checks.
- `lib/providers/notification_provider.dart`: shared per-account service and
  app-wide sync error listeners. Account changes stop the old account's alerts.
- `lib/widgets/common/notification_bell.dart`: shared unread bell and responsive
  inbox sheet, used by Documents, Favourites and folders. Opening the inbox marks
  displayed entries read; Clear notifications removes the inbox history. Swipe
  a row to the left to delete that entry; short drags snap back. The sheet
  dismisses by dragging down or tapping outside it. The unread dot sits at the
  bell's top-right. New and Clear notifications use pill-shaped buttons.
  User-facing messages are written without full stops in their source literals.
  Stored messages are decoded unchanged; no runtime punctuation filtering is used.
- `lib/screens/settings/notification_settings_tile.dart`: opt-in permission flow.
- `android/app/src/main/kotlin/com/jm/notes/notes/NotificationBridge.kt`: immediate
  Android system alerts, document activity channel, private lock-screen content,
  and return-to-app intent. No extra notification dependency or server is needed.

## Events connected

- All document types confirm a save: one **PDF exported** notice. Cancel produces
  no success entry; save flows do not also emit PDF ready.
- Notebook / Quick Note share or print preparation, and Text Doc share
  preparation: **PDF ready**. This means the PDF bytes are prepared, not that
  an external share or print action succeeded.
- Existing folder/document sync error streams: **Sync needs attention**.

Cancelled or failed PDF generation never records a successful preparation.
Identical title/body entries within 30 seconds are collapsed to avoid retry spam.
Normal autosaves do not create notifications.

## Delivery scope

In-app history works without notification permission. Android background alerts
require both the app preference and OS/channel permission. Foreground events go
to the inbox without an OS banner. Permission is requested only when turning the
switch on; denying it keeps the switch off. Disabling clears posted system alerts.
The OS may still silence permitted alerts through Do Not Disturb/channel settings.

This is local completion reporting for work while the app process remains alive.
It does not keep Dart exports running after Android kills or force-stops the app,
and does not implement push notifications. Durable jobs would need a separate
background-worker design. Native alerts currently target Android; other platforms
retain the in-app inbox with the background switch disabled.

Recommended future events: successful Drive backup after an actual upload,
actionable backup failures, completed long transcription/summary jobs, and paired
glasses disconnect/low battery. Emit each at the source's confirmed completion or
failure, rather than watching status text or every automatic save.

## Device check

Rebuild the app normally (native Android files changed; hot reload is insufficient).
Enable Background alerts in Settings and grant the phone permission. Generate an
export, check the bell dot and inbox, and confirm that reopening the app retains
history. Repeat with alerts disabled: history must remain. To test a background
completion, leave the app during an export that is still preparing; do not
force-stop it. Cancel an export/save and check that no saved-success is reported.
