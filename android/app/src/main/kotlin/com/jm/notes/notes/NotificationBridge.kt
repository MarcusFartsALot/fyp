package com.jm.notes

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Immediate local activity alerts. No network service or background scheduler. */
class NotificationBridge(activity: Activity, messenger: BinaryMessenger) {
    private val manager = activity.getSystemService(NotificationManager::class.java)
    private val channelId = "document_activity"

    init {
        manager.createNotificationChannel(NotificationChannel(
            channelId, "Document activity", NotificationManager.IMPORTANCE_DEFAULT
        ).apply { description = "Export completion and sync notices" })

        MethodChannel(messenger, "jm_notes/notifications").setMethodCallHandler { call, reply ->
            when (call.method) {
                "allowed" -> reply.success(manager.areNotificationsEnabled() &&
                    manager.getNotificationChannel(channelId)?.importance != NotificationManager.IMPORTANCE_NONE)
                "clear" -> { manager.cancelAll(); reply.success(null) }
                "show" -> {
                    if (!manager.areNotificationsEnabled()) {
                        reply.success(null)
                    } else {
                        val id = call.argument<Int>("id") ?: 0
                        val launch = Intent(activity, MainActivity::class.java)
                            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                        val pending = PendingIntent.getActivity(activity, 0, launch,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                        val notification = Notification.Builder(activity, channelId)
                            .setSmallIcon(R.drawable.ic_notification)
                            .setContentTitle(call.argument<String>("title"))
                            .setContentText(call.argument<String>("body"))
                            .setStyle(Notification.BigTextStyle().bigText(call.argument<String>("body")))
                            .setContentIntent(pending)
                            .setVisibility(Notification.VISIBILITY_PRIVATE)
                            .setAutoCancel(true)
                            .build()
                        try { manager.notify(id, notification); reply.success(null) }
                        catch (e: SecurityException) { reply.error("permission", "Notifications are not allowed", null) }
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }
}
