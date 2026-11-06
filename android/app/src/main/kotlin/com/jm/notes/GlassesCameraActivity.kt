package com.jm.notes

import android.app.Activity
import android.app.Application
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.Process
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File

/** Camera-only Flutter UI and Meta runtime. Never boots notes, SQLite or Auth. */
class GlassesCameraActivity : FlutterFragmentActivity() {
    private var bridge: GlassesCaptureBridge? = null
    private lateinit var token: String
    private lateinit var root: File
    private var parent: Messenger? = null
    private var parentDeath: IBinder.DeathRecipient? = null
    private var closing = false
    private val control = Messenger(Handler(Looper.getMainLooper()) { message ->
        if (message.what == GlassesCameraLauncher.CLOSE && message.data.getString(GlassesCameraLauncher.TOKEN) == token) {
            finish()
            scheduleProcessExit()
        }
        true
    })

    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        check(Application.getProcessName() == "$packageName:glasses_camera")
        token = requireNotNull(intent.getStringExtra(GlassesCameraLauncher.TOKEN))
        root = File(requireNotNull(intent.getStringExtra(GlassesCameraLauncher.ROOT))).canonicalFile
        require(root.parentFile == cacheDir.canonicalFile && root.name == "jm_glasses_session_$token" && root.isDirectory)
        parent = intent.getParcelableExtra(GlassesCameraLauncher.CONTROL)
        val death = IBinder.DeathRecipient {
            // The editor process has gone; its camera cannot remain recording.
            Handler(Looper.getMainLooper()).post { finish() }
            scheduleProcessExit()
        }
        parentDeath = death
        parent?.binder?.linkToDeath(death, 0)
        parent?.send(Message.obtain().apply {
            what = GlassesCameraLauncher.READY
            data = Bundle().apply { putString(GlassesCameraLauncher.TOKEN, token); putInt(GlassesCameraLauncher.PID, Process.myPid()) }
            replyTo = control
        })
        setResult(Activity.RESULT_CANCELED, Intent().putExtra(GlassesCameraLauncher.TOKEN, token))
        super.onCreate(savedInstanceState)
    }

    override fun getDartEntrypointFunctionName() = "glassesCameraMain"
    // Keep the editor visible until this process draws its first Flutter frame.
    // Transparent mode uses a TextureView, avoiding an empty opaque SurfaceView
    // covering the editor while the independent engine starts.
    override fun getBackgroundMode() = BackgroundMode.transparent
    override fun getDartEntrypointArgs(): List<String> = listOf(JSONObject().apply {
        put("directory", root.path)
        put("dark", intent.getBooleanExtra(GlassesCameraLauncher.DARK, false))
        put("textScale", intent.getDoubleExtra(GlassesCameraLauncher.SCALE, 1.0))
        put("reconnect", intent.getBooleanExtra(GlassesCameraLauncher.RECONNECT, false))
    }.toString())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // Only the camera's settings action needs a plugin. Registering the
        // notes app's database/audio/auth plugins in this process is unnecessary.
        flutterEngine.plugins.add(com.baseflow.permissionhandler.PermissionHandlerPlugin())
        bridge = GlassesCaptureBridge(this, flutterEngine.dartExecutor.binaryMessenger, flutterEngine.renderer, root)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jm_notes/glasses_host")
            .setMethodCallHandler { call, reply ->
                if (call.method != "finish") reply.notImplemented()
                else if (closing) reply.success(null)
                else {
                    val path = call.argument<String>("path")
                    try {
                        val accepted = path?.let { GlassesCameraLauncher.validatePhoto(root, it).path }
                        closing = true
                        reply.success(null)
                        setResult(Activity.RESULT_OK, Intent().putExtra(GlassesCameraLauncher.TOKEN, token)
                            .putExtra(GlassesCameraLauncher.PATH, accepted)
                            .putExtra(GlassesCameraLauncher.RESTART, call.argument<Boolean>("restart") == true)
                            .putExtra(GlassesCameraLauncher.RECONNECT, call.argument<Boolean>("reconnect") == true))
                        if (accepted != null) runCatching { parent?.send(Message.obtain().apply {
                            what = GlassesCameraLauncher.PHOTO_READY
                            data = Bundle().apply { putString(GlassesCameraLauncher.TOKEN, token) }
                        }) }
                        else if (call.argument<Boolean>("restart") != true) runCatching { parent?.send(Message.obtain().apply {
                            what = GlassesCameraLauncher.CAMERA_CLOSING
                            data = Bundle().apply { putString(GlassesCameraLauncher.TOKEN, token) }
                        }) }
                        finish()
                    } catch (error: Exception) { reply.error("invalid_image", "Could not return this photo\nTake another photo", null) }
                }
            }
    }

    @Deprecated("Meta camera permission activity result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        bridge?.onActivityResult(requestCode, resultCode, data)
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        bridge?.onRequestPermissionsResult(requestCode, grantResults)
    }
    override fun onDestroy() {
        parentDeath?.let { runCatching { parent?.binder?.unlinkToDeath(it, 0) } }
        bridge?.dispose()
        if (isFinishing) scheduleProcessExit()
        super.onDestroy()
        // MainActivity also kills the reported child PID before releasing its
        // result. This fallback covers normal closure if the result host is gone.
    }

    private fun scheduleProcessExit() {
        // Engine teardown can itself wait on native work. This deadline must
        // not depend on the camera Activity's UI Looper remaining responsive.
        Thread({
            Thread.sleep(500)
            Process.killProcess(Process.myPid())
        }, "JMGlassesExit").apply { isDaemon = true }.start()
    }
}
