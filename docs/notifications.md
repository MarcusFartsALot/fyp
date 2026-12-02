# Notifications

## Publish an announcement from the SQL Editor

Open **AI_Glasses_FYP → SQL Editor → New query** in Supabase. Copy one example below, replace the title and message with your own, and click **Run** once. Each run creates a new announcement for all users. [Open the project's SQL Editor](https://supabase.com/dashboard/project/ewvocnlcakdsupaiafok/sql/new)

**Example 1 — Version update**

```sql
insert into public.notification (title, body)
values (
    'Version 1.1 is available',
    'This update improves document scrolling and fixes image imports.'
)
returning id, title, published_at;
```

**Example 2 — Maintenance notice**

```sql
insert into public.notification (title, body)
values (
    'Scheduled maintenance',
    'Sync may be briefly unavailable during maintenance. You can still edit notes offline.'
)
returning id, title, published_at;
```

Titles can contain up to 120 characters and messages up to 4,000. Both are required. Supabase generates the ID and publication time and creates the recipient rows automatically. The existing webhook requests an Android push for each new row. Signed-in users can read the announcement under the bell on the **Documents** screen, and eligible devices with **Background alerts** enabled can receive a push.

### Check what was published

The insert returns the new announcement's ID and publication time. To check the latest posts without sending anything, run this query.

```sql
select id, title, body, published_at
from public.notification
order by published_at desc, id desc
limit 10;
```

Editing an existing row updates the inbox entry. The push webhook runs on inserts only.

## What the user sees

The setting is called **Background alerts**, with a bell icon. On the first bell visit on a configured Android build, the app asks **Get app updates?**. **Allow** requests Android permission when needed and enables delivery only if permission and Firebase subscription succeed. **Not now** saves an off preference. The inbox opens either way, and the invitation is not repeated after a saved choice.

Android permission and the app preference are separate gates: the switch is on only when both allow alerts. Blocking alerts in Android settings makes the switch show off on return. Restoring Android permission restores an existing enabled preference; it never overrides a deliberate off choice in the app. Previously saved choices are retained during app updates.

- Each update appears as a separate card with its publication date, title and short preview.
- Unread updates show a **New** badge. Tap a card to mark that update as read. The bell's red dot disappears when you have read all updates.
- Messages that take more than two lines show **Expand**. Expanding marks that update as read. **Show less** returns it to the two-line preview.
- Turning **Background alerts** off blocks Android alerts and clears existing app alerts from the notification tray. Updates remain available in the in-app inbox.
- The switch moves as soon as you tap it. **Turning on alerts…** appears while Firebase sets up delivery. You can turn alerts back off during setup. This switch is saved per device, and inbox read status is saved per account.

Each notification is shared by signed-in users and appears in the bell with just its title and text. The feed shows the latest 100 notifications. Supabase stores each profile's read status, and the app caches read IDs while offline. Regular app users can read notifications and update their own read status. Publishing, editing, and deleting posts are managed through Supabase administrative access.

`notification.id` identifies the notification. The super admin publishes through the Supabase dashboard and does not need an app profile. The application has no admin role; `profiles` stores ordinary users who receive notifications.

## Database relationships

Each version update is assigned to every profile through `notification_recipients`. Profiles participate only as recipients. Publishing requires Supabase administrative access; ordinary signed-in app users cannot publish notifications.

```mermaid
erDiagram
    profiles ||--o{ notification_recipients : receives
    notification ||--o{ notification_recipients : has
    notification {
        uuid id PK
        text title
        text body
        timestamptz published_at
    }
    notification_recipients {
        uuid notification_id PK, FK
        uuid profile_id PK, FK
        timestamptz read_at
    }
```

| Relationship | Cardinality and meaning |
| --- | --- |
| Recipient profile → notification_recipients | One profile has many inbox records. |
| Notification → notification_recipients | One post has many recipients. |
| Recipient profiles ↔ notifications | Many-to-many, implemented through the recipient table. |

| Table | Fields and constraints |
| --- | --- |
| `notification` | `id` is the primary key. The title, body and publication time are stored once. There is no publisher relationship to app profiles. |
| `notification_recipients` | `notification_id` and `profile_id` form a composite primary key and are foreign keys to their respective tables. Each profile can have one receipt for each notification. `read_at` is empty until the inbox is marked read. |

When an administrator inserts a notification, a database trigger creates a recipient record for each existing profile. When a new profile is created, another trigger assigns the existing notifications to it. Tapping an update marks that notification as read for the account and synchronizes that state with Supabase. Other notifications and profiles keep their own read state.

A recipient record means the notification belongs in that profile's inbox. It does not confirm delivery of an Android push alert. `read_at` records opening the individual update, rather than proof that the user understood the message.

Deleting a notification removes its recipient records. Deleting a profile removes only that profile's recipient records; shared notifications remain available to other users. Row-level security allows a user to select their own receipts and update only the `read_at` column. Trigger functions run in the private schema and create the broadcast assignments automatically.

### Report paragraph

The notification module distributes application version updates to all registered users. The super administrator publishes updates directly through the Supabase dashboard, without an administrator role or publisher profile in the application. The notification table stores each update once, including its title, message and publication time. The notification_recipients table connects notifications to user profiles and records each user's read timestamp. Each profile can receive multiple notifications, and each notification can reach multiple profiles, producing a many-to-many relationship resolved through the recipient table. A composite primary key prevents duplicate assignments for the same notification and profile. Database triggers assign newly published notifications to all existing profiles and provide existing notifications to newly created profiles. Row-level security restricts each user to viewing and updating their own read status. The application displays the shared updates in the notification bell and synchronizes read status across the user's devices. Background push delivery requires the separate Firebase Cloud Messaging configuration.

## Android push setup (already configured for this project)

The bell reads from Supabase. Android background delivery uses Firebase Cloud Messaging. No device tokens or Firebase service keys are stored in the announcement table.

Firebase Cloud Messaging is available at no cost on the Spark plan. Spark requires no payment method. Supabase usage is subject to the existing project's plan. [Firebase pricing](https://firebase.google.com/pricing)

1. Open the Firebase Console and create a project on **Spark**. In the project overview, choose **Add app → Android** and register package `com.jm.notes`. Download `google-services.json` and save it as `android/app/google-services.json`. Git ignores this file. [Firebase Android setup](https://firebase.google.com/docs/android/setup)
2. In the same Firebase project, open **Project settings → Service accounts** and obtain a service account key with permission to send FCM messages. In **Supabase → Edge Functions → Secrets**, set `FCM_SERVICE_ACCOUNT` to that JSON. Set `ANNOUNCEMENT_WEBHOOK_SECRET` to a random, 32-character-or-longer value with no surrounding spaces. Keep the private key out of the app and Git. [FCM HTTP v1 authorization](https://firebase.google.com/docs/cloud-messaging/send/v1-api)
3. In Supabase **Integrations → Webhooks**, create a **Database Webhook** for **INSERT** on `public.notification`. Use **POST** with JSON to `https://ewvocnlcakdsupaiafok.supabase.co/functions/v1/push-announcement`. Add the `x-announcement-secret` header with the value from step 2. [Supabase Database Webhooks](https://supabase.com/docs/guides/database/webhooks)
4. Rebuild and install Android. Turn on **Settings → Notifications → Background alerts** and allow notifications. Put the app in the background and use the [publishing SQL above](#publish-an-announcement-from-the-sql-editor) to test delivery.

The setting applies to this Android device. The app always keeps the bell available for signed-in accounts. Background alerts apply to new rows when the webhook is active. Editing a row changes the bell entry without sending another alert. The Android notification shows a short preview and the bell shows the full text.

### Verify another Android phone

1. Install the same Firebase-enabled APK used on the working phone. If you rebuild from a team checkout, place the `jm-notes` project's Android `google-services.json` in `android/app/` before building. Gradle reports when the build has push disabled. Firebase Cloud Messaging requires a compatible Android phone with Google Play services. [Firebase Android requirements](https://firebase.google.com/docs/cloud-messaging/android/get-started)
2. Open J&M Notes once on the phone. Turn on **Settings → Notifications → Background alerts** and allow Android notifications. In Android’s notification settings for J&M Notes, check that **App announcements** is allowed and has a sound. Check the phone’s sound mode, notification volume, and Do Not Disturb. [Android notification channels](https://developer.android.com/develop/ui/views/notifications/channels)
3. Press **Home** or swipe J&M Notes from **Recents**, then publish a new announcement. Check the Android notification shade and listen for the sound. Background delivery can vary with the phone’s battery restrictions. If the app was stopped through Android’s **Force stop** setting, open it again before testing. [Firebase background delivery](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages)
