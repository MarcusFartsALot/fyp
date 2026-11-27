package com.jm.notes

import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class PdfExportBridge(private val activity: MainActivity) {
    private var channel: MethodChannel? = null
    private var pending: Export? = null
    private val saveDocument = activity.registerForActivityResult(
        ActivityResultContracts.CreateDocument("application/pdf")
    ) { destination ->
        val export = pending ?: return@registerForActivityResult
        if (destination == null) {
            pending = null
            export.reply.success(null)
            return@registerForActivityResult
        }

        // A document provider can write to local or cloud storage.
        Thread({
            val saved = try {
                val stream = activity.contentResolver.openOutputStream(destination, "wt")
                stream?.use { it.write(export.bytes) } != null
            } catch (_: Exception) {
                false
            }
            activity.runOnUiThread {
                if (pending === export) {
                    pending = null
                    if (saved) {
                        export.reply.success(destination.toString())
                    } else {
                        export.reply.error("write_failed", "Could not save the PDF", null)
                    }
                }
            }
        }, "jm-pdf-export").start()
    }

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "jm_notes/pdf_export").also { bridge ->
            bridge.setMethodCallHandler { call, reply ->
                if (call.method != "savePdf") {
                    reply.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                if (name.isNullOrBlank() || bytes == null || bytes.isEmpty()) {
                    reply.error("invalid_pdf", "No PDF is ready to save", null)
                } else if (pending != null) {
                    reply.error("busy", "A PDF save is already in progress", null)
                } else {
                    pending = Export(bytes, reply)
                    try {
                        saveDocument.launch(name)
                    } catch (_: Exception) {
                        pending = null
                        reply.error("unavailable", "Could not open the PDF save dialog", null)
                    }
                }
            }
        }
    }

    fun detach() {
        pending?.reply?.success(null)
        pending = null
        channel?.setMethodCallHandler(null)
        channel = null
    }

    private data class Export(val bytes: ByteArray, val reply: MethodChannel.Result)
}
