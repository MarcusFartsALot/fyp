package com.jm.notes

/** TIFF/EXIF transforms, applied to pixels before creating the OCR JPEG. */
internal data class GlassesPhotoOrientation(val rotation: Int, val mirrorX: Boolean) {
    companion object {
        fun fromExif(value: Int) = when (value) {
            2 -> GlassesPhotoOrientation(0, true)
            3 -> GlassesPhotoOrientation(180, false)
            4 -> GlassesPhotoOrientation(180, true)
            5 -> GlassesPhotoOrientation(90, true)
            6 -> GlassesPhotoOrientation(90, false)
            7 -> GlassesPhotoOrientation(270, true)
            8 -> GlassesPhotoOrientation(270, false)
            else -> GlassesPhotoOrientation(0, false)
        }
    }
}
