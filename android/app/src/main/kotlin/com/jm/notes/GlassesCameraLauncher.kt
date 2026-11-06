package com.jm.notes

import android.app.Activity
import android.app.ActivityManager
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.Process
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

/** The notes process owns results and files, but never initializes DAT. Only
 * our non-exported camera Activity may report a child PID for termination. */
class GlassesCameraLauncher(private val activity: Activity, messenger: BinaryMessenger) {
    private val handler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "jm_notes/glasses_launcher")
    private var disposed = false
    private var openGeneration = 0
    private var launch: Launch? = null
    private val control = Messenger(Handler(Looper.getMainLooper()) { message ->
        if (message.what == READY) ready(message)
        else if (message.what == PHOTO_READY) {
            val current = launch
            if (current != null && !current.exiting && message.data.getString(TOKEN) == current.token) notifyPhotoReady(current)
        }
        else if (message.what == CAMERA_CLOSING) {
            val current = launch
            if (current != null && !current.exiting && message.data.getString(TOKEN) == current.token) notifyCameraClosing(current)
        }
        true
    })

    private class Launch(val token: String, val requestCode: Int, val root: File, val reply: MethodChannel.Result,
                         val dark: Boolean, val textScale: Double, val request: String) {
        var pid = 0
        var binder: IBinder? = null
        var death: IBinder.DeathRecipient? = null
        var exiting = false
        var resolved = false
        var path: String? = null
        var restart: Boolean? = null
        var failure: String? = null
        var photoNotified = false
        var closingNotified = false
    }

    init {
        if (!sweptAbandoned) {
            sweptAbandoned = true
            // Before this editor process starts any OCR flow, snapshot leftovers
            // from a crash. Skip the sweep if a camera process is still writing.
            val running = activity.getSystemService(ActivityManager::class.java).runningAppProcesses
            if (running?.none { it.uid == Process.myUid() && it.processName == "${activity.packageName}:glasses_camera" } == true) {
                val cache = activity.cacheDir
                val abandoned = cache.listFiles()?.toList().orEmpty()
                Thread({ GlassesCaptureStorage.prune(cache, abandoned) }, "JMGlassesCache").start()
            }
        }
        channel.setMethodCallHandler { call, reply ->
            if (call.method == "closeCamera") {
                openGeneration++
                launch?.let { current ->
                    current.path = null
                    current.restart = null
                    if (!current.exiting) {
                        current.exiting = true
                        activity.finishActivity(current.requestCode)
                        terminate(current)
                    }
                }
                reply.success(null)
            }
            else if (call.method != "openCamera") reply.notImplemented()
            else if (disposed) reply.error("capture_cancelled", "Camera closed", null)
            else {
                val dark = call.argument<Boolean>("dark") ?: false
                val scale = (call.argument<Number>("textScale")?.toDouble()?.takeIf { it.isFinite() } ?: 1.0).coerceIn(.5, 3.0)
                awaitCloseThenStart(reply, dark, scale, call.argument<String>("request") ?: "")
            }
        }
    }

    private fun awaitCloseThenStart(reply: MethodChannel.Result, dark: Boolean, scale: Double, request: String) {
        val generation = ++openGeneration
        val deadline = android.os.SystemClock.elapsedRealtime() + 3_000
        fun check() {
            val previousOwner = active
            val previous = previousOwner?.launch
            // A recreated editor engine can leave an older Activity's camera
            // behind it. Cancel that abandoned result, then wait for real exit.
            if (previous != null && previousOwner !== this && !previous.exiting) {
                previous.exiting = true
                if (!previous.resolved) {
                    previous.resolved = true
                    runCatching { previous.reply.success(null) }
                }
                previousOwner.activity.finishActivity(previous.requestCode)
                previousOwner.terminate(previous)
            }
            when {
                generation != openGeneration -> reply.success(null)
                disposed -> reply.error("capture_cancelled", "Camera closed", null)
                previous == null -> start(reply, dark, scale, reconnect = false, request = request)
                !previous.exiting && previous.binder?.isBinderAlive != false ->
                    reply.error("camera_already_open", "The glasses camera is already open\nClose it before opening another", null)
                android.os.SystemClock.elapsedRealtime() >= deadline ->
                    reply.error("camera_cleanup_timeout", "The camera runtime could not close\nClose and reopen J&M Notes, then try again", null)
                else -> handler.postDelayed({ check() }, 50)
            }
        }
        check()
    }

    private fun start(reply: MethodChannel.Result, dark: Boolean, textScale: Double, reconnect: Boolean, request: String) {
        val token = UUID.randomUUID().toString()
        val root = File(activity.cacheDir, "jm_glasses_session_$token")
        if (!root.mkdir()) { reply.error("storage_unavailable", "Could not prepare camera storage\nCheck free space", null); return }
        val current = Launch(token, REQUEST_START + (++requestSequence % REQUEST_COUNT), root.canonicalFile, reply, dark, textScale, request)
        launch = current
        active = this
        try {
            activity.startActivityForResult(Intent(activity, GlassesCameraActivity::class.java)
                .putExtra(TOKEN, token).putExtra(ROOT, current.root.path).putExtra(CONTROL, control)
                .putExtra(DARK, dark).putExtra(SCALE, textScale).putExtra(RECONNECT, reconnect), current.requestCode)
            Log.i(TAG, "Isolated camera opening session=${token.takeLast(8)} notesPid=${Process.myPid()}")
            handler.postDelayed({
                if (launch === current && current.pid == 0 && !current.exiting) {
                    current.failure = "The camera did not open\nTry again"
                    current.exiting = true
                    activity.finishActivity(current.requestCode)
                    terminate(current)
                }
            }, 30_000)
        } catch (error: Exception) {
            current.failure = "Could not open the glasses camera\nTry again"
            current.exiting = true
            complete(current)
        }
    }

    private fun ready(message: Message) {
        val current = launch
        if (current == null || message.data.getString(TOKEN) != current.token) {
            runCatching { message.replyTo?.send(Message.obtain().apply { what = CLOSE; data = message.data }) }
            return
        }
        val pid = message.data.getInt(PID)
        val binder = message.replyTo?.binder ?: return
        if (pid <= 0 || pid == Process.myPid()) return
        current.pid = pid
        current.binder = binder
        val death = IBinder.DeathRecipient {
            handler.post {
                if (launch !== current) return@post
                // Activity results normally precede process death. Give Android
                // one main-loop turn if the child failed before setting a result.
                handler.postDelayed({
                    if (launch === current) {
                        if (!current.exiting) {
                            current.exiting = true
                            current.failure = "The camera runtime closed\nOpen it again to retry"
                        }
                        complete(current)
                    }
                }, 150)
            }
        }
        current.death = death
        try { binder.linkToDeath(death, 0) }
        catch (error: Exception) { current.exiting = true; current.failure = "The camera runtime closed\nTry again"; complete(current); return }
        Log.i(TAG, "Isolated camera ready cameraPid=$pid session=${current.token.takeLast(8)}")
        if (disposed || current.exiting) terminate(current)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode !in REQUEST_START until REQUEST_START + REQUEST_COUNT) return false
        val current = launch ?: return true
        // A process-death result may arrive after a later camera already opened.
        if (requestCode != current.requestCode ||
            (data?.getStringExtra(TOKEN) != null && data.getStringExtra(TOKEN) != current.token)) return true
        if (current.exiting) return true
        current.exiting = true
        if (resultCode == Activity.RESULT_OK && data?.getStringExtra(TOKEN) == current.token) {
            current.restart = if (data.getBooleanExtra(RESTART, false)) data.getBooleanExtra(RECONNECT, false) else null
            val path = data.getStringExtra(PATH)
            if (path != null) {
                try { current.path = validatePhoto(current.root, path).path; notifyPhotoReady(current) }
                catch (error: Exception) { current.failure = "The captured photo could not be opened\nTake another photo" }
            }
        }
        if (current.path == null && current.restart == null && current.failure == null) notifyCameraClosing(current)
        terminate(current)
        return true
    }

    private fun terminate(current: Launch) {
        if (current.pid <= 0) {
            current.pid = activity.getSystemService(ActivityManager::class.java).runningAppProcesses
                ?.firstOrNull { it.uid == Process.myUid() && it.processName == "${activity.packageName}:glasses_camera" }?.pid ?: 0
        }
        if (current.pid <= 0) { complete(current); return }
        if (current.binder != null && current.binder?.isBinderAlive == false) { complete(current); return }
        // Do not release the pending launch, or delete writer-owned files, until
        // the child Binder dies. A Kotlin timeout is not proof of native closure.
        // Healthy parent shutdown took about 150–250 ms on the test phone.
        // Allow that to complete before forcing a blocked native runtime out.
        // The deadline itself is on the notes UI thread, not the SDK worker.
        handler.postDelayed({
            if (launch !== current) return@postDelayed
            if (alive(current)) {
                Log.i(TAG, "Terminating isolated camera pid=${current.pid}")
                Process.killProcess(current.pid)
            } else complete(current)
        }, 400)
        handler.postDelayed({
            if (launch === current && !alive(current)) complete(current)
        }, 550)
        handler.postDelayed({
            if (launch === current && !current.resolved) {
                current.reply.error("camera_cleanup_timeout", "The camera runtime is still closing\nTry again shortly", null)
                current.resolved = true
            }
        }, 3_000)
    }

    private fun notifyPhotoReady(current: Launch) {
        if (current.photoNotified || current.resolved) return
        current.photoNotified = true
        channel.invokeMethod("photoReady", mapOf("request" to current.request))
    }

    private fun notifyCameraClosing(current: Launch) {
        if (current.closingNotified || current.resolved) return
        current.closingNotified = true
        channel.invokeMethod("cameraClosing", mapOf("request" to current.request))
    }

    private fun complete(current: Launch) {
        if (launch !== current || alive(current)) return
        current.death?.let { runCatching { current.binder?.unlinkToDeath(it, 0) } }
        launch = null
        if (active === this) active = null
        val keep = !disposed && !current.resolved && current.failure == null && current.path != null
        if (!keep) current.root.deleteRecursively()
        Log.i(TAG, "Isolated camera exited session=${current.token.takeLast(8)} accepted=$keep")
        if (!disposed && !current.resolved && current.failure == null && current.restart != null) {
            start(current.reply, current.dark, current.textScale, current.restart!!, current.request)
        } else if (!current.resolved) {
            current.resolved = true
            if (current.failure != null) current.reply.error("camera_runtime_closed", current.failure, null)
            else current.reply.success(if (keep) mapOf("directory" to current.root.path, "path" to current.path) else null)
        }
    }

    private fun alive(current: Launch): Boolean = current.binder?.isBinderAlive ?:
        (current.pid > 0 && activity.getSystemService(ActivityManager::class.java).runningAppProcesses
            ?.any { it.pid == current.pid && it.uid == Process.myUid() && it.processName == "${activity.packageName}:glasses_camera" } == true)

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        launch?.let { current ->
            current.exiting = true
            if (!current.resolved) { current.reply.error("capture_cancelled", "Camera closed", null); current.resolved = true }
            activity.finishActivity(current.requestCode)
            terminate(current)
        }
    }

    companion object {
        private var active: GlassesCameraLauncher? = null
        const val TAG = "JMGlassesProcess"
        private const val REQUEST_START = 50_000
        private const val REQUEST_COUNT = 4_096
        private var requestSequence = 0
        private var sweptAbandoned = false
        const val READY = 1
        const val CLOSE = 2
        const val PHOTO_READY = 3
        const val CAMERA_CLOSING = 4
        const val TOKEN = "camera_session"
        const val ROOT = "camera_root"
        const val CONTROL = "camera_control"
        const val PID = "camera_pid"
        const val PATH = "camera_path"
        const val RESTART = "camera_restart"
        const val RECONNECT = "camera_reconnect"
        const val DARK = "camera_dark"
        const val SCALE = "camera_text_scale"

        internal fun validatePhoto(root: File, path: String): File {
            val file = File(path).canonicalFile
            require(file.parentFile?.parentFile == root.canonicalFile)
            require(file.parentFile?.name?.startsWith("jm_glasses_capture_") == true)
            require(file.name == "capture.jpg" && file.isFile && file.length() in 1..64L * 1024 * 1024)
            return file
        }
    }
}
