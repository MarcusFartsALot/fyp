package com.jm.notes

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class GlassesCameraResultTest {
    @get:Rule val temporary = TemporaryFolder()
    @Test fun acceptsOnlyAnOwnedNonemptyCapture() {
        val root = temporary.newFolder("jm_glasses_session_test")
        val child = File(root, "jm_glasses_capture_test").apply { mkdir() }
        val photo = File(child, "capture.jpg").apply { writeBytes(byteArrayOf(1, 2)) }
        assertEquals(photo.canonicalFile, GlassesCameraLauncher.validatePhoto(root, photo.path))
    }
    @Test fun cannotReturnAnotherSessionsPhotoOrAnArbitraryFile() {
        val root = temporary.newFolder("jm_glasses_session_test")
        val elsewhere = temporary.newFolder("other")
        val child = File(elsewhere, "jm_glasses_capture_test").apply { mkdir() }
        val photo = File(child, "capture.jpg").apply { writeBytes(byteArrayOf(1)) }
        rejected { GlassesCameraLauncher.validatePhoto(root, photo.path) }
        rejected { GlassesCameraLauncher.validatePhoto(root, File(root, "../../other/jm_glasses_capture_test/capture.jpg").path) }
    }
    @Test fun aPartialOrEmptyPhotoCannotReachTheCrop() {
        val root = temporary.newFolder("jm_glasses_session_test")
        val child = File(root, "jm_glasses_capture_test").apply { mkdir() }
        val partial = File(child, "capture.partial").apply { writeBytes(byteArrayOf(1)) }
        rejected { GlassesCameraLauncher.validatePhoto(root, partial.path) }
        rejected { GlassesCameraLauncher.validatePhoto(root, File(child, "capture.jpg").apply { createNewFile() }.path) }
    }
    private fun rejected(action: () -> Unit) {
        try { action(); fail("Must reject an invalid photo result") }
        catch (_: IllegalArgumentException) { }
    }
}
