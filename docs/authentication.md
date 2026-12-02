# Authentication implementation and handover

Implements portfolio UC101–UC104 and UC204. Android is the current project target.

## Behavior

| Entry point | Result |
| --- | --- |
| Email/password registration | Validates name, email, password and confirmation; asks Supabase Auth to register; waits for email verification when enabled. |
| Email/password login | Validates email and required password; preserves the exact password; displays a resend action when Auth reports an unverified email. |
| Sign in with Google (login screen) | Requires an existing linked Google identity before calling Supabase Auth; unknown identities are directed to sign-up. |
| Sign up with Google (registration screen) | Allows a new Google identity to create a J&M account. Existing Google users are directed to login; existing verified email/password users are directed to login and explicitly link Google in Settings. |
| Link Google in Settings | Attaches the Google identity to the signed-in user ID; existing profile and note ownership remain unchanged. |
| Password recovery | Gives the same confirmation for registered and unknown emails. On mobile, exchanges the link on the originating device and uses a separate in-memory recovery session. The user sets and confirms a new password, then returns to sign-in. |
| Sign out | Clears the local Auth session and native stored credentials, then returns to login without a success/offline notification. Genuine local cleanup failures still display an error. It preserves locally saved notes for their owner. |

Authentication fields stay quiet while users first type or move between fields.
The shared `AuthForm` validates on submission (including keyboard submission),
then revalidates corrections so errors disappear when fixed. Password confirmation
is rechecked when either password changes. This applies to login, registration,
recovery, password updates, and unlink password confirmation. Folder-name fields
retain their existing validation timing.

Registration handles both explicit duplicate errors and Supabase's sessionless
response with explicitly empty identities as an email already in use. Invited
accounts can also have empty identities, so this is not treated as proof of a
confirmed password account. Missing identity data alone is not classified as a
duplicate. No extra public email-lookup endpoint is used. Empty responses cannot
advance to verification. The confirmation screen offers only **Resend verification
email** and **Back to Sign In**, with inbox/spam guidance; password recovery stays
on the login page. Signup errors clear when the form is edited.

## Email confirmation in the mobile app

Open the latest signup email on the device where you registered and tap the
confirmation link. Supabase verifies the email and redirects to
`jmnotes://auth-callback`. J&M Notes validates the result, shows **Email
confirmed**, and lets the user select **Back to Sign In**. The verification step
keeps any temporary session separate from the app's login session.

If the link is expired, already used, or opened on a different device, try
signing in first. If the account still needs verification, select **Resend
verification email** and use the latest link. Password reset uses its own route.

