package com.jm.notes

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRecorder
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Verifies the physical route requested by record; never enables Bluetooth SCO. */
class AudioRouteBridge(context: Context, messenger: BinaryMessenger) {
    private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val channel = MethodChannel(messenger, "jm_notes/audio_route")
    private var sessionId: Int? = null

    init {
        channel.setMethodCallHandler { call, reply ->
            try {
                when (call.method) {
                    "builtInMicrophone" -> {
                        sessionId = null
                        val device = manager.getDevices(AudioManager.GET_DEVICES_INPUTS)
                            .firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_MIC }
                        reply.success(device?.id?.toString())
                    }
                    "verifyBuiltIn" -> {
                        // Other apps' sessions are anonymized. Reject ambiguity
                        // rather than trusting a route belonging to another recorder.
                        val own = manager.activeRecordingConfigurations.filter {
                            it.clientAudioSessionId > 0 && it.clientAudioSource == MediaRecorder.AudioSource.MIC
                        }
                        val recording = own.singleOrNull()
                        val valid = recording != null && !recording.isClientSilenced &&
                            recording.audioDevice?.type == AudioDeviceInfo.TYPE_BUILTIN_MIC &&
                            (sessionId == null || sessionId == recording.clientAudioSessionId)
                        if (valid) sessionId = recording!!.clientAudioSessionId
                        reply.success(valid)
                    }
                    else -> reply.notImplemented()
                }
            } catch (e: Exception) {
                reply.error("audio_route", "Could not verify the phone microphone route", null)
            }
        }
    }
    fun dispose() = channel.setMethodCallHandler(null)
}
