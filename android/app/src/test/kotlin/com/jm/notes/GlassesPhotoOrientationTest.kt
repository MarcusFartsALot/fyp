package com.jm.notes

import org.junit.Assert.assertArrayEquals
import org.junit.Test

class GlassesPhotoOrientationTest {
    // Track four distinct source corners through each TIFF/EXIF transform.
    private fun corners(value: Int): IntArray {
        val transform = GlassesPhotoOrientation.fromExif(value)
        val result = IntArray(4)
        val source = listOf(0 to 0, 1 to 0, 0 to 1, 1 to 1)
        source.forEachIndexed { index, (x, y) ->
            val rotated = when (transform.rotation) {
                90 -> (1 - y) to x
                180 -> (1 - x) to (1 - y)
                270 -> y to (1 - x)
                else -> x to y
            }
            val targetX = if (transform.mirrorX) 1 - rotated.first else rotated.first
            result[rotated.second * 2 + targetX] = index
        }
        return result
    }

    @Test fun allExifRotationsAndMirrorsKeepTheCorrectCorners() {
        val expected = listOf(
            intArrayOf(0, 1, 2, 3), intArrayOf(1, 0, 3, 2),
            intArrayOf(3, 2, 1, 0), intArrayOf(2, 3, 0, 1),
            intArrayOf(0, 2, 1, 3), intArrayOf(2, 0, 3, 1),
            intArrayOf(3, 1, 2, 0), intArrayOf(1, 3, 0, 2),
        )
        for (exif in 1..8) assertArrayEquals("EXIF=$exif", expected[exif - 1], corners(exif))
    }

    @Test fun absentOrUnknownOrientationDoesNotInventARotation() {
        assertArrayEquals(intArrayOf(0, 1, 2, 3), corners(0))
        assertArrayEquals(intArrayOf(0, 1, 2, 3), corners(99))
    }
}
