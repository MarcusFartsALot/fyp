package com.jm.notes

import android.app.Activity
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Experimental DAT audio is deliberately restricted to debug builds. */
class GlassesAudioBridge(activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "jm_notes/glasses_audio")
    init {
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "status" -> reply.success("Experimental DAT audio requires an Android debug build. Use Phone Microphone.")
                "stop" -> reply.success(null)
                else -> reply.error("unavailable", "DAT audio is available in debug builds only", null)
            }
        }
    }
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) = false
    fun handleIntent(intent: Intent) {}
    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) = false
    fun dispose() = channel.setMethodCallHandler(null)
}
