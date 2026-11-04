package com.jm.notes

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.meta.wearable.dat.camera.Camera
import com.meta.wearable.dat.camera.addCamera
import com.meta.wearable.dat.camera.types.AudioCodec
import com.meta.wearable.dat.camera.types.AudioSampleRate
import com.meta.wearable.dat.camera.types.StreamConfiguration
import com.meta.wearable.dat.camera.types.StreamState
import com.meta.wearable.dat.camera.types.VideoQuality
import com.meta.wearable.dat.core.Wearables
import com.meta.wearable.dat.core.selectors.SpecificDeviceSelector
import com.meta.wearable.dat.core.session.DeviceSession
import com.meta.wearable.dat.core.session.DeviceSessionState
import com.meta.wearable.dat.core.types.DeviceCompatibility
import com.meta.wearable.dat.core.types.LinkState
import com.meta.wearable.dat.core.types.Permission
import com.meta.wearable.dat.core.types.PermissionStatus
import com.meta.wearable.dat.core.types.RegistrationState
import com.meta.wearable.dat.mockdevice.MockDeviceKit
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlin.coroutines.resume

/** Physical glasses only. DAT 1.0.1 experimental camera-backed PCM audio. */
class GlassesAudioBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val methods = MethodChannel(messenger, "jm_notes/glasses_audio")
    private val events = EventChannel(messenger, "jm_notes/glasses_pcm")
    private var sink: EventChannel.EventSink? = null
    private var startJob: Job? = null
    private val collectors = mutableListOf<Job>()
    private var session: DeviceSession? = null
    private var camera: Camera? = null
    private var permissionReply: CancellableContinuation<Boolean>? = null
    private var androidPermissionReply: CancellableContinuation<Boolean>? = null
    private val permissionContract = Wearables.RequestPermissionContract()
    private val permissionCode = 4831
    private val androidPermissionCode = 4832

    init {
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink) { sink = eventSink }
            override fun onCancel(arguments: Any?) { stop(); sink = null }
        })
        methods.setMethodCallHandler { call, reply ->
            when (call.method) {
                "stop" -> { startJob?.cancel(); stop(); reply.success(null) }
                "status" -> {
                    try {
                        Wearables.initialize(activity).getOrThrow()
                        val state = Wearables.registrationState.value
                        val connected = Wearables.devicesMetadata.values.map { it.value }
                            .filter { it.linkState == LinkState.CONNECTED }
                        reply.success(when {
                            state != RegistrationState.REGISTERED -> "Not registered. Connect with Meta AI first."
                            connected.isEmpty() -> "No glasses connected. Wear and connect your glasses in Meta AI."
                            else -> connected.joinToString { "${it.name}: ${it.compatibility}" }
                        })
                    } catch (e: Exception) { reply.error("dat_unavailable", "Meta DAT unavailable; check Meta AI setup", null) }
                }
                "register" -> {
                    if (startJob?.isActive == true || session != null) {
                        reply.error("busy", "Glasses session is busy", null)
                    } else {
                        startJob = scope.launch {
                            try {
                                check(requestAndroidPermissions()) { "Bluetooth, camera or microphone permission denied" }
                                Wearables.initialize(activity).getOrThrow()
                                Wearables.startRegistration(activity)
                                reply.success(null)
                            } catch (e: Exception) { reply.error("registration", e.message, null) }
                        }
                    }
                }
                "start" -> {
                    if (startJob?.isActive == true || session != null) {
                        reply.error("busy", "Glasses session is already active", null)
                    } else {
                        startJob = scope.launch {
                            try {
                                withTimeout(90_000) { start() }
                                reply.success(null)
                            } catch (e: CancellationException) {
                                stop(); reply.error("cancelled", "Glasses setup cancelled or timed out", null)
                            } catch (e: Exception) {
                                stop(); reply.error("glasses_audio", e.message ?: "DAT audio unavailable; use Phone Microphone", null)
                            }
                        }
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    private suspend fun requestAndroidPermissions(): Boolean {
        val wanted = mutableListOf(Manifest.permission.CAMERA, Manifest.permission.RECORD_AUDIO)
        if (Build.VERSION.SDK_INT >= 31) wanted.add(Manifest.permission.BLUETOOTH_CONNECT)
        val missing = wanted.filter { activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isEmpty()) return true
        return suspendCancellableCoroutine { continuation ->
            androidPermissionReply = continuation
            continuation.invokeOnCancellation { androidPermissionReply = null }
            activity.requestPermissions(missing.toTypedArray(), androidPermissionCode)
        }
    }

    private suspend fun requestDatPermission(permission: Permission): Boolean {
        if (Wearables.checkPermissionStatus(permission).getOrThrow() == PermissionStatus.Granted) return true
        return suspendCancellableCoroutine { continuation ->
            permissionReply = continuation
            continuation.invokeOnCancellation { permissionReply = null }
            activity.startActivityForResult(permissionContract.createIntent(activity, permission), permissionCode)
        }
    }

    private suspend fun start() {
        check(sink != null) { "Subscribe to glasses audio before starting" }
        check(!MockDeviceKit.getInstance(activity).isEnabled) { "Close the mock photo session before using real glasses" }
        check(requestAndroidPermissions()) { "Bluetooth, camera or microphone permission denied" }
        Wearables.initialize(activity).getOrThrow()
        check(Wearables.registrationState.value == RegistrationState.REGISTERED) { "Connect this app with Meta AI first" }
        check(requestDatPermission(Permission.CAMERA)) { "Meta DAT camera permission denied" }
        check(requestDatPermission(Permission.MICROPHONE)) { "Meta DAT microphone permission denied" }
        val device = Wearables.devicesMetadata.entries.firstOrNull {
            it.value.value.linkState == LinkState.CONNECTED &&
                it.value.value.compatibility == DeviceCompatibility.COMPATIBLE
        } ?: error("No compatible glasses are connected. Check glasses firmware and Meta AI")
        val current = Wearables.createSession(SpecificDeviceSelector(device.key)).getOrThrow()
        session = current
        collectors += scope.launch { current.errors.collect { fail("Glasses disconnected or session failed: ${it.description}") } }
        current.start()
        withTimeout(20_000) { current.state.first { it == DeviceSessionState.STARTED } }
        val attached = current.addCamera(StreamConfiguration(
            audioCodec = AudioCodec.PCM(AudioSampleRate.RATE_16000, 1),
            videoQuality = VideoQuality.LOW, frameRate = 2,
        )).getOrThrow()
        camera = attached
        collectors += scope.launch(Dispatchers.IO, start = CoroutineStart.UNDISPATCHED) {
            var lastTimestamp = -1L
            attached.stream.audioStream.collect { frame ->
                if (frame.presentationTimeUs <= lastTimestamp) {
                    withContext(Dispatchers.Main) { fail("Glasses audio arrived out of order; retry") }
                } else {
                    lastTimestamp = frame.presentationTimeUs
                    val buffer = frame.buffer.duplicate()
                    val bytes = ByteArray(buffer.remaining())
                    buffer.get(bytes)
                    withContext(Dispatchers.Main) { sink?.success(bytes) }
                }
            }
        }
        collectors += scope.launch { attached.stream.errorStream.collect { fail("DAT audio stream failed: ${it.description}") } }
        collectors += scope.launch {
            var wasStreaming = false
            attached.stream.state.collect { state ->
                if (state == StreamState.STREAMING) wasStreaming = true
                if (wasStreaming && state in listOf(StreamState.STOPPED, StreamState.CLOSED, StreamState.PAUSED)) {
                    fail("Glasses stream interrupted. Stop and restart the recording")
                }
            }
        }
        attached.stream.start().getOrThrow()
        withTimeout(20_000) { attached.stream.state.first { it == StreamState.STREAMING } }
    }

    private fun fail(message: String) {
        sink?.error("dat_audio", message, null)
        stop()
    }
    private fun stop() {
        collectors.forEach { it.cancel() }; collectors.clear()
        runCatching { camera?.stop() }; camera = null
        runCatching { session?.stop() }; session = null
    }
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != permissionCode) return false
        val granted = runCatching { permissionContract.parseResult(resultCode, data).getOrThrow() == PermissionStatus.Granted }.getOrDefault(false)
        permissionReply?.let { if (it.isActive) it.resume(granted) }; permissionReply = null
        return true
    }
    fun handleIntent(intent: Intent) {
        if (intent.data?.scheme != "jmnotesdat") return
        runCatching {
            Wearables.initialize(activity).getOrThrow()
            Wearables.handleIntent(intent) { request -> request.continueRegistration(activity) }
        }
    }
    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != androidPermissionCode) return false
        androidPermissionReply?.let { if (it.isActive) it.resume(grantResults.isNotEmpty() && grantResults.all { result -> result == PackageManager.PERMISSION_GRANTED }) }
        androidPermissionReply = null
        return true
    }
    fun dispose() {
        startJob?.cancel(); stop(); scope.cancel()
        methods.setMethodCallHandler(null); events.setStreamHandler(null); sink = null
    }
}
