package com.jm.notes

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.SystemClock
import android.util.Log
import android.os.Build
import com.meta.wearable.dat.camera.Camera
import com.meta.wearable.dat.camera.addCamera
import com.meta.wearable.dat.camera.types.AudioCodec
import com.meta.wearable.dat.camera.types.AudioSampleRate
import com.meta.wearable.dat.camera.types.StreamConfiguration
import com.meta.wearable.dat.camera.types.StreamError
import com.meta.wearable.dat.camera.types.StreamState
import com.meta.wearable.dat.camera.types.VideoQuality
import com.meta.wearable.dat.core.Wearables
import com.meta.wearable.dat.core.selectors.SpecificDeviceSelector
import com.meta.wearable.dat.core.session.DeviceSession
import com.meta.wearable.dat.core.session.DeviceSessionState
import com.meta.wearable.dat.core.types.DeviceSessionError
import com.meta.wearable.dat.core.types.DeviceCompatibility
import com.meta.wearable.dat.core.types.LinkState
import com.meta.wearable.dat.core.types.Permission
import com.meta.wearable.dat.core.types.PermissionStatus
import com.meta.wearable.dat.core.types.RegistrationError
import com.meta.wearable.dat.core.types.WearablesError
import com.meta.wearable.dat.core.types.RegistrationState
import com.meta.wearable.dat.inputs.addInputs
import com.meta.wearable.dat.inputs.types.CapturePressType
import com.meta.wearable.dat.inputs.types.InputEvent
import com.meta.wearable.dat.inputs.types.InputSource
import com.meta.wearable.dat.inputs.types.InputsConfiguration
import com.meta.wearable.dat.inputs.types.InputsState
import kotlinx.coroutines.flow.filterNotNull
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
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
    private var buttonPress: CompletableDeferred<Unit>? = null
    private var stopPress: CompletableDeferred<Unit>? = null
    private var streaming = false
    private var session: DeviceSession? = null
    private var camera: Camera? = null
    private var permissionReply: CancellableContinuation<Boolean>? = null
    private var androidPermissionReply: CancellableContinuation<Boolean>? = null
    private val permissionContract = Wearables.RequestPermissionContract()
    private var initialized = false
    private var registrationReturned: CompletableDeferred<Unit>? = null
    private val permissionCode = 4831
    private val androidPermissionCode = 4832

    init {
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink) { sink = eventSink }
            override fun onCancel(arguments: Any?) { stop(); sink = null }
        })
        methods.setMethodCallHandler { call, reply ->
            when (call.method) {
                "stop" -> scope.launch {
                    startJob?.cancelAndJoin()
                    stop()
                    reply.success(null)
                }
                "status" -> {
                    try {
                        ensureInitialized()
                        val state = Wearables.registrationState.value
                        val connected = Wearables.devicesMetadata.values.map { it.value }
                            .filter { it.linkState == LinkState.CONNECTED }
                        reply.success(when {
                            state != RegistrationState.REGISTERED -> "Not registered. Connect with Meta AI first."
                            connected.isEmpty() -> "No glasses connected. Wear and connect your glasses in Meta AI."
                            else -> connected.joinToString { "${it.name}: ${it.compatibility}" }
                        })
                    } catch (e: Exception) { reply.error("dat_unavailable", e.message ?: "Open Meta AI and check your glasses connection", null) }
                }
                "connectionInfo" -> scope.launch {
                    try {
                        if (!hasAndroidAudioPermissions()) {
                            reply.success(mapOf("needsAndroidAccess" to true))
                            return@launch
                        }
                        ensureInitialized()
                        val registered = Wearables.registrationState.value == RegistrationState.REGISTERED
                        val linked = Wearables.devicesMetadata.values.any { it.value.linkState == LinkState.CONNECTED }
                        val permitted = registered && withTimeoutOrNull(4_000) {
                            Wearables.checkPermissionStatus(Permission.CAMERA).getOrThrow() == PermissionStatus.Granted &&
                                Wearables.checkPermissionStatus(Permission.MICROPHONE).getOrThrow() == PermissionStatus.Granted
                        } == true
                        reply.success(mapOf("registered" to registered, "connected" to linked, "permitted" to permitted))
                    } catch (e: Exception) {
                        reply.error("connection_unknown", "Could not check the connection. Open Meta AI and check the glasses pairing.", null)
                    }
                }
                "isConnected" -> try {
                    val connected = if (Build.VERSION.SDK_INT >= 31 && activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) false
                    else {
                        ensureInitialized()
                        Wearables.devicesMetadata.values.any { it.value.linkState == LinkState.CONNECTED }
                    }
                    reply.success(connected)
                } catch (e: Exception) {
                    reply.error("connection_unknown", "Could not check the glasses connection", null)
                }
                "canListen" -> {
                    scope.launch {
                        reply.success(withTimeoutOrNull(4_000) { canListen() } ?: false)
                    }
                }
                "register" -> {
                    if (startJob?.isActive == true || session != null) {
                        reply.error("busy", "Glasses session is busy", null)
                    } else {
                        startJob = scope.launch {
                            try {
                                check(requestAndroidPermissions()) { "Bluetooth, camera or microphone permission denied" }
                                ensureInitialized()
                                registerIfNeeded()
                                check(requestDatPermission(Permission.CAMERA)) { "Allow the glasses camera stream in Meta AI to enable glasses audio" }
                                check(requestDatPermission(Permission.MICROPHONE)) { "Allow the glasses microphone in Meta AI to record audio" }
                                reply.success(null)
                            } catch (e: Exception) { reply.error("registration", e.message, null) }
                        }
                    }
                }
                "armButton" -> {
                    if (startJob?.isActive == true || session != null) {
                        reply.error("busy", "Glasses session is busy", null)
                    } else {
                        startJob = scope.launch {
                            try {
                                withTimeout(90_000) { armButton() }
                                reply.success(null)
                            } catch (e: Exception) {
                                stop()
                                reply.error("button_setup", e.message ?: "Could not enable the glasses button", null)
                            }
                        }
                    }
                }
                "waitForButton", "waitForStopButton" -> {
                    val press = if (call.method == "waitForButton") buttonPress else stopPress
                    scope.launch {
                        try {
                            checkNotNull(press) { "Glasses button disconnected. Prepare it again." }.await()
                            reply.success(null)
                        } catch (e: Exception) {
                            reply.error("button_unavailable", e.message, null)
                        }
                    }
                }
                "start" -> {
                    if (startJob?.isActive == true || camera != null) {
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

    private fun hasAndroidAudioPermissions(): Boolean = (Build.VERSION.SDK_INT < 31 ||
            activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED) &&
            activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED &&
            activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    private suspend fun canListen(): Boolean {

        return hasAndroidAudioPermissions() && session == null && startJob?.isActive != true && runCatching {
            ensureInitialized()
            Wearables.registrationState.value == RegistrationState.REGISTERED &&
                Wearables.devicesMetadata.values.any {
                    it.value.linkState == LinkState.CONNECTED && it.value.compatibility == DeviceCompatibility.COMPATIBLE
                } && Wearables.checkPermissionStatus(Permission.CAMERA).getOrThrow() == PermissionStatus.Granted &&
                Wearables.checkPermissionStatus(Permission.MICROPHONE).getOrThrow() == PermissionStatus.Granted
        }.getOrDefault(false)
    }

    private fun ensureInitialized() {
        if (initialized) return
        Wearables.initialize(activity.applicationContext).fold(
            onSuccess = { initialized = true },
            onFailure = { error, _ ->
                if (error == WearablesError.ALREADY_INITIALIZED) initialized = true
                else throw IllegalStateException("Could not start Meta DAT: ${error.description}")
            },
        )
    }

    private suspend fun registerIfNeeded() {
        val state = withTimeoutOrNull(10_000) {
            Wearables.registrationState.first { it != RegistrationState.UNAVAILABLE }
        } ?: error("Open Meta AI and check that your glasses are paired, then try again")
        if (state == RegistrationState.REGISTERED) return

        val completed = withTimeoutOrNull(90_000) {
            coroutineScope {
                val returned = CompletableDeferred<Unit>()
                registrationReturned = returned
                val errors = launch(start = CoroutineStart.UNDISPATCHED) {
                    val error = Wearables.registrationErrorStream.first { it != RegistrationError.ALREADY_REGISTERED }
                    throw IllegalStateException("Meta AI registration failed: ${error.description}")
                }
                try {
                    var registering = state == RegistrationState.REGISTERING
                    if (!registering) Wearables.startRegistration(activity)
                    Wearables.registrationState.first {
                        if (it == RegistrationState.REGISTERING) registering = true
                        check(!(registering && it == RegistrationState.AVAILABLE)) {
                            "Registration was cancelled. Tap Register glasses to try again."
                        }
                        it == RegistrationState.REGISTERED
                    }
                    returned.await()
                    true
                } finally {
                    registrationReturned = null
                    errors.cancel()
                }
            }
        }
        check(completed == true) { "Registration timed out. Complete the connection in Meta AI, then return to J&M Notes." }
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

    private suspend fun openDeviceSession(): DeviceSession {
        check(requestAndroidPermissions()) { "Bluetooth, camera or microphone permission denied" }
        ensureInitialized()
        check(Wearables.registrationState.value == RegistrationState.REGISTERED) { "Connect this app with Meta AI first" }
        check(requestDatPermission(Permission.CAMERA)) { "Meta DAT camera permission denied" }
        check(requestDatPermission(Permission.MICROPHONE)) { "Meta DAT microphone permission denied" }
        val device = Wearables.devicesMetadata.entries.firstOrNull {
            it.value.value.linkState == LinkState.CONNECTED &&
                it.value.value.compatibility == DeviceCompatibility.COMPATIBLE
        } ?: error("No compatible glasses are connected. Check glasses firmware and Meta AI")
        val current = Wearables.createSession(SpecificDeviceSelector(device.key)).getOrThrow()
        session = current
        collectors += scope.launch {
            current.errors.collect { error ->
                if (error != DeviceSessionError.DWA_OUT_OF_STU_RANGE) {
                    fail("Glasses session ended: ${error.description}")
                }
            }
        }
        current.start()
        withTimeout(20_000) { current.state.first { it == DeviceSessionState.STARTED } }
        return current
    }

    private suspend fun armButton() {
        val current = openDeviceSession()
        val press = CompletableDeferred<Unit>()
        buttonPress = press
        val stop = CompletableDeferred<Unit>()
        stopPress = stop
        // A session can stop delivering inputs without emitting an input error.
        // Wake the foreground listener so it can release and reacquire DAT.
        collectors += scope.launch(start = CoroutineStart.UNDISPATCHED) {
            current.state.first { it != DeviceSessionState.STARTED }
            val failure = IllegalStateException("Glasses device session is no longer active")
            press.completeExceptionally(failure)
            stop.completeExceptionally(failure)
        }
        val inputs = GlassesSdkExecutor.shared.call("enable the glasses capture button", timeoutMs = 4_000) {
            current.addInputs(InputsConfiguration(sources = setOf(InputSource.CAPTURE_BUTTON), consumeBack = false)).getOrThrow()
        }
        collectors += scope.launch(start = CoroutineStart.UNDISPATCHED) {
            inputs.events.collect { event ->
                if (event is InputEvent.Capture && event.source == InputSource.CAPTURE_BUTTON &&
                    inputs.state.value == InputsState.ACTIVE) {
                    when (event.pressType) {
                        CapturePressType.HOLD -> press.complete(Unit)
                        CapturePressType.SHORT_PRESS -> if (streaming) stop.complete(Unit)
                        else -> Unit
                    }
                }
            }
        }
        collectors += scope.launch(start = CoroutineStart.UNDISPATCHED) {
            inputs.errors.filterNotNull().first()
            val failure = IllegalStateException("Glasses button disconnected. Prepare it again.")
            press.completeExceptionally(failure)
            stop.completeExceptionally(failure)
        }
        val activated = CompletableDeferred<Unit>()
        collectors += scope.launch(start = CoroutineStart.UNDISPATCHED) {
            inputs.state.collect { state ->
                if (state == InputsState.ACTIVE) activated.complete(Unit)
                else if (activated.isCompleted) {
                    val failure = IllegalStateException("Glasses button input became inactive")
                    press.completeExceptionally(failure)
                    stop.completeExceptionally(failure)
                }
            }
        }
        withTimeout(10_000) { activated.await() }
    }

    private suspend fun start() {
        check(sink != null) { "Subscribe to glasses audio before starting" }
        if (session == null) armButton() // Resume reopens the input listener along with the microphone.
        val current = checkNotNull(session)
        val attached = current.addCamera(StreamConfiguration(
            audioCodec = AudioCodec.PCM(AudioSampleRate.RATE_16000, 1),
            videoQuality = VideoQuality.LOW, frameRate = 2,
        )).getOrThrow()
        camera = attached
        var lastAudioMs = SystemClock.elapsedRealtime()
        collectors += scope.launch(Dispatchers.IO, start = CoroutineStart.UNDISPATCHED) {
            // Flow delivers frames serially. Equal presentation timestamps alone
            // do not establish that two PCM buffers contain the same samples.
            attached.stream.audioStream.collect { frame ->
                val buffer = frame.buffer.duplicate()
                if (buffer.hasRemaining()) {
                    val bytes = ByteArray(buffer.remaining())
                    buffer.get(bytes)
                    withContext(Dispatchers.Main) {
                        lastAudioMs = SystemClock.elapsedRealtime()
                        sink?.success(bytes)
                    }
                }
            }
        }
        collectors += scope.launch {
            attached.stream.errorStream.collect { error ->
                if (error == StreamError.STREAM_ERROR) {
                    Log.w("JMGlassesAudio", "Stream warning; monitoring PCM delivery")
                } else {
                    fail("Glasses microphone stopped: ${error.description}")
                }
            }
        }
        collectors += scope.launch {
            var wasStreaming = false
            attached.stream.state.collect { state ->
                if (state == StreamState.STREAMING) wasStreaming = true
                if (wasStreaming && state in listOf(StreamState.STOPPED, StreamState.CLOSED)) {
                    fail("Glasses stream interrupted. Stop and restart the recording")
                }
            }
        }
        attached.stream.start().getOrThrow()
        withTimeout(20_000) { attached.stream.state.first { it == StreamState.STREAMING } }
        streaming = true
        lastAudioMs = SystemClock.elapsedRealtime()
        collectors += scope.launch {
            while (streaming) {
                delay(2_000)
                if (SystemClock.elapsedRealtime() - lastAudioMs >= 15_000) {
                    fail("No audio received from the glasses for 15 seconds. Check the glasses connection.")
                    break
                }
            }
        }
    }

    private fun fail(message: String) {
        Log.w("JMGlassesAudio", message)
        sink?.error("dat_audio", message, null)
        stop()
    }
    private fun stop() {
        buttonPress?.cancel(CancellationException("Glasses connection closed."))
        buttonPress = null
        streaming = false
        stopPress?.cancel(CancellationException("Glasses connection closed."))
        stopPress = null
        collectors.forEach { it.cancel() }; collectors.clear()
        runCatching { camera?.stop() }; camera = null
        runCatching { session?.stop() }; session = null
    }
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != permissionCode) {
            registrationReturned?.complete(Unit)
            return false
        }
        val granted = runCatching { permissionContract.parseResult(resultCode, data).getOrThrow() == PermissionStatus.Granted }.getOrDefault(false)
        permissionReply?.let { if (it.isActive) it.resume(granted) }; permissionReply = null
        return true
    }
    fun handleIntent(intent: Intent) {
        if (intent.data?.scheme != "jmnotesdat") return
        runCatching {
            ensureInitialized()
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
