package com.jm.notes

import android.os.SystemClock
import android.util.Log
import com.meta.wearable.dat.camera.Camera
import com.meta.wearable.dat.camera.Stream
import com.meta.wearable.dat.camera.addCamera
import com.meta.wearable.dat.camera.types.StreamConfiguration
import com.meta.wearable.dat.camera.types.StreamError
import com.meta.wearable.dat.camera.types.StreamState
import com.meta.wearable.dat.camera.types.VideoQuality
import com.meta.wearable.dat.core.session.DeviceSession
import com.meta.wearable.dat.core.Wearables
import com.meta.wearable.dat.core.selectors.AutoDeviceSelector
import com.meta.wearable.dat.core.session.DeviceSessionState
import com.meta.wearable.dat.core.types.DeviceCompatibility
import com.meta.wearable.dat.core.types.DeviceSessionError
import com.meta.wearable.dat.core.types.DonState
import com.meta.wearable.dat.core.types.HingeState
import com.meta.wearable.dat.inputs.addInputs
import com.meta.wearable.dat.inputs.types.CapturePressType
import com.meta.wearable.dat.inputs.types.InputEvent
import com.meta.wearable.dat.inputs.types.InputSource
import com.meta.wearable.dat.inputs.types.InputsConfiguration
import com.meta.wearable.dat.inputs.types.InputsState
import io.flutter.view.TextureRegistry
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File

private const val PREVIEW_FRAME_RATE = 30

