# Android Cloud & Backup

Home's cloud button and Settings → Data synchronization open the same Cloud & Backup Status sheet. Backup Settings has Manual Backup Documents and Automatic Backup; no iCloud or Cloud Sync row.

## Google Drive

The implementation uses the existing native Google sign-in configuration and requests only `https://www.googleapis.com/auth/drive.file` when the user connects Drive, enables automatic backup, or starts a manual backup. Drive authorization is bound directly to the Google subject and email from the current Supabase user's server-verified identity. It does not rerun Google authentication or lightweight authentication (which can open Android's account chooser). The Android SDK receives an explicit account; existing Drive permission is reused silently, and first-time permission opens only the Google consent flow. It never creates or replaces the app's login session. Email users link Google through the existing Account & security card first.

Drive API calls are real HTTPS requests. They upload to the chosen destination, or create/use `J&M Notes Backups` by default. ZIPs and individual PDFs use resumable uploads. PDFs from app folders go into corresponding Drive subfolders identified by app metadata. Manual uploads create new files. Automatic backup updates the app-managed ZIP and each document PDF; manual files are retained. Completion is shown only after Google returns the file ID. Expired authorization, cancellation, offline state, quota/permission/API errors, and account changes never advance the last-success timestamp.

Automatic backup is opt-in, stored separately for each Supabase account, and checks for changes every two minutes while the app is foregrounded. It pauses its timer when the app is backgrounded, stops on sign-out/account switch, and retries on a later foreground interval. This is not an Android OS background worker and does not promise uploads after force-closing the app. Authorization requiring a consent prompt is never requested by the automatic timer.

### Google 403 access_denied during consent

The screenshot reported on September 15 shows the OAuth app is in **Testing** and the selected Google account is not an approved tester. Basic Google login only needs name/email/profile scopes, which Google exempts from the testing allowlist. Requesting Drive access removes that exemption.

In the teammate's existing Google Cloud project (project number `661066219736`, shared by the configured web OAuth client and the Android client shown in the screenshot):
1. Open **Google Auth Platform → Audience → Test users**.
2. Add the exact Google email shown on the blocked consent screen and save.
3. Retry Connect Google Drive in the app and grant the Drive permission.
4. Add other development/test accounts there as needed. Public release requires reviewing publishing/verification requirements; do not change the app to production just to bypass test configuration.

This is a Google Cloud configuration change; an app update cannot remove the allowlist restriction or grant Drive permission without the user's consent. No new Google project or OAuth client is needed for this error.

