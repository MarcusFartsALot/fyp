package com.jm.notes

import android.media.MediaCodec
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.util.Log
import android.view.Surface
import com.meta.wearable.dat.camera.types.VideoFrame
import io.flutter.view.TextureRegistry
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull
import java.nio.ByteBuffer

/** One codec thread drains output independently of incoming frames. SurfaceTexture
 * retains Android's decoder crop transform, including padded HEVC buffer edges.
 */
@Suppress("DEPRECATION")
internal class GlassesPreviewDecoder(private val texture: TextureRegistry.SurfaceTextureEntry) {
    val textureId: Long get() = texture.id()
    var firstFrame = CompletableDeferred<Unit>(); private set
    val failure = CompletableDeferred<CaptureFailure>()
    @Volatile var width = 720; private set
    @Volatile var height = 1280; private set
    private var encodedWidth = 0
    private var encodedHeight = 0
    private val thread = HandlerThread("JMGlassesPreview", Process.THREAD_PRIORITY_DISPLAY).apply { start() }
    private val handler = Handler(thread.looper)
    private val surface = Surface(texture.surfaceTexture())
    private val packets = GlassesVideoPackets()
    private data class Pending(val bytes: ByteArray, val timestamp: Long, val key: Boolean)
    private val pending = ArrayDeque<Pending>()
    private val inputs = ArrayDeque<Int>()
    private var codec: MediaCodec? = null
    private var configuredRevision = -1
    private var waitingForKey = true
    private var codecErrors = 0
    private var sampleStarted = 0L
    private var incomingPictures = 0
    private var renderedPictures = 0
    private var incomingBytes = 0L
    @Volatile private var closed = false

    suspend fun reset() = dispatch {
        releaseCodec()
        packets.clear()
        codecErrors = 0
        waitingForKey = true
        firstFrame = CompletableDeferred()
        sampleStarted = 0
        incomingPictures = 0
        renderedPictures = 0
        incomingBytes = 0
    }

    suspend fun render(frame: VideoFrame) {
        if (closed) return
        if (!frame.isCompressed) throw CaptureFailure("preview_format", "Could not read the live camera format\nTry opening it again")
        val source = frame.buffer.duplicate()
        val bytes = ByteArray(source.remaining()).also { source.get(it) }
        dispatch {
            if (closed || bytes.isEmpty()) return@dispatch
            val packet = packets.inspect(bytes)
            recordFrame(bytes.size, packet.hasPicture)
            if (configuredRevision != packets.revision) waitingForKey = true
            if (!packet.hasPicture || (waitingForKey && !packet.keyFrame)) return@dispatch
            val configuration = packets.configuration ?: return@dispatch
            if (codec == null || configuredRevision != packets.revision || encodedWidth != frame.width || encodedHeight != frame.height) {
                releaseCodec()
                encodedWidth = frame.width; encodedHeight = frame.height
                width = frame.width; height = frame.height
                texture.surfaceTexture().setDefaultBufferSize(width, height)
                createCodec(configuration)
                configuredRevision = packets.revision
            }
            if (pending.size >= 8) {
                // A burst must not disconnect the glasses. Resume at a clean keyframe.
                pending.clear()
                waitingForKey = true
                if (!packet.keyFrame) return@dispatch
            }
            waitingForKey = false
            pending.addLast(Pending(packet.bytes, frame.presentationTimeUs, packet.keyFrame))
            feed()
        }
    }

