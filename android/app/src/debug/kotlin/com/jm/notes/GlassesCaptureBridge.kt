package com.jm.notes

import android.app.Activity
import android.net.Uri
import android.util.Log
import com.meta.wearable.dat.camera.Camera
import com.meta.wearable.dat.camera.addCamera
import com.meta.wearable.dat.camera.photo.types.PhotoState
import com.meta.wearable.dat.camera.types.StreamConfiguration
import com.meta.wearable.dat.core.Wearables
import com.meta.wearable.dat.core.selectors.AutoDeviceSelector
import com.meta.wearable.dat.core.session.DeviceSession
import com.meta.wearable.dat.core.session.DeviceSessionState
import com.meta.wearable.dat.mockdevice.MockDeviceKit
import com.meta.wearable.dat.mockdevice.api.GlassesModel
import com.meta.wearable.dat.mockdevice.api.MockDeviceKitInterface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.io.File

/** Explicit opt-in mock session; never registers or connects to real glasses. */
class GlassesCaptureBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val channel = MethodChannel(messenger, "jm_notes/glasses_capture")
    private var job: Job? = null

    init {
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "capture" -> {
                    if (job?.isActive == true) {
                        reply.error("busy", "A mock capture is already running", null)
                    } else {
                        job = scope.launch {
                            try {
                                val input = requireNotNull(call.argument<String>("input"))
                                val output = requireNotNull(call.argument<String>("output"))
                                // capture() releases its SDK state before publishing a result.
                                reply.success(capture(input, output))
                            } catch (e: TimeoutCancellationException) {
                                reply.error("capture_timeout", "Sample capture timed out; try again", null)
                            } catch (e: CancellationException) {
                                reply.error("capture_cancelled", "Capture cancelled", null)
                            } catch (e: Exception) {
                                Log.w("JMGlassesCapture", "Mock photo failed", e)
                                reply.error("mock_capture", e.message ?: "Mock capture did not complete", null)
                            }
                        }
                    }
                }
                "cancel" -> {
                    job?.cancel()
                    reply.success(null)
                }
                else -> reply.notImplemented()
            }
        }
    }

    private suspend fun capture(inputPath: String, outputPath: String): String {
        val (input, output) = withContext(Dispatchers.IO) {
            val source = File(inputPath).canonicalFile
            val target = File(outputPath).canonicalFile
            require(source.path.startsWith(activity.cacheDir.canonicalPath + File.separator))
            require(target.parentFile == source.parentFile)
            source to target
        }
        var kit: MockDeviceKitInterface? = null
        var ownsKit = false
        var session: DeviceSession? = null
        var camera: Camera? = null
        try {
            val bytes = withTimeout(20_000) {
                val mockKit = MockDeviceKit.getInstance(activity)
                check(!mockKit.isEnabled) { "Another mock session is already active" }
                kit = mockKit
                mockKit.enable()
                ownsKit = true
                val glasses = mockKit.pairGlasses(GlassesModel.RAYBAN_META).getOrThrow()
                glasses.powerOn()
                glasses.unfold()
                glasses.don()
                glasses.services.cameraCapture.setCapturedPhoto(Uri.fromFile(input))
                val current = Wearables.createSession(AutoDeviceSelector()).getOrThrow()
                session = current
                current.start()
                current.state.first { it == DeviceSessionState.STARTED }
                val attached = current.addCamera(StreamConfiguration()).getOrThrow()
                camera = attached
                val photo = attached.photo
                photo.state.first { it == PhotoState.STARTED }
                val result = async(start = CoroutineStart.UNDISPATCHED) { photo.photoStream.first() }
                photo.capturePhoto()
                result.await().imageData
            }
            withContext(Dispatchers.IO) { output.writeBytes(bytes) }
            return output.path
        } finally {
            // SDK 1.0.1 stop/disable calls are synchronous, including on cancellation.
            runCatching { camera?.stop() }
            runCatching { session?.stop() }
            if (ownsKit) runCatching { kit?.disable() }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        scope.cancel()
    }
}
