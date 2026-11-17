# Notifications

## Publish an announcement

1. Open **AI_Glasses_FYP → Table Editor → notification** in Supabase.
2. Insert one row with a **title** and **body**. Select your publisher profile in **publisher_profile_id** if you have one. Keep the generated ID and publication time.
3. Open the bell on the app’s Documents screen to check the result.

Each row is shared by signed-in users and appears in the bell with just its title and text. The feed shows the latest 100 announcements. Read status is stored on the device separately for each signed-in account. Regular app users can read announcements. Publishing, editing, and deleting are managed through Supabase administrative access.

`notification.id` identifies the notification. `notification.publisher_profile_id` references `profiles.id` and identifies who published it. A profile can publish many notifications. The publisher field is optional for system posts. If the publisher profile is deleted, the notification remains visible and its publisher field becomes empty.

## Enable Android background alerts

The bell reads from Supabase. Android background delivery uses Firebase Cloud Messaging. No device tokens or Firebase service keys are stored in the announcement table.

Firebase Cloud Messaging is available at no cost on the Spark plan. Spark requires no payment method. Supabase usage is subject to the existing project's plan. [Firebase pricing](https://firebase.google.com/pricing)

1. Open the Firebase Console and create a project on **Spark**. In the project overview, choose **Add app → Android** and register package `com.jm.notes`. Download `google-services.json` and save it as `android/app/google-services.json`. Git ignores this file. [Firebase Android setup](https://firebase.google.com/docs/android/setup)
2. In the same Firebase project, open **Project settings → Service accounts** and obtain a service account key with permission to send FCM messages. In **Supabase → Edge Functions → Secrets**, set `FCM_SERVICE_ACCOUNT` to that JSON. Set `ANNOUNCEMENT_WEBHOOK_SECRET` to a random, 32-character-or-longer value with no surrounding spaces. Keep the private key out of the app and Git. [FCM HTTP v1 authorization](https://firebase.google.com/docs/cloud-messaging/send/v1-api)
3. In Supabase, create a **Database Webhook** for **INSERT** on `public.notification`. Use **POST** with JSON to `https://ewvocnlcakdsupaiafok.supabase.co/functions/v1/push-announcement`. Add the `x-announcement-secret` header with the value from step 2. [Supabase Database Webhooks](https://supabase.com/docs/guides/database/webhooks)
4. Rebuild and install Android. Turn on **Settings → Notifications → Background notifications** and allow notifications. Put the app in the background and publish a new notification from the dashboard to test delivery.

The setting applies to this Android device. The app always keeps the bell available for signed-in accounts. Background alerts apply to new rows when the webhook is active. Editing a row changes the bell entry without sending another alert. The Android notification shows a short preview and the bell shows the full text. Android force-stop pauses delivery until the user opens the app again.
