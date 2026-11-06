package com.jm.notes

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.nio.file.Files

class GlassesCaptureStorageTest {
    @Test fun sweepRemovesOnlyOwnedRootsFromTheStartupSnapshot() {
        val base = Files.createTempDirectory("glasses-storage").toFile().canonicalFile
        try {
            val cache = File(base, "cache").apply { mkdir() }
            val old = File(cache, "jm_glasses_session_12345678-1234-1234-1234-123456789abc").apply { mkdir() }
            File(old, "capture.partial").writeText("abandoned")
            val other = File(cache, "gallery").apply { mkdir() }
            val unknown = File(cache, "jm_glasses_session_do-not-delete").apply { mkdir() }
            val outside = File(base, "jm_glasses_session_11111111-1234-1234-1234-123456789abc").apply { mkdir() }
            val crop = File(cache, "jm-ocr-ABC123").apply { mkdir() }
            val legacy = File(cache, "jm_glasses_capture_ABC123").apply { mkdir() }
            val snapshot = cache.listFiles()!!.toList() + outside
            val active = File(cache, "jm_glasses_session_22222222-1234-1234-1234-123456789abc").apply { mkdir() }
            GlassesCaptureStorage.prune(cache, snapshot)
            assertFalse(old.exists())
            assertFalse(crop.exists())
            assertFalse(legacy.exists())
            assertTrue(active.exists())
            assertTrue(other.exists())
            assertTrue(unknown.exists())
            assertTrue(outside.exists())
        } finally { base.deleteRecursively() }
    }
}
