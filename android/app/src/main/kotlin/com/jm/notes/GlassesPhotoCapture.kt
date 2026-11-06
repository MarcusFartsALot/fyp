package com.jm.notes

import android.os.SystemClock
import android.util.Log
import com.meta.wearable.dat.camera.Camera
import com.meta.wearable.dat.camera.photo.types.PhotoError
import com.meta.wearable.dat.camera.photo.types.PhotoQuality
import com.meta.wearable.dat.camera.photo.types.PhotoResolution
import com.meta.wearable.dat.camera.photo.types.PhotoState
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.atomic.AtomicReference

/** One scoped, full-resolution shutter after Stream stops. Failed attempts end
 * this camera runtime; a later attempt gets a fresh process and request. */
internal suspend fun captureGlassesPhoto(
    camera: Camera, output: File, sdk: GlassesSdkExecutor,
    inbox: GlassesPhotoInbox, owner: String, emit: (Map<String, Any?>) -> Unit,
) = coroutineScope {
    val started = SystemClock.elapsedRealtime()
    val requestContext = currentCoroutineContext()
    val epoch = inbox.epoch()
    val request = AtomicReference<GlassesPhotoInbox.Pending?>()
    var lastActivity = started
    var lastBytes = -1L
    var lastProgressEmit = 0L
    var lastProgressLog = 0L
    var receiving = false
    val photo = sdk.call("prepare the still camera") { camera.photo }
    val arrivals = Channel<ByteArray>(1)
    val data = launch(start = CoroutineStart.UNDISPATCHED) {
        photo.photoStream.collect { capture ->
            // This collector belongs to one shutter, never the request that
            // happens to be current when a delayed SDK delivery arrives.
            val arrivingFor = request.get()?.id
            val result = withContext(Dispatchers.IO) {
                inbox.receive(capture.imageData, arrivingFor, GlassesPhotoFreshness.read(capture.imageData))
            }
            Log.i("JMGlassesCapture", "Photo inbox delivery=$result")
            when (result) {
                GlassesPhotoInbox.Delivery.ACCEPT -> arrivals.send(capture.imageData)
                GlassesPhotoInbox.Delivery.UNVERIFIED -> throw CaptureFailure("photo_freshness_unavailable",
                    "Could not confirm this is a new photo\nCheck that your phone and glasses have the correct time, then take another photo")
                else -> Unit
            }
        }
    }
    val errors = launch(start = CoroutineStart.UNDISPATCHED) {
        photo.errors.collect { error ->
            if (error == PhotoError.CAPTURE_FAILURE) {
                throw CaptureFailure("photo_transfer_failed", "The photo did not finish transferring\nKeep your phone close and take another photo")
            } else throw CaptureFailure("photo_${error.name.lowercase()}", when (error) {
                PhotoError.PERMISSION_DENIED -> "Approve glasses camera access in Meta AI, then try again"
                PhotoError.DEVICE_DISCONNECTED -> "The glasses disconnected before the photo arrived\nKeep them nearby and reconnect"
                PhotoError.BUSY -> "The glasses camera is busy\nClose other camera sessions and try again"
                PhotoError.DEVICE_HEALTH_CRITICAL -> "Check the glasses battery and let them cool down before trying again"
                else -> "Could not receive the photo\nCheck the glasses connection and try again"
            })
        }
    }
    val progress = launch {
        photo.transferProgressStream.collect { value ->
            val now = SystemClock.elapsedRealtime()
            // A retry or another file may restart its counter. Actual byte
            // movement, not the greatest byte count ever seen, is activity.
            if (value.bytesReceived > 0 && value.bytesReceived != lastBytes) {
                lastBytes = value.bytesReceived
                lastActivity = now
            }
            if (now - lastProgressEmit >= 150 || value.fraction >= 1.0) {
                lastProgressEmit = now
                emit(mapOf("stage" to "transferring", "fraction" to value.fraction.takeIf { it.isFinite() && value.totalBytes > 0 }?.coerceIn(0.0, 1.0)))
            }
            if (now - lastProgressLog >= 5_000 || value.fraction >= 1.0) {
                lastProgressLog = now
                Log.i("JMGlassesCapture", "Photo phase=transfer elapsedMs=${now - started} bytes=${value.bytesReceived}/${value.totalBytes}")
            }
        }
    }
    val watchdog = launch {
        while (true) {
            delay(1_000)
            if (receiving && SystemClock.elapsedRealtime() - lastActivity > 60_000) {
                throw CaptureFailure("photo_transfer_stalled", "The photo transfer stopped\nKeep your phone close and take another photo")
            }
        }
    }

    try {
        bounded(15_000, "photo_setup_timeout", "The still camera did not become ready\nKeep your glasses on and try again") { photo.state.first { it == PhotoState.STARTED } }
        Log.i("JMGlassesCapture", "Photo phase=setup elapsedMs=${SystemClock.elapsedRealtime() - started}")
        receiving = true
        lastBytes = -1L
        lastActivity = SystemClock.elapsedRealtime()
        sdk.call("take the photo") {
            requestContext.ensureActive()
            request.set(inbox.begin(epoch, owner))
            Log.i("JMGlassesCapture", "Photo request resolution=FULL quality=MEDIUM")
            photo.capturePhoto(resolution = PhotoResolution.FULL, quality = PhotoQuality.MEDIUM)
        }
        val accepted = bounded(90_000, "photo_transfer_timeout", "The photo transfer took too long\nKeep your phone close and take another photo") { arrivals.receive() }
        receiving = false
        watchdog.cancel()
        progress.cancel()
        errors.cancel()
        val received = SystemClock.elapsedRealtime()
        Log.i("JMGlassesCapture", "Photo phase=received elapsedMs=${received - started} bytes=${accepted.size}")
        emit(mapOf("stage" to "saving"))
        withContext(Dispatchers.IO) { GlassesPhotoFile.write(accepted, output) }
        Log.i("JMGlassesCapture", "Photo phase=saved saveMs=${SystemClock.elapsedRealtime() - received}")
    } finally {
        data.cancel(); errors.cancel(); progress.cancel(); watchdog.cancel()
        arrivals.close()
        inbox.abandon(owner)
    }
}