[Google's testing-mode rules and basic-login exception](https://support.google.com/cloud/answer/15549945?hl=en)

### Google Cloud configuration required

Use the same Google Cloud project that owns the existing web and Android OAuth clients (web client ID is in `NativeGoogleAuth`):
1. Enable **Google Drive API** and **Google Picker API**.
2. Add the `drive.file` scope to the OAuth consent configuration. If the app remains in Testing, include the participating accounts as test users.
3. Retain the teammate's Android package/signing fingerprints and web server client ID. No service-account key or client secret belongs in the APK.

Native consent and a live upload require an Android device signed into a linked test account. Mock HTTP tests verify request bodies and behavior; they do not establish that this project's Google Cloud API configuration is enabled.

Official references:
- [Drive file-scoped authorization](https://developers.google.com/workspace/drive/api/guides/api-specific-auth)
- [Resumable uploads](https://developers.google.com/workspace/drive/api/guides/manage-uploads)
- [Application file properties](https://developers.google.com/workspace/drive/api/guides/properties)

## Archive format

ZIP entries:
- `manifest.json`: version 1, owning app user ID, timestamp, account-scoped folders/pages/text documents/quicknotes/notebooks/notebook pages. Canvas annotations are included in `notebook_pages.elements`; the retired standalone `annotations` table is omitted.
- `assets/...`: locally stored PDFs, images, media, and audio manifests from those documents' own directories, plus referenced notebook cloud files downloaded if absent locally.
- `assetPaths` maps original local paths and Storage object paths to ZIP entries; `sha256` records each attachment checksum.

The shared SQLite file and authentication credentials are never archived. A read transaction scopes all rows by the current user's ID. Asset files are copied into a temporary snapshot before checksumming and compression. Compression runs in another isolate. An unchanged automatic snapshot skips compression and upload. Temporary data is removed after success/failure.

This is a native data archive of the library saved on this device, including content already downloaded by app synchronization. ZIP does not provide a cross-device merge or an in-app restore feature. Individual PDF export is a separate choice. The manifest and attachments preserve the source document data for a future restore importer.

SQLite v11 preserves any historical standalone annotation rows in an app-private JSON recovery file before dropping the old table. These files can contain rows from multiple local accounts and are deliberately excluded from account-scoped Drive backups. See [the migration notes](local-database.md) for recovery and failure behavior. Older ZIP files are unchanged and may still contain a legacy `annotations` entry.

## Supabase image upload fix — server deployment required

The reported error, `Notebook image upload failed: Bucket not found`, means the configured `notebook-files` bucket does not exist. Apply:

`supabase/migrations/202609140001_notebook_storage.sql`

in the SQL Editor of project `ewvocnlcakdsupaiafok`, or with the project's normal migration deployment process. The migration creates a private bucket and SELECT/INSERT/UPDATE/DELETE policies restricted to `auth.uid()/...`. It does not grant public access or require a service-role key in the app.

Successful image/PDF uploads now store content-hash receipts locally. Unchanged files are not uploaded again on annotation saves or app restarts. Failed uploads never get receipts; the local page remains pending so its image retries after the bucket is provisioned. Missing local assets are reported instead of silently marking the page synced.

Verification after deploying:
1. Insert an image into a Notebook and a QuickNote while signed in.
2. Confirm an object appears under `notebook-files/<user-id>/<document-id>/images/`.
3. Edit ink/text repeatedly: no repeated image upload should occur.
4. Confirm authenticated downloads work and a different account cannot read/update that path.
5. Test an imported PDF under the same bucket.

The SQL migration has been prepared locally. It has **not** been applied to the hosted project from this session: no authenticated Supabase CLI/admin connection is available and browser automation fails to initialize in the current Windows sandbox.

## Validation (2026-09-14)

- Complete Flutter regression suite: **335 tests passed** (`build/backup-full-final.log`).
- New regression coverage includes persistent upload receipts, failed-upload retries, archive assets and ownership, linked Google subject validation, account changes, offline failures, per-account automatic preferences, unchanged archive compression skipping, real Drive request shapes, binary upload payloads, API errors, and Android sheet navigation.
- Four phone layouts rendered and visually inspected at 390 × 844 logical pixels (`build/cloud-backup-{status,settings,manual,automatic}.png`).
- Changed files pass targeted static analysis. Repository-wide analysis has five pre-existing informational lints in the debug screen, empty-state widget, and app bar; no errors or warnings.
- Live Supabase/Google uploads were not verified. The user elected to apply the storage SQL in Supabase themselves; the CLI confirmed that no access token is configured on this computer.

## Account reuse follow-up (2026-09-15)

Drive now requests account-bound authorization directly from the Google identity returned by Supabase Auth. It no longer calls Google authenticate/lightweight-authentication from the backup flow. Existing permission is checked silently; interactive consent is restricted to that same linked account. Missing identity details, a switched app account, or a changed Google link fail before returning credentials.

Validation: **52 related tests passed**, including six new account-reuse/consent tests, Drive request tests, backup tests, and existing Google linking tests. The changed service and new tests pass static analysis. Live consent remains dependent on adding the affected account to the Google Cloud project's test-user list.

## Selected Drive uploads

Connecting opens Backup Data. Users can select app folders or individual documents, choose a Google Drive destination, and choose Editable backup (ZIP), Individual PDFs, or ZIP and PDFs. Backup Now displays a review dialog before uploading. Open Google Drive and View last uploaded file open the corresponding Drive location.

The destination action uses Google's native Picker with the linked account, only drive.file scope, folder selection enabled, and one destination folder. The returned token is checked against the linked Google email, and the destination must be writable and not trashed. The token stays in memory and is never logged or saved. Android uses play-services-auth:21.6.0 for folder selection. Google Picker API must be enabled in the existing Google Cloud project; no new OAuth client or API key is embedded in the app.

Selection filtering includes owned active documents and their parent folder metadata. Unselected items, Trash (including children of trashed folders), and other accounts are excluded. Selecting a whole folder includes new documents added later. Choices are saved per app account and shared by manual/automatic backup. Changing choices invalidates the automatic fingerprint; a manual upload does not suppress the next automatic copy. Partial multi-file failures report completed uploads and do not update the last-success time.

PDFs are rendered from the same staged snapshot as the ZIP with the existing TextDoc and Notebook/QuickNote exporters. Visible content and annotations are included; audio/video remain in the ZIP data. Missing document content or attachments stops the upload and asks the user to open the document first.

Validation includes mocked account binding, cancellation, chosen folder and MIME type, PDF folder creation, selection boundaries, real PDF output, per-account preferences, and the connection/selection/review screen. Android compilation is checked separately. A live upload still requires an Android device signed into an approved Google account and both Google APIs enabled.

Reference: [Native Google Picker and Android folder selection](https://developers.google.com/workspace/drive/picker/guides/desktop-mobile-picker).

## ZIP preparation regression fix

ZIP compression runs through a top-level worker entry point with only serializable paths, manifest JSON, and asset names. Creating the worker closure inside the archive builder captured its surrounding context, including native/network service objects, and could throw an unsendable-isolate-message error before any Drive upload. A regression test includes an unsendable native-backed download callback and verifies the archive is created successfully. Errors now identify the failing stage; storage, device-file, authorization, and malformed-data failures have specific messages. Diagnostic logs contain the stage, exception type, and code stack, without dumping document data or authorization tokens.