    private fun createCodec(configuration: ByteArray) {
        val mime = MediaFormat.MIMETYPE_VIDEO_HEVC
        val excluded = setOf("OMX.Exynos.hevc.dec", "c2.mtk.hevc.decoder")
        val candidates = MediaCodecList(MediaCodecList.ALL_CODECS).codecInfos.filter {
            !it.isEncoder && it.name !in excluded && it.supportedTypes.any { type -> type.equals(mime, true) }
        }
        val name = candidates.firstOrNull { it.isSoftwareOnly }?.name ?: candidates.firstOrNull()?.name
            ?: throw CaptureFailure("preview_decoder", "This phone could not decode the live camera")
        val active = MediaCodec.createByCodecName(name)
        codec = active
        active.setCallback(object : MediaCodec.Callback() {
            override fun onInputBufferAvailable(value: MediaCodec, index: Int) {
                if (closed || codec !== value) return
                inputs.addLast(index)
                feed()
            }
            override fun onOutputBufferAvailable(value: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
                if (closed || codec !== value) return
                try {
                    val show = info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0
                    value.releaseOutputBuffer(index, show)
                    if (show) { renderedPictures++; firstFrame.complete(Unit) }
                } catch (error: Exception) { recover(error) }
            }
            override fun onOutputFormatChanged(value: MediaCodec, format: MediaFormat) {
                if (codec !== value || closed) return
                val left = if (format.containsKey("crop-left")) format.getInteger("crop-left") else 0
                val top = if (format.containsKey("crop-top")) format.getInteger("crop-top") else 0
                val right = if (format.containsKey("crop-right")) format.getInteger("crop-right") else format.getInteger(MediaFormat.KEY_WIDTH) - 1
                val bottom = if (format.containsKey("crop-bottom")) format.getInteger("crop-bottom") else format.getInteger(MediaFormat.KEY_HEIGHT) - 1
                if (right >= left && bottom >= top) {
                    width = right - left + 1; height = bottom - top + 1
                }
                Log.i("JMGlassesCapture", "Preview format: $format")
            }
            override fun onError(value: MediaCodec, error: MediaCodec.CodecException) {
                if (codec === value && !closed) recover(error)
            }
        }, handler)
        val format = MediaFormat.createVideoFormat(mime, encodedWidth, encodedHeight).apply {
            setByteBuffer("csd-0", ByteBuffer.wrap(configuration))
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 2 * 1024 * 1024)
        }
        active.configure(format, surface, null, 0)
        active.setVideoScalingMode(MediaCodec.VIDEO_SCALING_MODE_SCALE_TO_FIT)
        active.start()
        Log.i("JMGlassesCapture", "Preview decoder=$name requested=${width}x$height")
    }

    private fun feed() {
        val active = codec ?: return
        while (inputs.isNotEmpty() && pending.isNotEmpty() && !closed) {
            val index = inputs.removeFirst()
            val frame = pending.removeFirst()
            try {
                val input = checkNotNull(active.getInputBuffer(index))
                input.clear()
                check(frame.bytes.size <= input.remaining())
                input.put(frame.bytes)
                active.queueInputBuffer(index, 0, frame.bytes.size, frame.timestamp,
                    if (frame.key) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
            } catch (error: Exception) { recover(error); return }
        }
    }

    // Sample on the existing codec thread, not through per-frame Flutter events.
    // This distinguishes radio delivery from decoding on the next device test.
    private fun recordFrame(bytes: Int, picture: Boolean) {
        val now = SystemClock.elapsedRealtime()
        if (sampleStarted == 0L) sampleStarted = now
        incomingBytes += bytes
        if (picture) incomingPictures++
        val elapsed = now - sampleStarted
        if (elapsed < 5_000) return
        Log.i("JMGlassesCapture", "Preview sampleMs=$elapsed incomingFrames=$incomingPictures renderedFrames=$renderedPictures payloadBytes=$incomingBytes size=${width}x${height} pending=${pending.size}")
        sampleStarted = now
        incomingBytes = 0
        incomingPictures = 0
        renderedPictures = 0
    }

    private fun recover(error: Exception) {
        Log.w("JMGlassesCapture", "Preview decoder recovery", error)
        releaseCodec()
        waitingForKey = true
        if (++codecErrors >= 3) failure.complete(CaptureFailure("preview_decoder", "The phone could not display the live camera\nClose other camera apps and try again"))
    }

    private fun releaseCodec() {
        val previous = codec
        codec = null
        inputs.clear(); pending.clear()
        previous?.let { runCatching { it.stop() }; runCatching { it.release() } }
    }

    /** Await the result, not the Handler runnable's lifetime. Cancelling the
     * collector can then finish even if MediaCodec is stuck in a native call. */
    private suspend fun <T> dispatch(action: () -> T): T {
        val result = CompletableDeferred<T>()
        if (!handler.post {
            try { result.complete(action()) }
            catch (error: OutOfMemoryError) { result.completeExceptionally(CaptureFailure("camera_memory", "The phone needs more free memory to display the camera")) }
            catch (error: Exception) { result.completeExceptionally(error) }
        }) throw CaptureFailure("preview_decoder", "The previous preview has closed\nOpen the camera again")
        return result.await()
    }

    suspend fun close() {
        if (closed) return
        closed = true
        val released = CompletableDeferred<Unit>()
        // Queue behind any frame work; release the Texture only after its codec
        // and Surface are done. A late release belongs only to this texture ID.
        handler.post {
            runCatching { releaseCodec() }
            runCatching { surface.release() }
            thread.quitSafely()
            Handler(Looper.getMainLooper()).post {
                runCatching { texture.release() }
                released.complete(Unit)
            }
        }
        val finished = withTimeoutOrNull(1_500) { released.await(); true } ?: false
        Log.i("JMGlassesCapture", "Preview cleanup finished=$finished")
    }
}
