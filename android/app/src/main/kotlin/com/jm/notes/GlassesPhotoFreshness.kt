package com.jm.notes

import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayInputStream
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.ResolverStyle

/** SDK PhotoCaptureData.timestamp is the delivery time, not the exposure time.
 * Use the original image's standard EXIF fields; never decode private DAT metadata. */
internal object GlassesPhotoFreshness {
    private val format = DateTimeFormatter.ofPattern("uuuu:MM:dd HH:mm:ss").withResolverStyle(ResolverStyle.STRICT)

    fun read(bytes: ByteArray): Long? = runCatching {
        ByteArrayInputStream(bytes).use { input ->
            val exif = ExifInterface(input)
            parse(exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL),
                exif.getAttribute(ExifInterface.TAG_OFFSET_TIME_ORIGINAL),
                exif.getAttribute(ExifInterface.TAG_SUBSEC_TIME_ORIGINAL))
        }
    }.getOrNull()

    internal fun parse(date: String?, offset: String?, subsecond: String?, localZone: ZoneId = ZoneId.systemDefault()): Long? = runCatching {
        if (date == null) return null
        val time = LocalDateTime.parse(date.trim(), format)
        val millis = if (offset.isNullOrBlank()) time.atZone(localZone).toInstant().toEpochMilli()
            else time.toInstant(ZoneOffset.of(offset.trim())).toEpochMilli()
        val fraction = subsecond?.trim()?.takeIf { it.isNotEmpty() && it.all(Char::isDigit) }
        millis + (fraction?.take(3)?.padEnd(3, '0')?.toInt() ?: 0)
    }.getOrNull()
}
