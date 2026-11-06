package com.jm.notes

import org.junit.Assert.*
import org.junit.Test

class GlassesVideoPacketsTest {
    private fun nal(type: Int, four: Boolean = true, payload: Int = 9): ByteArray =
        (if (four) byteArrayOf(0, 0, 0, 1) else byteArrayOf(0, 0, 1)) + byteArrayOf((type shl 1).toByte(), 1, payload.toByte())

    @Test fun embeddedParametersAreKeptWithoutDiscardingTheFirstPicture() {
        val parser = GlassesVideoPackets()
        val data = nal(32) + nal(33) + nal(34) + nal(19)
        val frame = parser.inspect(data)
        assertTrue(frame.keyFrame)
        assertTrue(frame.hasPicture)
        assertArrayEquals(data, frame.bytes)
        assertArrayEquals(nal(32) + nal(33) + nal(34), parser.configuration)
    }

    @Test fun separateParameterPacketsRequireTheCompleteConfiguration() {
        val parser = GlassesVideoPackets()
        assertFalse(parser.inspect(nal(32)).hasPicture)
        assertNull(parser.configuration)
        parser.inspect(nal(33))
        assertNull(parser.configuration)
        parser.inspect(nal(34))
        assertNotNull(parser.configuration)
        val revision = parser.revision
        parser.inspect(nal(32) + nal(33) + nal(34))
        assertEquals(revision, parser.revision)
    }

    @Test fun changedParametersInvalidateTheOldDecoderConfiguration() {
        val parser = GlassesVideoPackets()
        parser.inspect(nal(32) + nal(33) + nal(34))
        val revision = parser.revision
        parser.inspect(nal(33, payload = 11))
        assertTrue(parser.revision > revision)
        assertArrayEquals(nal(32) + nal(33, payload = 11) + nal(34), parser.configuration)
    }

    @Test fun bothAnnexBStartCodesAndEveryRandomAccessTypeAreRecognized() {
        for (type in 16..23) {
            val parser = GlassesVideoPackets()
            val bytes = nal(32, false) + nal(33) + nal(34, false) + nal(type)
            assertEquals(4, GlassesVideoPackets.split(bytes).size)
            assertTrue(parser.inspect(bytes).keyFrame)
        }
        assertFalse(GlassesVideoPackets().inspect(nal(1)).keyFrame)
    }

    @Test fun malformedAndEmptyPacketsCannotStartAPreview() {
        for (bytes in listOf(byteArrayOf(), byteArrayOf(0, 0, 1), byteArrayOf(0, 0, 0, 1), byteArrayOf(9, 8, 7))) {
            val parser = GlassesVideoPackets()
            assertFalse(parser.inspect(bytes).hasPicture)
            assertNull(parser.configuration)
        }
    }

    @Test fun resettingBeforeARetryDoesNotReuseStaleParameterSets() {
        val parser = GlassesVideoPackets()
        parser.inspect(nal(32) + nal(33) + nal(34) + nal(19))
        parser.clear()
        assertNull(parser.configuration)
        assertTrue(parser.inspect(nal(19)).keyFrame)
        assertNull(parser.configuration)
    }
}
