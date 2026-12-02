package com.jm.notes

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.util.Log
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private const val CHANNEL = "app_announcements"
private const val TOPIC = "app_announcements"
private const val ENABLED = "enabled"
// Method-channel calls and task completions run on Android's main thread.
private var subscriptionRevision = 0L

private fun pushPreferences(context: Context) =
    context.getSharedPreferences("announcement_push", Context.MODE_PRIVATE)

private fun announcementManager(context: Context): NotificationManager =
    context.getSystemService(NotificationManager::class.java).apply {
        createNotificationChannel(
            NotificationChannel(CHANNEL, "App announcements", NotificationManager.IMPORTANCE_DEFAULT)
        )
    }

private fun NotificationManager.allowsAnnouncements() =
    areNotificationsEnabled() && getNotificationChannel(CHANNEL).importance != NotificationManager.IMPORTANCE_NONE

class NotificationBridge(activity: Activity, messenger: BinaryMessenger) {
    init {
        val manager = announcementManager(activity)
        manager.deleteNotificationChannel("document_activity")
        val preferences = pushPreferences(activity)
        MethodChannel(messenger, "jm_notes/notifications").setMethodCallHandler { call, reply ->
            val configured = FirebaseApp.getApps(activity).isNotEmpty()
            when (call.method) {
                "status" -> reply.success(mapOf(
                    "configured" to configured,
                    "allowed" to manager.allowsAnnouncements(),
                    "enabled" to preferences.getBoolean(ENABLED, false),
                    "hasChoice" to preferences.contains(ENABLED)
                ))
                "setEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    if (!configured || (enabled && !manager.allowsAnnouncements())) {
                        reply.success(false)
                    } else {
                        val messaging = FirebaseMessaging.getInstance()
                        val revision = ++subscriptionRevision
                        val previous = preferences.getBoolean(ENABLED, false)
                        preferences.edit().putBoolean(ENABLED, enabled).apply()
                        messaging.isAutoInitEnabled = enabled
                        val subscription = if (enabled) {
                            messaging.subscribeToTopic(TOPIC)
                        } else {
                            manager.activeNotifications.filter { it.notification.channelId == CHANNEL }
                                .forEach { manager.cancel(it.tag, it.id) }
                            messaging.unsubscribeFromTopic(TOPIC)
                        }
                        if (enabled) {
                            subscription.addOnCompleteListener { task ->
                                if (revision != subscriptionRevision) {
                                    reply.success(false)
                                } else if (task.isSuccessful) {
                                    reply.success(true)
                                } else {
                                    preferences.edit().putBoolean(ENABLED, previous).apply()
                                    messaging.isAutoInitEnabled = previous
                                    reply.error("push_subscription", "Could not enable alerts. Try again when online.", null)
                                }
                            }
                        } else {
                            // Local preference blocks delivery immediately, even offline.
                            subscription.addOnFailureListener {
                                Log.w("Announcements", "Could not unsubscribe yet; local alerts are disabled.", it)
                            }
                            reply.success(true)
                        }
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }
}

class AnnouncementMessagingService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        if (!pushPreferences(this).getBoolean(ENABLED, false)) return
        val id = message.data["id"] ?: return
        val title = message.data["title"] ?: return
        val body = message.data["body"] ?: return
        val manager = announcementManager(this)
        if (!manager.allowsAnnouncements()) return

        val intent = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val openApp = PendingIntent.getActivity(this, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val alert = Notification.Builder(this, CHANNEL)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setSmallIcon(R.drawable.ic_notification)
            .setContentIntent(openApp)
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(id, 0, alert)
        } catch (_: SecurityException) {
            // The user may have revoked permission while the message was arriving.
        }
    }
}
