package com.jm.notes

import java.time.ZoneId
import java.time.Instant
import org.junit.Assert.*
import org.junit.Test

class GlassesPhotoFreshnessTest {
    @Test fun originalTimeIncludesOffsetAndSubseconds() {
        assertEquals(Instant.parse("2026-11-05T14:00:01.123Z").toEpochMilli(),
            GlassesPhotoFreshness.parse("2026:11:05 22:00:01", "+08:00", "123456"))
    }
    @Test fun withoutOffsetUsesThePhoneZoneNotTheDeliveryTime() {
        assertEquals(Instant.parse("2026-11-05T14:00:01Z").toEpochMilli(),
            GlassesPhotoFreshness.parse("2026:11:05 22:00:01", null, null, ZoneId.of("Asia/Kuala_Lumpur")))
    }
    @Test fun invalidOrMissingMetadataCannotProveFreshness() {
        assertNull(GlassesPhotoFreshness.parse(null, null, null))
        assertNull(GlassesPhotoFreshness.parse("2026:02:31 12:00:00", null, null))
        assertNull(GlassesPhotoFreshness.parse("2026:11:05 22:00:01", "invalid", null))
    }
}
