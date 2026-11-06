package com.jm.notes

import android.app.Activity
import android.bluetooth.BluetoothManager
import android.content.Intent
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import com.meta.wearable.dat.core.Wearables
import com.meta.wearable.dat.core.types.Permission
import com.meta.wearable.dat.core.types.PermissionError
import com.meta.wearable.dat.core.types.PermissionStatus
import com.meta.wearable.dat.core.types.RegistrationError
import com.meta.wearable.dat.core.types.RegistrationState
import com.meta.wearable.dat.core.types.WearablesError
import com.meta.wearable.dat.core.types.DeviceIdentifier
import com.meta.wearable.dat.core.types.LinkState
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.io.File
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

internal class CaptureFailure(val code: String, message: String) : Exception(message)
internal suspend fun <T> bounded(milliseconds: Long, code: String, message: String, action: suspend CoroutineScope.() -> T): T =
    try { withTimeout(milliseconds, action) }
    catch (e: TimeoutCancellationException) { throw CaptureFailure(code, message) }

/** Registration/Android permissions and Flutter channels; the live session owns camera work. */
class GlassesCaptureBridge(private val activity: Activity, messenger: BinaryMessenger, private val textures: TextureRegistry,
                          private val outputRoot: File = activity.cacheDir) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val channel = MethodChannel(messenger, "jm_notes/glasses_capture")
    private val events = EventChannel(messenger, "jm_notes/glasses_capture/progress")
    private var sink: EventChannel.EventSink? = null
    private var job: Job? = null
    private var sessionId: String? = null
    private var lastSessionId: String? = null
    private var live: GlassesLiveSession? = null
    private val sdk = GlassesSdkExecutor.shared
    private var initialized = false
    private var nearbyRequest: CancellableContinuation<Boolean>? = null
    private var cameraRequest: CancellableContinuation<PermissionStatus>? = null
    private var nearbyPromptOpen = false
    private var cameraPromptOpen = false
    private var registrationReturned: CompletableDeferred<Unit>? = null
    private val expectsDeveloperMode by lazy {
        @Suppress("DEPRECATION")
        val info = activity.packageManager.getApplicationInfo(activity.packageName, PackageManager.GET_META_DATA)
        info.metaData?.get("com.meta.wearable.mwdat.APPLICATION_ID")?.toString() == "0"
    }
    private val permissionContract = Wearables.RequestPermissionContract()

    init {
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink) { sink = eventSink }
            override fun onCancel(arguments: Any?) { sink = null }
        })
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "startPreview", "reconnect" -> {
                    val owner = call.argument<String>("session")
                    if (owner.isNullOrBlank()) {
                        reply.error("invalid_request", "Open the camera again to start a new session", null)
                    } else if (job != null || nearbyPromptOpen || cameraPromptOpen) {
                        if (nearbyPromptOpen || cameraPromptOpen) {
                            reply.error("busy", "Finish the access request on your phone or in Meta AI, then try again", null)
                        } else if (job?.isCancelled == true) {
                            reply.error("camera_cleanup_pending", "The previous camera is still closing\nWait a moment and try again", null)
                        } else {
                            reply.error("busy", "Another camera attempt is running\nClose it before opening this one", null)
                        }
                    } else {
                        sessionId = owner
                        lastSessionId = owner
                        Log.i("JMGlassesCapture", "Camera request ${call.method} session=${owner.takeLast(8)}")
                        job = scope.launch(start = CoroutineStart.LAZY) {
                            var replied = false
                            try {
                                if (!sdk.available) {
                                    progress("closing")
                                    sdk.awaitAvailable()
                                }
                                val output = if (call.method == "startPreview") validateOutput(requireNotNull(call.argument<String>("output"))) else null
                                prepare(forceReconnect = call.method == "reconnect")
                                if (output == null) { reply.success(null); replied = true }
                                else {
                                    progress("connecting")
                                    val inbox = withContext(Dispatchers.IO) { photoInbox(activity.applicationContext) }
                                    var attempt = 0
                                    while (true) {
                                        if (!sdk.available) {
                                            progress("closing")
                                            sdk.awaitAvailable()
                                        }
                                        val feedback = GlassesCaptureFeedback.create(activity.applicationContext)
                                        val current = GlassesLiveSession(textures, emit = { emit(owner, it) }, inbox = inbox, owner = owner, sdk = sdk,
                                            onCaptureAccepted = { feedback?.play() })
                                        live = current
                                        try {
                                            current.run(output) { result ->
                                                replied = true
                                                reply.success(result + ("session" to owner) + ("protocol" to PROTOCOL_VERSION))
                                            }
                                            break
                                        } catch (error: CaptureFailure) {
                                            // One fresh startup after complete teardown, only for
                                            // a transient device rejection before any preview.
                                            if (replied || attempt++ > 0 || error.code !in setOf("session_ended", "glasses_unavailable", "connection_timeout", "dat_runtime_unavailable")) throw error
                                            if (!sdk.available || !connectionRecovery.resetOnce { reinitializeSdk() }) throw error
                                            Log.i("JMGlassesCapture", "Retrying camera startup after ${error.code}")
                                            progress("connecting")
                                            delay(750)
                                        } finally {
                                            withContext(NonCancellable + Dispatchers.IO) { feedback?.close() }
                                        }
                                    }
                                }
                            } catch (e: CancellationException) {
                                if (!replied) reply.error("capture_cancelled", "Camera closed", null)
                            } catch (e: Exception) {
                                Log.w("JMGlassesCapture", "Live camera failed", e)
                                val failure = e as? CaptureFailure ?: CaptureFailure("preview_failed", "Could not open the live camera\nReconnect in Meta AI and try again")
                                if (failure.code in setOf("camera_permission_denied", "photo_permission_denied", "developer_mode_required")) verifiedCameraDevices.clear()
                                if (failure.code == "sdk_connection_busy") {
                                    Thread.getAllStackTraces().entries.firstOrNull { it.key.name == "JMGlassesSdk" }?.let {
                                        Log.w("JMGlassesCapture", "SDK worker after timeout: ${it.value.take(16).joinToString(" <- ")}")
                                    }
                                }
                                if (!replied) reply.error(failure.code, failure.message, null)
                                else emit(owner, mapOf("stage" to "error", "code" to failure.code, "message" to failure.message))
                            } finally {
                                if (sessionId == owner) {
                                    live = null
                                    job = null
                                    sessionId = null
                                }
                                emit(owner, mapOf("stage" to "stopped"))
                            }
                        }
                        job?.start()
                    }
                }
                "capture" -> {
                    if (call.argument<String>("session") == sessionId && live?.capture("phone") == true) reply.success(null)
                    else reply.error("camera_not_ready", "Wait for the live camera, then try the shutter again", null)
                }
                "cancel" -> scope.launch {
                    val owner = call.argument<String>("session")
                    if (owner != null && owner == sessionId) {
                        val ending = job
                        sharedPhotoInbox?.abandon()
                        Log.i("JMGlassesCapture", "Cancel requested for active camera")
                        ending?.cancelAndJoin()
                        Log.i("JMGlassesCapture", "Camera cancellation acknowledged")
                    } else if (owner != null) {
                        // A late cleanup from a closed route cannot stop a new
                        // camera or discard a new route's pending photo.
                        sharedPhotoInbox?.abandon(owner)
                    }
                    reply.success(null)
                }
                "openGlassesUpdate" -> {
                    if (!initialized) reply.error("sdk_unavailable", "Connect your glasses in Meta AI before checking for updates", null)
                    else Wearables.openDATGlassesAppUpdate(activity).fold(
                        onSuccess = { reply.success(null) },
                        onFailure = { _, _ -> reply.error("update_unavailable", "Open Meta AI and check the glasses DAT package in Developer mode", null) },
                    )
                }
                "openMetaAI" -> {
                    val intent = activity.packageManager.getLaunchIntentForPackage("com.facebook.stella")
                    if (intent == null) reply.error("meta_ai_unavailable", "Install Meta AI and connect your glasses before opening the camera", null)
                    else try {
                        activity.startActivity(intent)
                        reply.success(null)
                    } catch (error: Exception) {
                        reply.error("meta_ai_unavailable", "Could not open Meta AI\nOpen it from your phone's app list", null)
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    private fun emit(owner: String, event: Map<String, Any?>) {
        sink?.success(event + ("session" to owner))
    }
    private fun progress(stage: String) { sessionId?.let { emit(it, mapOf("stage" to stage)) } }

    private suspend fun validateOutput(outputPath: String): File = withContext(Dispatchers.IO) {
        File(outputPath).canonicalFile.also {
            require(it.parentFile?.parentFile == outputRoot.canonicalFile)
            require(it.parentFile?.name?.startsWith("jm_glasses_capture_") == true)
            require(it.name == "capture.jpg")
        }
    }

    private suspend fun prepare(forceReconnect: Boolean = false) {
        if (forceReconnect) {
            verifiedCameraDevices.clear()
        }
        progress("nearby")
        val missingBluetooth = missingGlassesBluetoothPermissions(Build.VERSION.SDK_INT) {
            activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
        }
        if (missingBluetooth.isNotEmpty()) {
            val granted = bounded(90_000, "nearby_permission_timeout", "Allow Nearby devices access, then try again") {
                suspendCancellableCoroutine { continuation ->
                    nearbyRequest = continuation
                    nearbyPromptOpen = true
                    continuation.invokeOnCancellation { nearbyRequest = null }
                    try {
                        activity.requestPermissions(missingBluetooth.toTypedArray(), NEARBY_REQUEST)
                    } catch (e: Exception) {
                        nearbyPromptOpen = false
                        nearbyRequest = null
                        continuation.resumeWithException(CaptureFailure("nearby_permission_denied", "Allow Nearby devices access in phone settings to connect your glasses"))
                    }
                }
            }
            if (!granted) throw CaptureFailure("nearby_permission_denied", "Allow Nearby devices access in phone settings to connect your glasses")
        }
        if (activity.getSystemService(BluetoothManager::class.java)?.adapter?.isEnabled != true) {
            throw CaptureFailure("bluetooth_off", "Turn on Bluetooth and connect your glasses in Meta AI")
        }
        try { activity.packageManager.getPackageInfo("com.facebook.stella", 0) }
        catch (e: PackageManager.NameNotFoundException) {
            throw CaptureFailure("meta_ai_unavailable", "Install Meta AI and pair your glasses before connecting")
        }
        if (!initialized) {
            sdk.call("initialize the glasses runtime") { Wearables.initialize(activity.applicationContext) }.fold(
                onSuccess = { initialized = true },
                onFailure = { error, cause ->
                    if (error == WearablesError.ALREADY_INITIALIZED) {
                        // SDK lifetime is the process; this bridge belongs to
                        // one Activity and can be recreated without process death.
                        initialized = true
                    } else {
                        Log.w("JMGlassesCapture", "SDK initialization: ${error.description}", cause)
                        throw CaptureFailure("sdk_unavailable", "Could not start the glasses connection\nUpdate Meta AI and try again")
                    }
                },
            )
        }
        if (Wearables.registrationState.value == RegistrationState.UNAVAILABLE) {
            bounded(10_000, "meta_ai_unavailable", "Open Meta AI and check that your glasses are paired, then try again") {
                Wearables.registrationState.first { it != RegistrationState.UNAVAILABLE }
            }
        }
        if (forceReconnect && Wearables.registrationState.value == RegistrationState.REGISTERED) {
            progress("registration")
            bounded(90_000, "reconnect_timeout", "Complete disconnecting J&M Notes in Meta AI, then try connecting again") {
                val returned = CompletableDeferred<Unit>()
                registrationReturned = returned
                try {
                    Wearables.startUnregistration(activity)
                    Wearables.registrationState.first { it == RegistrationState.AVAILABLE }
                    returned.await()
                } finally {
                    if (registrationReturned === returned) registrationReturned = null
                }
            }
        }
        if (Wearables.registrationState.value != RegistrationState.REGISTERED) {
            verifiedCameraDevices.clear()
            progress("registration")
            bounded(90_000, "registration_timeout", "Complete the connection in Meta AI, then return and try again") {
                coroutineScope {
                    val returned = CompletableDeferred<Unit>()
                    registrationReturned = returned
                    val errors = launch(start = CoroutineStart.UNDISPATCHED) {
                        val error = Wearables.registrationErrorStream.first { it != RegistrationError.ALREADY_REGISTERED }
                        throw CaptureFailure("registration_failed", if (error == RegistrationError.META_AI_NOT_INSTALLED)
                            "Install Meta AI and pair your glasses before connecting"
                        else "Could not connect J&M Notes to Meta AI\nCheck your internet connection and approve the request in Meta AI")
                    }
                    try {
                        val startingState = Wearables.registrationState.value
                        if (startingState != RegistrationState.REGISTERED && startingState != RegistrationState.REGISTERING) {
                            Wearables.startRegistration(activity)
                        }
                        var registering = false
                        Wearables.registrationState.first { state ->
                            if (state == RegistrationState.REGISTERING) registering = true
                            if (registering && state == RegistrationState.AVAILABLE) {
                                throw CaptureFailure("registration_cancelled", "Connection was not completed\nTry again when you are ready")
                            }
                            state == RegistrationState.REGISTERED
                        }
                        // REGISTERED can precede Meta AI's activity result. The
                        // SDK sets isDevMode only when that result is delivered.
                        if (startingState != RegistrationState.REGISTERED) {
                            returned.await()
                        }
                    } finally {
                        errors.cancel()
                        if (registrationReturned === returned) registrationReturned = null
                    }
                }
            }
        }
        if (expectsDeveloperMode && !Wearables.isDevMode) {
            throw CaptureFailure("developer_mode_required", "Meta AI has not enabled Developer Mode for J&M Notes\nReconnect this app and approve the connection again")
        }
        Log.i("JMGlassesCapture", "Registration ready: ${Wearables.registrationState.value}, developerMode=${Wearables.isDevMode}")
        bounded(3_000, "no_glasses", "Connect your glasses in Meta AI, put them on, then open the camera again") {
            Wearables.devices.first { it.isNotEmpty() }
        }
        Log.i("JMGlassesCapture", "SDK links=${Wearables.devices.value.mapNotNull { Wearables.devicesMetadata[it]?.value?.linkState?.name }}")
        progress("link")
        val linkStarted = android.os.SystemClock.elapsedRealtime()
        connectionRecovery.awaitLink(
            wait = {
                awaitGlassesLink(Wearables.devices.map { ids ->
                    ids.mapNotNull { id -> Wearables.devicesMetadata[id]?.map { it.linkState } }
                })
            },
            reset = { progress("recovering_connection"); reinitializeSdk() },
        )
        Log.i("JMGlassesCapture", "SDK link readyMs=${android.os.SystemClock.elapsedRealtime() - linkStarted}")
        val connectedDevices = Wearables.devices.value.filter {
            Wearables.devicesMetadata[it]?.value?.linkState == LinkState.CONNECTED
        }.toSet()
        if (connectedDevices.isNotEmpty() && verifiedCameraDevices.containsAll(connectedDevices)) {
            // The SDK still enforces camera access when the capability starts.
            // Avoid reopening a remote permissions channel on every photograph.
            Log.i("JMGlassesCapture", "Reusing confirmed camera grant for connected glasses")
            return
        }
        progress("permission")
        val started = android.os.SystemClock.elapsedRealtime()
        val currentPermission = bounded(15_000, "camera_permission_timeout", "The glasses access check did not finish\nKeep your glasses nearby and try again") {
            awaitGlassesCameraPermission(
                check = {
                    sdk.call("check glasses camera access") {
                        // The SDK may wait on a channel monitor before suspending.
                        // Use the same bounded worker as the other SDK commands.
                        runBlocking {
                            checkGlassesPermissionRequest {
                                Wearables.checkPermissionStatus(Permission.CAMERA).fold(
                                    onSuccess = { Pair(it, null) }, onFailure = { error, _ -> Pair(null, error) },
                                )
                            }
                        }
                    }
                },
                report = { error, attempt ->
                    Log.i("JMGlassesCapture", "Camera permission attempt=$attempt result=${error.name}")
                    if (error in setOf(PermissionError.NO_DEVICE, PermissionError.NO_DEVICE_WITH_CONNECTION, PermissionError.CONNECTION_ERROR)) progress("link")
                },
            )
        }
        Log.i("JMGlassesCapture", "Camera permission readyMs=${android.os.SystemClock.elapsedRealtime() - started}")
        if (currentPermission != PermissionStatus.Granted) {
            val granted = bounded(90_000, "camera_permission_timeout", "Approve glasses camera access in Meta AI, then try again") {
                suspendCancellableCoroutine { continuation ->
                    cameraRequest = continuation
                    cameraPromptOpen = true
                    continuation.invokeOnCancellation { cameraRequest = null }
                    try {
                        activity.startActivityForResult(permissionContract.createIntent(activity, Permission.CAMERA), CAMERA_REQUEST)
                    } catch (e: Exception) {
                        cameraPromptOpen = false
                        cameraRequest = null
                        continuation.resumeWithException(CaptureFailure("meta_ai_unavailable", "Could not open Meta AI\nUpdate it and check your glasses connection"))
                    }
                }
            }
            if (granted != PermissionStatus.Granted) throw CaptureFailure("camera_permission_denied", "Camera access was not allowed\nApprove glasses camera access in Meta AI to take a photo")
        }
        verifiedCameraDevices.addAll(connectedDevices)
    }

    private suspend fun reinitializeSdk() {
        // Only after old session teardown. Never unregister or clear user data.
        sdk.awaitAvailable()
        Log.i("JMGlassesCapture", "One-time SDK connection recovery")
        sdk.call("restore the glasses connection") {
            Wearables.reset()
            initialized = false
            Wearables.initialize(activity.applicationContext).fold(
                onSuccess = { initialized = true },
                onFailure = { error, _ ->
                    if (error == WearablesError.ALREADY_INITIALIZED) initialized = true
                    else throw CaptureFailure("sdk_unavailable", "Could not restore the glasses connection\nClose and reopen J&M Notes")
                },
            )
        }
        verifiedCameraDevices.clear()
        if (expectsDeveloperMode && !Wearables.isDevMode) {
            throw CaptureFailure("developer_mode_required", "Reconnect J&M Notes in Meta AI and approve Developer Mode access again")
        }
    }

    private fun permissionFailure(error: PermissionError) = glassesPermissionFailure(error)

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != CAMERA_REQUEST) {
            // MainActivity calls us after super, so the SDK registry callback
            // has already recorded the result, including its Developer Mode bit.
            registrationReturned?.complete(Unit)
            return false
        }
        cameraPromptOpen = false
        val continuation = cameraRequest
        cameraRequest = null
        if (continuation?.isActive == true) {
            try {
                val result = permissionContract.parseResult(resultCode, data)
                result.fold(onSuccess = { continuation.resume(it) }, onFailure = { error, _ -> continuation.resumeWithException(permissionFailure(error)) })
            } catch (e: Exception) {
                if (continuation.isActive) continuation.resumeWithException(CaptureFailure("camera_permission_failed", "Could not confirm camera access\nReturn to Meta AI and try again"))
            }
        }
        return true
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != NEARBY_REQUEST) return
        nearbyPromptOpen = false
        val continuation = nearbyRequest
        nearbyRequest = null
        if (continuation?.isActive == true) continuation.resume(grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED })
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
        sink = null
        lastSessionId?.let { sharedPhotoInbox?.abandon(it) }
        scope.cancel()
    }
    private companion object {
        const val PROTOCOL_VERSION = 2
        val connectionRecovery = GlassesConnectionRecovery()
        val verifiedCameraDevices = mutableSetOf<DeviceIdentifier>()
        @Volatile var sharedPhotoInbox: GlassesPhotoInbox? = null
        fun photoInbox(context: Context): GlassesPhotoInbox = synchronized(GlassesCaptureBridge::class.java) {
            sharedPhotoInbox ?: run {
                val preferences = context.getSharedPreferences("glasses_photo_inbox", Context.MODE_PRIVATE)
                GlassesPhotoInbox(preferences.getString("state", null)) { state ->
                    check(preferences.edit().putString("state", state).commit()) { "Photo state was not saved" }
                }.also { sharedPhotoInbox = it }
            }
        }
        const val NEARBY_REQUEST = 8491
        const val CAMERA_REQUEST = 8492
    }
}
