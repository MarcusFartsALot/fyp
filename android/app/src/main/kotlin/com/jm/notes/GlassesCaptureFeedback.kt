package com.jm.notes

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.util.Log

/** A short still-camera click on the media route, including glasses A2DP.
 * The user's volume, mute preference and microphone routing remain untouched. */
internal class GlassesCaptureFeedback private constructor(
    private val sounds: SoundPool, private val audio: AudioManager,
) : AutoCloseable {
    @Volatile private var loaded = false
    @Volatile private var closed = false
    @Volatile private var pending = false
    private var sample = 0

    private fun load(context: Context) {
        sounds.setOnLoadCompleteListener { _, _, status ->
            if (!closed) {
                loaded = status == 0
                Log.i("JMGlassesCapture", "Shutter sound loaded=$loaded")
                if (loaded && pending) { pending = false; play() }
            }
        }
        sample = sounds.load(context, R.raw.glasses_shutter, 1)
    }

    fun play() {
        if (closed) return
        if (!loaded) { pending = true; return }
        runCatching {
            val id = sounds.play(sample, .85f, .85f, 1, 0, 1f)
            Log.i("JMGlassesCapture", "Shutter click queued=${id != 0} mediaVolume=${audio.getStreamVolume(AudioManager.STREAM_MUSIC)}")
        }.onFailure { Log.w("JMGlassesCapture", "Shutter sound unavailable", it) }
    }

    override fun close() {
        if (closed) return
        closed = true
        pending = false
        runCatching { sounds.release() }
    }

    companion object {
        fun create(context: Context): GlassesCaptureFeedback? {
            var pool: SoundPool? = null
            return try {
                pool = SoundPool.Builder().setMaxStreams(1)
                    .setAudioAttributes(AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build()
                GlassesCaptureFeedback(pool, context.getSystemService(AudioManager::class.java))
                    .also { it.load(context) }
            } catch (error: RuntimeException) {
                runCatching { pool?.release() }
                Log.w("JMGlassesCapture", "Shutter sound could not load", error)
                null
            }
        }
    }
}
