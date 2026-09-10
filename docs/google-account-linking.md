# Google account linking

Settings now includes **Account & security > Google linkage**, corresponding to
portfolio use case UC204 (printed pages 75–77). It shows the live Supabase Auth
identity status, the linked Google email when available, and a link action for
unlinked accounts. If the identity request fails, it shows **Status unavailable**
with a retry action rather than guessing that the account is unlinked.
Status updates automatically after link/unlink and when the app resumes.

## Unlinking Google

The linked card offers **Unlink Google**. A confirmation sheet identifies the
Google account being removed and the email login that remains. The user enters
their current **J&M password**, not their Google password. A separate in-memory
Supabase Auth client verifies that email/password returns the same user ID; its
temporary session is signed out with local scope and the client is disposed.
It does not persist credentials or replace the app's active session.

Unlink failures distinguish password rejection, disabled Manual Linking,
email conflicts, last-identity protection, server errors and transport failures.
Unexpected failures show a safe reference identifying the failed step (check,
password, recheck, unlink) and the error category/code. No password, token, email,
or raw server response is included in these references. A generic connection
message from an older build does not establish that Wi-Fi was the cause.

The shared eye icon reflects the current visibility: slashed while hidden,
open while visible. The tooltip describes what tapping it will do.

An email identity alone can represent OTP access, so it is not sufficient proof
that a password works. Google-only accounts cannot unlink their last identity.
The service checks fresh identities again before unlinking and rejects an
account switch, changed fallback, overlapping operation, or wrong password.
Supabase also enforces its last-identity restriction. No account/profile/note
deletion or migration occurs.

Link/unlink success appears inside the linkage card with an animated circle/tick
and a short text label. Starting another action replaces the previous feedback,
so old link/unlink notifications cannot queue or contradict the new operation.
Animations respect the device's reduced-motion preference. Password and
unlink failures stay inside the confirmation sheet so the user can retry.
Cancelling the Google picker or unlink sheet does not show a success notice.

Unlinking removes the J&M sign-in identity; it does not revoke Google's app
consent. The updated native login requires an existing Google identity and will
therefore reject the unlinked Google account. Use the remaining email/password
to access the original notes and link again in Settings. Supabase itself still
supports automatic registration/linking through direct API calls or older builds.

Reference: https://supabase.com/docs/reference/dart/auth-unlinkidentity

## Supabase configuration

In the project's Authentication > Sign In / Providers settings, ensure Google
is enabled and enable **Manual Linking**. This is an Auth configuration setting,
not a SQL column or migration. The agent could not verify the live dashboard
setting initially. On 10 September 2026, the signed-in project dashboard was
accessible and confirmed Manual Linking, Google, Email, and Confirm Email enabled.

Keep the existing Google OAuth client configuration for Android (package name,
debug/release signing fingerprints, and Web client ID). Native linking reuses the
same Google Sign-In setup as login. Web linking uses browser OAuth; its return
URL must be allowed in Supabase Authentication > URL Configuration. Android
linking returns from the native Google picker and needs no new callback URL.

Official documentation:
- https://supabase.com/docs/guides/auth/auth-identity-linking
- https://supabase.com/docs/reference/dart/auth-linkidentity

## Account continuity

- Android/iOS linking sends Google's token to `linkIdentityWithIdToken` while
  the existing Supabase user is signed in. It does not call a sign-in endpoint.
- No profile, folder, page, note content, or ownership ID is migrated or replaced.
- Google login first checks the verified Google subject against Auth identities
  through the protected Edge Function, then lets Supabase resolve the identity
  and loads the profile by user ID. It does not compare `profiles.email`, so a
  linked Google identity with a different email remains valid.
- Existing profiles retain their name and email. The Google email is shown
  separately on the linkage card.
- Login and sign-up have separate Google intents. Login requires a linked
  identity; sign-up allows a new one. Existing verified email accounts must log
  in and explicitly link Google in Settings. Only Google-verified callers can
  check their own membership; the SQL lookup is service-role only. See
  `authentication.md` for deployment details and the current web limitation.
- Accounts already owned by another J&M user cannot be merged with this button.
  Supabase identity conflicts display a message asking for a different account.
- Linking enables another sign-in method. Cloud synchronization remains governed
  by the existing Sync preference; linking alone does not upload local notes.
- After a native link request, the service checks fresh identities for the
  original user ID and selected Google email. Stale response identities or an
  SDK error after the server committed the link no longer produce false failure
  feedback. A response with a different user ID is never accepted. If neither
  the response nor a fresh read can confirm the outcome, feedback says to check
  the connection status instead of claiming failure or success. Only reads are
  retried for confirmation; the mutation is never silently repeated.
- A failed unlink response is also reconciled with fresh identities. Absence of
  Google on the same user confirms completion; otherwise the error is retained.

## Device acceptance check

1. Enable manual linking in Supabase and restart the updated app.
2. Sign in with an existing email/password account. Create a recognizable note
   and record that account's user ID using the debug database inspector.
3. Open Settings. Confirm **Not linked**, tap **Link Google account**, and choose
   a Google account that is not owned by another J&M user. Test a different email
   address as well as the same email address.
4. Confirm **Linked with Google** and the selected email. Verify the original
   user ID and note still exist.
5. Sign out and use **Sign in with Google** with that linked identity. Confirm
   the same user ID, profile, folders and notes return. For a second device, sync
   the notes first using the app's existing sync controls.
6. Repeat cancellation, offline refresh, disabled manual linking, and an identity
   already attached to another account. None should report successful linking.
7. Check Home on the smaller phone that showed the top-banner overflow, then
   rotate the device and try the larger text-scale setting.
8. From a linked email/password account, choose **Unlink Google**. Test an empty
   password, incorrect password, cancellation, and the correct J&M password.
   Only a confirmed successful unlink should update the card and show success.
9. Sign out and sign in using the remaining email/password; verify the same
   account ID and notes. Check that Google-only users cannot unlink. Check the
   sheet with the keyboard open, larger text, and dark mode on the smaller phone.

Automated coverage: home/settings widths 320, 360, 430 and 800 with text scales
1.0, 1.5 and 2.0; link-card loading/success/cancel/error; signed-out and account
switch guards; identity conflict and disabled-linking errors. Tests use isolated
Auth fakes; they do not substitute for the Google/Supabase device acceptance test.

## Current project map

- Flutter + Riverpod + GoRouter for the application and navigation.
- Supabase Auth with email/password, Google, password recovery, and profiles.
- Local SQLite repositories and a sync coordinator for folders, pages and notes.
- Quicknote, Text Doc and Notebook editors, attachments, export and audio tools.
- Camera/gallery image acquisition and on-device ML Kit OCR are wired into
  Quicknote and Text Doc. No YOLO/FastAPI client or wearable connection transport
  was found under `lib` in this checkout.
- The repository contains incremental Supabase migrations for preferences and
  paper templates, but not the complete initial schema or Auth configuration.

For the visual module, the next integration point is a common captured-image
input that both phone capture and the future glasses transport can feed into
the OCR/detection workflow. Keep provider linkage in Auth identities rather than
adding an editable `google_linked` boolean to profiles.
