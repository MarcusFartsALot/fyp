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
                    "bluetoothMicrophone" -> {
                        val input = manager.getDevices(AudioManager.GET_DEVICES_INPUTS).firstOrNull {
                            it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                                (android.os.Build.VERSION.SDK_INT >= 31 && it.type == AudioDeviceInfo.TYPE_BLE_HEADSET)
                        }
                        val audioConnected = input != null || manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).any {
                            it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                                (android.os.Build.VERSION.SDK_INT >= 31 && it.type == AudioDeviceInfo.TYPE_BLE_HEADSET)
                        }
                        reply.success(mapOf("connected" to audioConnected, "id" to input?.id?.toString(), "name" to input?.productName?.toString()))
                    }
                    "builtInMicrophone" -> {
                        sessionId = null
                        val device = manager.getDevices(AudioManager.GET_DEVICES_INPUTS)
                            .firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_MIC }
                        reply.success(device?.id?.toString())
                    }
                    "verifyBluetooth" -> {
                        val id = call.argument<String>("id")?.toIntOrNull()
                        val recording = manager.activeRecordingConfigurations.singleOrNull {
                            it.clientAudioSessionId > 0 && it.clientAudioSource == MediaRecorder.AudioSource.MIC
                        }
                        reply.success(id != null && recording != null && !recording.isClientSilenced && recording.audioDevice?.id == id)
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