The flow uses Supabase's default **Confirm sign up** template. Supabase's default
SMTP sender only delivers to project team email addresses. Configure a custom
SMTP sender if the app needs to verify email addresses outside the project team.
[Supabase SMTP setup](https://supabase.com/docs/guides/auth/auth-smtp)

See [Supabase's signup response behavior](https://supabase.com/docs/reference/dart/auth-signup)
and [Auth's duplicate/invited response handling](https://github.com/supabase/auth/blob/master/internal/api/signup.go).

`AuthService` centralizes authentication, cooldowns, callback state and recovery.
`SupabaseService` now handles profiles only. Missing profiles are initialized
after authentication using an insert that ignores ID conflicts; an existing
profile's name, email and preferences are not overwritten by Google metadata.
Profile/network failures do not undo successful authentication. Profiles retry
when connectivity returns.

Name validation supports Unicode names; email validation accepts plus addressing
and long domains. New passwords require 8–128 characters, uppercase, lowercase,
a digit and a non-whitespace special character. Existing login passwords are
not subjected to new-password complexity rules. Password inputs disable spelling
correction and suggestions and support autofill and keyboard submission.

Five invalid credential attempts trigger a 30-second in-memory cooldown. Reset
and verification emails have a 60-second per-address/action cooldown. These are
client UX controls, not replacements for server-enforced rate limits.

## Storage and callbacks

Theme and text size are device preferences, preserved across logout, app restarts
and account switches. New installations use **System default**: the theme follows
the phone's light/dark appearance and text follows the phone's font-size setting.
Light and Dark override the phone theme. Small and Large adjust the phone's text
scale by 0.9 and 1.15 while preserving nonlinear accessibility scaling. Document
font sizes retain their saved formatting. The existing `medium` storage value is
displayed as System default (no additional text scaling).

Existing device choices are preserved. If device keys are absent, the currently
signed-in user's legacy local choices migrate once. While signed in, the current
device choices are mirrored to `profiles.theme_mode` and `profiles.ui_text_scale`.
Settings save immediately; login and reconnection compare the profile with the
persisted local values and retry differences, including changes made offline.
The device remains authoritative, so another account or phone's saved appearance
does not change this phone's UI. This is a profile snapshot, not cross-device
restoration. Save requests are serialized and bound to the originating account.
Apply `supabase/migrations/202609130001_profile_system_theme.sql` to allow `system`
and make it the default for new database profiles. Text size keeps the existing
`small`, `medium` (System default), and `large` values. Account data and pending
sync flags remain separate per account.
The app sets status/navigation icon brightness from the active theme, and shared
auth branding, buttons and errors use theme colors with dark-mode contrast checks.

Native sessions and PKCE verifiers use `flutter_secure_storage`. Existing
SharedPreferences sessions/verifiers migrate to secure storage; writes are
verified before the plaintext copy is removed. A newer secure session wins over
a stale legacy copy. Storage errors never silently fall back to plaintext.
Android backup is disabled to avoid restoring encrypted secrets without their
device keys. Web retains Supabase's browser storage and does not claim native
Keystore/Keychain protection.

The Auth listener starts before the custom AppLinks callback handler, preserving
cold-start recovery events. Flutter's competing Android deep-link handler is
disabled. Duplicate callbacks are ignored; expired/invalid callbacks have a
dedicated error screen. The callback handler keeps a digest for duplicate
detection. On mobile, recovery accepts only a Supabase password recovery grant
and keeps the temporary session separate from the normal login session. The
app discards it after success or cancellation and attempts to revoke it with
Supabase. If the app is fully closed after opening the link, request a new reset
email to start another recovery session.

## Separate Google login and registration

The native app obtains Google's ID token and calls the `google-account-check`
Edge Function before calling `signInWithIdToken`. The function verifies the
signature against Google's JWKS, issuer, configured Web client audience, expiry,
and verified-email claim. Only then does its service-role client call
`jm_google_account_state`. Login checks the Google provider subject in Auth
identities, so linking a different Google email still enters the same user ID.
The SQL lookup is inaccessible to `anon` and `authenticated` roles. No passwords
or tokens are logged or stored by the function; no service-role key enters Flutter.

If verification is unavailable, the app stops instead of silently auto-registering.
Cancellation remains silent. This preflight enforces the app's separate entry
flows; it does not disable Supabase's normal auto-registration behavior for direct
Auth API callers or older app builds. Account deletion/linkage can also race with
the subsequent Auth call; this is not a server-wide signup authorization policy.

The protected SQL migration and Edge Function were deployed to `AI_Glasses_FYP`
on 10 September 2026. The legacy JWT gateway check remains enabled, matching
`supabase/config.toml`; the existing app's public anon JWT satisfies the gateway
before login, and the function separately verifies the Google token. If migrating
to new publishable keys, revisit gateway configuration as part of that migration.

For another project, apply `202609100001_google_account_check.sql`, deploy both
`index.ts` and `handler.mjs` under `google-account-check`, and configure the matching
Google Web client audience. Supabase supplies the server-only environment secrets.
Run the local handler tests and explicitly run `smoke.test.mjs` for read-only live
checks. Do not put secret keys in app configuration.

Android is the supported Google flow for this change. Browser OAuth cannot use
this native preflight, so web Google sign-in/sign-up currently shows a mobile-app
instruction; email/password on web remains available. Implement a verified browser
Google-token flow before enabling the web Google buttons again.

## Required Supabase dashboard checks

The signed-in dashboard confirmed Email, Google, Confirm Email and Manual Linking
enabled on 10 September 2026. Remaining deployment checks are listed below:

1. Authentication > Sign In / Providers: Email and Google are enabled, **Confirm
   email** is enabled, and **Manual Linking** is enabled.
2. Set the server password policy to at least 8 characters with uppercase,
   lowercase, digits and symbols. Client validation cannot secure direct API calls.
3. Authentication > URL Configuration: allow exactly `jmnotes://auth-callback`
   and `jmnotes://reset-password`. Keep any supported web callback origins too.
4. Use Supabase's generated confirmation links in the **Confirm sign up** and
   **Reset password** templates. Configure an SMTP sender for delivery to users
   outside the project team.
5. Set email OTP expiration to 3600 seconds if retaining the portfolio's
   60-minute requirement, and review the project's Auth rate limits.
6. Confirm profiles RLS permits authenticated users to read and insert their own
   ID, or that the existing Auth trigger creates the profile. The checkout has
   incremental migrations but not the full initial schema, so no guessed schema
   migration was applied.
7. The legacy `check_if_email_exists` and `check_user_exists` RPCs are closed to
   anonymous and signed-in app roles. The app uses Supabase Auth and the verified
   Google account check. The signup trigger still creates profiles.

Do not expose a service-role key in the app. Google linking is not an account
merge: identities already attached to another Supabase user are rejected.
Supabase may automatically link verified identities sharing an email address;
explicit linking is supported while signed in, including different emails.

## Offline sessions and synchronization

Initial email/Google sign-in requires internet. Afterwards the app restores the
account's session from secure device storage and opens its locally saved notes,
even if the access token needs refreshing. Background Auth stream errors are
logged; they never become account-link errors or reset password-recovery state.
Only an actual link exchange can open the account-link error screen. Sign-out
still removes the saved session; the next sign-in requires internet again.

SQLite remains the source of truth for local editing. Pending changes survive
offline use and are retried when a network becomes available, when an expired
token is refreshed, or when automatic synchronization is enabled. The app-wide
`automaticSyncProvider` uses `SyncCoordinator` to synchronize folders first,
then document content/notebook canvases (including annotations in `elements`). It honors the sync
setting; explicit manual sync can still operate with automatic sync disabled.
Network changes and token refreshes do not recreate the local library streams.

Connectivity is network availability, not proof that Wi-Fi has internet. A cloud
request may still fail; local content and pending sync flags are retained. Cloud
authorization remains enforced by Supabase, and a rejected/revoked session is
handled by the SDK's real authentication events. No service-role key or new
database policy is needed for offline local access.

Only files already stored on the device are available offline. Account changes,
Google Drive transfers, cloud-only downloads and permanent cloud deletion still
need internet. On-device image-to-text remains available with its bundled model.

Regression tests include repeated offline Auth failures without a route change,
recovery-state preservation, account-scoped reconnection with sync consent,
connectivity query/event races, and real Supabase-client requests against a local
test server to upload the latest offline edits. No production notes are changed
by those tests.

## Verification

Automated tests cover validation, duplicate-account errors, verification resend,
Google sign-in and linkage, concurrent submissions, cooldowns, recovery grants,
callback handling, logout, secure-storage migration, actual router redirects,
and responsive auth/home/settings layouts. Tests use fake Auth responses and
secure-storage mocks. An Android debug APK was also built successfully.

Still perform real-device acceptance tests after configuring Supabase:

1. Register an email account and check that sign-in waits for verification.
   Open the latest email link on the same phone and check that J&M Notes shows
   **Email confirmed**. Tap **Back to Sign In**, then sign in manually. Repeat
   with a resent email and an expired link.
2. From login, choose an unregistered Google account: expect a sign-up instruction
   and no new Auth user. Register it from **Sign up with Google**, sign out, then
   use **Sign in with Google** to return to the same account. Existing Google users
   selecting sign-up must be directed to login. Cancel both pickers: no error.
3. From the email account, link a different Google email, sign out, then sign in
   with Google. Verify the original user ID, profile, folder and note remain.
4. Request a reset, open it with the app closed and with the app already running,
   confirm matching passwords, tap **Back to Sign In**, and sign in with the new
   password. Retry an expired or used link and verify it cannot change a password.
5. Sign out offline, restart the app, and verify protected routes require login.
6. Install this update over an existing signed-in build to verify native token
   migration on the phone. A full rebuild/reinstall is required for the new
   native plugin; hot reload alone is insufficient.

iOS/macOS and web provider callbacks were not tested on this Windows host. Before
shipping those targets, complete their URL-scheme/Keychain/Google configuration
and repeat the device/browser acceptance checks.

References: [Supabase signup behavior](https://supabase.com/docs/reference/dart/auth-signup),
[identity linking](https://supabase.com/docs/guides/auth/auth-identity-linking),
[secure storage](https://pub.dev/packages/flutter_secure_storage/versions/10.3.1).
