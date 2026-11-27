package com.jm.notes

import android.accounts.Account
import android.app.Activity
import android.content.Intent
import android.net.Uri
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// DAT records Meta AI's Developer Mode result through ComponentActivity's
// activity-result registry. A plain FlutterActivity cannot deliver that result.
class MainActivity : FlutterFragmentActivity() {
    private val pdfExportBridge = PdfExportBridge(this)
    private var audioRouteBridge: AudioRouteBridge? = null
    private var glassesAudioBridge: GlassesAudioBridge? = null
    private var glassesCameraLauncher: GlassesCameraLauncher? = null
    private var pickerReply: MethodChannel.Result? = null
    private val pickerRequestCode = 4827

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        pdfExportBridge.attach(messenger)
        audioRouteBridge = AudioRouteBridge(this, messenger)
        glassesAudioBridge = GlassesAudioBridge(this, messenger).also { it.handleIntent(intent) }
        NotificationBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        glassesCameraLauncher = GlassesCameraLauncher(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jm_notes/google_drive")
            .setMethodCallHandler { call, reply ->
                when (call.method) {
                    "pickFolder" -> {
                        val email = call.argument<String>("email")
                        if (email.isNullOrBlank()) {
                            reply.error("account", "A linked Google account is required", null)
                        } else if (pickerReply != null) {
                            reply.error("busy", "Google Drive picker is already open", null)
                        } else {
                            pickerReply = reply
                            try {
                                val request = AuthorizationRequest.builder()
                                    .setAccount(Account(email, "com.google"))
                                    .setRequestedScopes(listOf(Scope("https://www.googleapis.com/auth/drive.file")))
                                    .setOptOutIncludingGrantedScopes(true)
                                    .setPrompt(AuthorizationRequest.Prompt.CONSENT)
                                    .addResourceParameter(AuthorizationRequest.ResourceParameter.PICKER_OAUTH_TRIGGER, "true")
                                    .addResourceParameter(AuthorizationRequest.ResourceParameter.PICKER_ALLOW_FOLDER_SELECTION, "true")
                                    .addResourceParameter(AuthorizationRequest.ResourceParameter.PICKER_ALLOW_MULTIPLE, "false")
                                    .addResourceParameter(AuthorizationRequest.ResourceParameter.PICKER_MIMETYPES, "application/vnd.google-apps.folder")
                                    .build()
                                Identity.getAuthorizationClient(this).authorize(request)
                                    .addOnSuccessListener { result ->
                                        try {
                                            if (result.hasResolution()) {
                                                startIntentSenderForResult(result.pendingIntent!!.intentSender, pickerRequestCode, null, 0, 0, 0)
                                            } else {
                                                finishPicker(result)
                                            }
                                        } catch (e: Exception) {
                                            failPicker()
                                        }
                                    }
                                    .addOnFailureListener { failPicker() }
                            } catch (e: Exception) {
                                failPicker()
                            }
                        }
                    }
                    "openDrive" -> {
                        val id = call.argument<String>("id")
                        val email = call.argument<String>("email")
                        val folder = call.argument<Boolean>("folder") ?: true
                        if (id != null && !id.matches(Regex("[A-Za-z0-9_-]+"))) {
                            reply.error("invalid", "Invalid Drive item", null)
                        } else {
                            val path = if (id == null) "/drive/my-drive" else if (folder) "/drive/folders/$id" else "/file/d/$id/view"
                            val url = Uri.parse("https://drive.google.com$path").buildUpon()
                                .apply { if (email != null) appendQueryParameter("authuser", email) }.build()
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, url))
                                reply.success(null)
                            } catch (e: Exception) {
                                reply.error("unavailable", "Install Google Drive or a browser to open this link", null)
                            }
                        }
                    }
                    else -> reply.notImplemented()
                }
            }
    }

    private fun finishPicker(result: AuthorizationResult) {
        val reply = pickerReply ?: return
        pickerReply = null
        val ids = result.tokenResponseParams?.getString("picked_file_ids")
        if (ids.isNullOrBlank()) {
            reply.success(null)
        } else {
            reply.success(mapOf("ids" to ids, "token" to result.accessToken))
        }
    }

    private fun failPicker() {
        pickerReply?.error("picker_failed", "Could not open Google Drive; check that Google Picker API is enabled and Google Play services is up to date", null)
        pickerReply = null
    }

    @Deprecated("Used for Google authorization resolution")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (glassesAudioBridge?.onActivityResult(requestCode, resultCode, data) == true) return
        if (glassesCameraLauncher?.onActivityResult(requestCode, resultCode, data) == true) return
        if (requestCode != pickerRequestCode) return
        if (resultCode != Activity.RESULT_OK) {
            pickerReply?.success(null)
            pickerReply = null
            return
        }
        try {
            finishPicker(Identity.getAuthorizationClient(this).getAuthorizationResultFromIntent(data))
        } catch (e: Exception) {
            failPicker()
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        glassesAudioBridge?.onRequestPermissionsResult(requestCode, grantResults)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        glassesAudioBridge?.handleIntent(intent)
    }

    override fun onDestroy() {
        pdfExportBridge.detach()
        audioRouteBridge?.dispose()
        glassesAudioBridge?.dispose()
        glassesCameraLauncher?.dispose()
        pickerReply?.error("cancelled", "Google Drive picker closed; please retry", null)
        pickerReply = null
        super.onDestroy()
    }
}