/** Preview for framing, then a full-resolution still, keeping one parent connection. */
internal class GlassesLiveSession(
    private val textures: TextureRegistry,
    private val emit: (Map<String, Any?>) -> Unit,
    private val inbox: GlassesPhotoInbox,
    private val owner: String,
    private val sdk: GlassesSdkExecutor = GlassesSdkExecutor.shared,
    private val onCaptureAccepted: () -> Unit = {},
) {
    private val captures = Channel<String>(1)
    private var ready = false
    private var taking = false
    private var completed = false
    private var hardwareReady = false

    fun capture(source: String): Boolean {
        if (!ready || taking || completed) return false
        taking = true
        if (!captures.trySend(source).isSuccess) { taking = false; return false }
        onCaptureAccepted()
        return true
    }

    @Suppress("DEPRECATION")
    suspend fun run(output: File, onReady: (Map<String, Any?>) -> Unit): Unit = coroutineScope {
        val jobs = mutableListOf<Job>()
        val previewJobs = mutableListOf<Job>()
        val session = sdk.call("open the glasses session", onDiscard = { it: DeviceSession -> it.stop() }) {
            Wearables.createSession(AutoDeviceSelector()).fold(
                onSuccess = { it }, onFailure = { error, _ -> throw sessionFailure(error) },
            )
        }
        var camera: Camera? = null
        var activeStream: Stream? = null
        var preview: GlassesPreviewDecoder? = null
        val configuration = StreamConfiguration(
            // Smooth framing preview. Standalone FULL capture happens only
            // after this stream stops and keeps its own resolution/quality.
            audioCodec = null, videoQuality = VideoQuality.HIGH, frameRate = PREVIEW_FRAME_RATE, compressVideo = true,
        )

        suspend fun stopPreview() {
            ready = false
            previewJobs.forEach { it.cancel() }
            previewJobs.forEach { it.join() }
            previewJobs.clear()
            val stream = activeStream
            activeStream = null
            if (stream != null) {
                sdk.call("release the preview camera") { stream.stop() }
                bounded(5_000, "camera_switch_timeout", "The preview could not release the camera for a photo\nTry again") {
                    stream.state.first { it == StreamState.STOPPED || it == StreamState.CLOSED }
                }
            }
        }

        suspend fun openPreview(renderer: GlassesPreviewDecoder) {
            val opening = SystemClock.elapsedRealtime()
            renderer.reset()
            val added = sdk.call("attach the preview camera") { session.addCamera(configuration).fold(onSuccess = { it }, onFailure = { error, _ -> throw sessionFailure(error) }) }
            camera = added
            val stream = sdk.call("prepare the live camera") { added.stream }
            activeStream = stream
            previewJobs += launch(Dispatchers.Default, start = CoroutineStart.UNDISPATCHED) { stream.videoStream.collect { renderer.render(it) } }
            previewJobs += launch(start = CoroutineStart.UNDISPATCHED) {
                stream.errorStream.collect { error ->
                    val health = session.deviceInfo.value
                    Log.w("JMGlassesCapture", "Stream error=${error.name} battery=${health.batteryLevel} thermal=${health.thermalLevel} link=${health.linkState}")
                    when (error) {
                        StreamError.STREAM_ERROR -> Log.w("JMGlassesCapture", "Nonfatal stream warning: ${error.name}")
                        StreamError.HINGE_CLOSED -> throw CaptureFailure("glasses_folded", "The glasses were folded\nUnfold them and open the camera again")
                        StreamError.PERMISSIONS_DENIED -> throw CaptureFailure("camera_permission_denied", "Camera access changed\nApprove it in Meta AI and try again")
                        StreamError.BATTERY_LOW -> throw CaptureFailure("battery_low", "Charge the glasses before continuing the camera session")
                        StreamError.THERMAL_HOT -> throw CaptureFailure("device_health", "The glasses are too warm for the camera\nLet them cool down before trying again")
                        StreamError.PEAK_POWER_LIMIT -> throw CaptureFailure("device_health", "The glasses reached their camera power limit\nLet them rest before trying again")
                        StreamError.TIMEOUT -> throw CaptureFailure("preview_timeout", "The glasses stopped sending the live image\nOpen the camera again to retry")
                        else -> throw CaptureFailure("preview_failed", "The live camera stopped\nKeep the glasses nearby and try opening it again")
                    }
                }
            }
            previewJobs += launch(start = CoroutineStart.UNDISPATCHED) {
                var active = false
                stream.state.collect { state ->
                    when (state) {
                        StreamState.STREAMING -> {
                            active = true
                            ready = renderer.firstFrame.isCompleted
                            emit(mapOf("stage" to "live"))
                        }
                        StreamState.PAUSED -> { ready = false; emit(mapOf("stage" to "paused")) }
                        StreamState.CLOSED, StreamState.STOPPED -> if (active) throw CaptureFailure("disconnected", "The live camera disconnected\nOpen it again to continue")
                        else -> Unit
                    }
                }
            }
            sdk.call("start the live camera") { stream.start().fold(onSuccess = {}, onFailure = { _, _ -> throw CaptureFailure("preview_failed", "Could not start the live camera\nReconnect in Meta AI and try again") }) }
            bounded(30_000, "preview_timeout", "No live image arrived\nKeep the glasses on and nearby, then try again") { renderer.firstFrame.await() }
            Log.i("JMGlassesCapture", "Preview readyMs=${SystemClock.elapsedRealtime() - opening} size=${renderer.width}x${renderer.height} requestedFps=$PREVIEW_FRAME_RATE")
            ready = stream.state.value == StreamState.STREAMING
            emit(mapOf("stage" to if (ready) "live" else "paused"))
        }

        try {
            jobs += launch(start = CoroutineStart.UNDISPATCHED) { monitorErrors(session) }
            val connected = CompletableDeferred<Unit>()
            // Subscribe before start: STOPPED can be an initial replay, not a rejection.
            jobs += launch(start = CoroutineStart.UNDISPATCHED) {
                var active = false
                session.state.collect { state ->
                    Log.i("JMGlassesCapture", "Parent session state=$state")
                    when (state) {
                        DeviceSessionState.STARTING -> active = true
                        DeviceSessionState.STARTED -> {
                            active = true
                            connected.complete(Unit)
                            if (activeStream != null && preview?.firstFrame?.isCompleted == true && activeStream?.state?.value == StreamState.STREAMING) {
                                ready = true
                                emit(mapOf("stage" to "live"))
                            }
                        }
                        DeviceSessionState.PAUSED -> { ready = false; emit(mapOf("stage" to "paused")) }
                        DeviceSessionState.STOPPING -> ready = false
                        DeviceSessionState.STOPPED -> if (active) {
                            delay(250)
                            throw sessionFailure(DeviceSessionError.SESSION_ENDED_BY_DEVICE)
                        }
                        else -> Unit
                    }
                }
            }
            if (session.state.value != DeviceSessionState.STARTED) {
                sdk.call("connect the glasses") { session.start() }
            }
            bounded(25_000, "connection_timeout", "Could not reach the glasses\nKeep them on and nearby, then try again") { connected.await() }
            val device = session.deviceInfo.value
            Log.i("JMGlassesCapture", "Glasses ready battery=${device.batteryLevel} thermal=${device.thermalLevel} worn=${device.donState} hinge=${device.hingeState} compatibility=${device.compatibility} firmware=${device.firmwareInfo}")
            when (device.compatibility) {
                DeviceCompatibility.SDK_UPDATE_REQUIRED -> throw CaptureFailure("sdk_update_required", "This glasses version needs a newer J&M Notes SDK integration\nUpdating Android is not required")
                DeviceCompatibility.DEVICE_UPDATE_REQUIRED -> throw CaptureFailure("update_required", "Check the glasses software and DAT package in Meta AI before opening the camera")
                else -> Unit
            }
            if (device.hingeState == HingeState.CLOSED || device.donState == DonState.DOFFED) {
                throw CaptureFailure("glasses_not_worn", "Unfold your glasses and put them on to open the camera")
            }
            val renderer = GlassesPreviewDecoder(textures.createSurfaceTexture())
            preview = renderer
            jobs += launch { throw renderer.failure.await() }
            // Finish the optional input handshake before starting high-volume
            // video. The recorded SDK stall occurred inside sendInputStart.
            val inputSetupDone = CompletableDeferred<Unit>()
            jobs += launch {
                try {
                    val inputs = withTimeoutOrNull(4_000) {
                        sdk.call("enable the glasses capture button", timeoutMs = 3_500) {
                            session.addInputs(InputsConfiguration(
                                sources = setOf(InputSource.CAPTURE_BUTTON), consumeBack = false,
                            )).fold(onSuccess = { it }, onFailure = { _, _ -> null })
                        }
                    }
                    if (inputs == null) {
                        emit(mapOf("stage" to "button", "hardwareCapture" to false))
                    } else {
                        jobs += launch {
                            inputs.state.collect { state ->
                                hardwareReady = state == InputsState.ACTIVE
                                emit(mapOf("stage" to "button", "hardwareCapture" to hardwareReady))
                            }
                        }
                        jobs += launch {
                            inputs.errors.filterNotNull().collect {
                                hardwareReady = false
                                emit(mapOf("stage" to "button", "hardwareCapture" to false))
                            }
                        }
                        jobs += launch {
                            var lastPress: Long? = null
                            inputs.events.collect { event ->
                                if (event is InputEvent.Capture && event.source == InputSource.CAPTURE_BUTTON &&
                                    event.pressType == CapturePressType.SHORT_PRESS && event.timestampMs != lastPress) {
                                    lastPress = event.timestampMs
                                    capture("glasses")
                                }
                            }
                        }
                        // Input activation continues through its state collector.
                        // Do not hold the preview for an optional button-ready wait.
                    }
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    Log.w("JMGlassesCapture", "Optional glasses input unavailable: ${error.javaClass.simpleName}")
                    emit(mapOf("stage" to "button", "hardwareCapture" to false))
                } finally { inputSetupDone.complete(Unit) }
            }
            inputSetupDone.await()
            openPreview(renderer)
            jobs += launch {
                for (source in captures) {
                    emit(mapOf("stage" to "capturing"))
                    val started = SystemClock.elapsedRealtime()
                    try {
                        // Stop only the Stream child. The same Camera can start
                        // Photo; removing/re-adding Camera costs extra round trips.
                        val still = camera ?: throw CaptureFailure("camera_not_ready", "Open the live camera before taking a photo")
                        stopPreview()
                        Log.i("JMGlassesCapture", "Photo phase=handoff elapsedMs=${SystemClock.elapsedRealtime() - started}")
                        captureGlassesPhoto(still, output, sdk, inbox, owner, emit)
                        completed = true
                        Log.i("JMGlassesCapture", "OCR photo source=$source totalMs=${SystemClock.elapsedRealtime() - started} bytes=${output.length()}")
                        emit(mapOf("stage" to "captured"))
                    } finally { taking = false }
                }
            }
            onReady(mapOf("textureId" to renderer.textureId, "width" to renderer.width, "height" to renderer.height, "hardwareCapture" to hardwareReady))
            awaitCancellation()
        } finally {
            ready = false
            captures.close()
            withContext(NonCancellable) {
                previewJobs.forEach { it.cancel() }
                jobs.forEach { it.cancel() }
                // Stop the remote session before waiting on local decoder or
                // writer shutdown. A local preview problem must not prevent stop.
                val remoteStop = launch {
                    try {
                        val finished = sdk.cleanup {
                            session.stop()
                            // Child streams can stop updating after invalidation.
                            // Observe the parent for a bounded interval only.
                            val observed = runBlocking {
                                withTimeoutOrNull(4_000) {
                                    session.state.first { it == DeviceSessionState.STOPPED }
                                    true
                                } ?: false
                            }
                            Log.i("JMGlassesCapture", "Parent stop observed=$observed")
                        }
                        Log.i("JMGlassesCapture", "SDK cleanup work finished=$finished")
                    } catch (error: Exception) {
                        Log.w("JMGlassesCapture", "SDK shutdown command failed", error)
                    }
                }
                runCatching { preview?.close() }
                previewJobs.forEach { it.join() }
                jobs.forEach { it.join() }
                remoteStop.join()
            }
        }
    }

    private suspend fun monitorErrors(session: DeviceSession): Unit = coroutineScope {
        var generic: Job? = null
        try {
            session.errors.collect { error ->
                Log.w("JMGlassesCapture", "SDK session event: ${error.name}")
                when (error) {
                    DeviceSessionError.DWA_OUT_OF_STU_RANGE -> Unit
                    DeviceSessionError.SESSION_ENDED_BY_DEVICE, DeviceSessionError.UNEXPECTED_ERROR -> {
                        if (generic == null) generic = launch { delay(200); throw sessionFailure(error) }
                    }
                    else -> throw sessionFailure(error)
                }
            }
        } finally { generic?.cancel() }
    }

    private fun sessionFailure(error: DeviceSessionError): CaptureFailure {
        Log.w("JMGlassesCapture", "Session: ${error.name}")
        return when (error) {
            DeviceSessionError.CAPABILITY_DENIED -> CaptureFailure("camera_permission_denied", "Approve glasses camera access in Meta AI and try again")
            DeviceSessionError.SESSION_ALREADY_EXISTS -> CaptureFailure("device_busy", "Another app is using the glasses\nClose its camera session and try again")
            DeviceSessionError.NO_ELIGIBLE_DEVICE -> CaptureFailure("glasses_unavailable", "The glasses are not ready to connect\nKeep them on and nearby, then try again")
            DeviceSessionError.SESSION_ENDED_BY_DEVICE -> CaptureFailure("session_ended", "The glasses ended the connection\nKeep them on and nearby, then try again")
            DeviceSessionError.DAT_APP_ON_THE_GLASSES_UPDATE_REQUIRED -> CaptureFailure("dat_runtime_unavailable", "The glasses could not start their camera service\nRestart the glasses and try again, even if Meta AI shows the latest DAT package")
            DeviceSessionError.INSUFFICIENT_SDK_VERSION -> CaptureFailure("sdk_update_required", "The glasses need a newer J&M Notes SDK integration\nThis does not require an Android system update")
            DeviceSessionError.BATTERY_CRITICAL -> CaptureFailure("battery_low", "Charge your glasses before opening the live camera")
            DeviceSessionError.THERMAL_CRITICAL, DeviceSessionError.THERMAL_EMERGENCY, DeviceSessionError.PEAK_POWER_SHUTDOWN -> CaptureFailure("device_health", "Let the glasses cool down before trying again")
            else -> CaptureFailure("session_failed", "Could not start the glasses camera\nReconnect in Meta AI and try again")
        }
    }
}
