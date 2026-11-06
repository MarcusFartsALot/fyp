package com.jm.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.util.Log
import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException

/** Keep original resolution. Never promote a video frame to an OCR still. */
internal object GlassesPhotoFile {
    fun write(bytes: ByteArray, output: File) {
        if (bytes.isEmpty() || bytes.size > 64 * 1024 * 1024) throw CaptureFailure("invalid_image", "The photo could not be opened\nTry again")
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw CaptureFailure("invalid_image", "The glasses did not send a readable photo\nTry again")
        val orientation = try {
            ByteArrayInputStream(bytes).use {
                ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            }
        } catch (error: IOException) {
            throw CaptureFailure("invalid_image", "Could not read this photo's orientation\nTry taking the photo again")
        }
        val transform = GlassesPhotoOrientation.fromExif(orientation)
        val partial = File(output.parentFile, "capture.partial")
        var decoded: Bitmap? = null
        var upright: Bitmap? = null
        try {
            if (bounds.outMimeType == "image/jpeg") {
                // Flutter's image codec and ML Kit honor JPEG EXIF orientation.
                // Preserve the original JPEG rather than rotating and recompressing
                // a full-resolution bitmap just to show the crop editor.
                partial.writeBytes(bytes)
            } else {
                // BitmapFactory does not bake HEIC EXIF orientation into the pixels.
                // Read it before decoding; re-encoding alone would discard the tag.
                val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                    ?: throw CaptureFailure("invalid_image", "The captured photo could not be decoded\nTry again")
                decoded = bitmap
                val matrix = Matrix().apply {
                    postRotate(transform.rotation.toFloat())
                    if (transform.mirrorX) postScale(-1f, 1f)
                }
                val normalized = if (matrix.isIdentity) bitmap else Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, false)
                upright = normalized
                partial.outputStream().use {
                    if (!normalized.compress(Bitmap.CompressFormat.JPEG, 94, it)) throw CaptureFailure("invalid_image", "The photo could not be saved\nTry again")
                }
            }
            if (!partial.renameTo(output)) throw IOException("Could not finalize photo")
            Log.i("JMGlassesCapture", "OCR photo pixels=${bounds.outWidth}x${bounds.outHeight} exif=$orientation bytes=${output.length()}")
        } catch (error: OutOfMemoryError) {
            throw CaptureFailure("photo_memory", "The phone needs more free memory to open this photo\nClose other apps and try again")
        } catch (error: IOException) {
            throw CaptureFailure("storage_unavailable", "Could not save this photo\nCheck free space on your phone and try again")
        } finally {
            upright?.let { if (it !== decoded) it.recycle() }
            decoded?.recycle()
            partial.delete()
        }
    }
}
