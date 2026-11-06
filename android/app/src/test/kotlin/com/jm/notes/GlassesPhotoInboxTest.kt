package com.jm.notes

import org.junit.Assert.*
import org.junit.Test
import java.util.concurrent.CancellationException

class GlassesPhotoInboxTest {
    @Test fun unseenCancelledPhotoIsRejectedEvenWhenSdkDeliversItAfterTheNextShutter() {
        val inbox = GlassesPhotoInbox()
        val old = inbox.begin(inbox.epoch(), "old")
        inbox.abandon("old")
        val fresh = inbox.begin(inbox.epoch(), "new")
        // No previous hash exists: the cancelled transfer never arrived.
        assertEquals(GlassesPhotoInbox.Delivery.STALE,
            inbox.receive(byteArrayOf(31), fresh.id, old.issuedAtMillis - 1_000))
        assertEquals(fresh.id, inbox.current()!!.id)
        assertEquals(GlassesPhotoInbox.Delivery.ACCEPT,
            inbox.receive(byteArrayOf(32), fresh.id, System.currentTimeMillis()))
    }

    @Test fun missingOriginalCaptureTimeIsNeverReplacedWithArrivalTime() {
        val inbox = GlassesPhotoInbox()
        val fresh = inbox.begin(inbox.epoch(), "new")
        assertEquals(GlassesPhotoInbox.Delivery.UNVERIFIED, inbox.receive(byteArrayOf(42), fresh.id, null))
        assertEquals(fresh.id, inbox.current()!!.id)
    }

    @Test fun aFutureCaptureTimeCannotBeUsedToBypassFreshness() {
        val inbox = GlassesPhotoInbox()
        val fresh = inbox.begin(inbox.epoch(), "new")
        assertEquals(GlassesPhotoInbox.Delivery.STALE,
            inbox.receive(byteArrayOf(43), fresh.id, System.currentTimeMillis() + 60_000))
        assertEquals(fresh.id, inbox.current()!!.id)
    }
    @Test fun cancellingTheCropCannotReuseTheDeliveredPhoto() {
        var saved: String? = null
        val inbox = GlassesPhotoInbox(persist = { saved = it })
        inbox.begin(inbox.epoch())
        assertEquals(GlassesPhotoInbox.Delivery.ACCEPT, inbox.receive(byteArrayOf(1), inbox.current()!!.id, System.currentTimeMillis()))
        inbox.abandon() // User backs out of the crop after delivery.
        val reopened = GlassesPhotoInbox(saved)
        reopened.begin(reopened.epoch())
        val next = reopened.current()!!.id
        assertEquals(GlassesPhotoInbox.Delivery.DUPLICATE, reopened.receive(byteArrayOf(1), next, System.currentTimeMillis()))
        assertEquals(next, reopened.current()!!.id)
        assertEquals(GlassesPhotoInbox.Delivery.ACCEPT, reopened.receive(byteArrayOf(2), next, System.currentTimeMillis()))
    }

    @Test fun aCancelledTransferDoesNotBlockANewShutter() {
        val inbox = GlassesPhotoInbox()
        inbox.begin(inbox.epoch(), "old")
        val old = inbox.current()!!.id
        inbox.abandon()
        assertNull(inbox.current())
        inbox.begin(inbox.epoch(), "fresh")
        val fresh = inbox.current()!!.id
        assertEquals(GlassesPhotoInbox.Delivery.UNSOLICITED, inbox.receive(byteArrayOf(1), old, System.currentTimeMillis()))
        assertEquals(fresh, inbox.current()!!.id)
        assertEquals(GlassesPhotoInbox.Delivery.DUPLICATE, inbox.receive(byteArrayOf(1), fresh, System.currentTimeMillis()))
        assertEquals(GlassesPhotoInbox.Delivery.ACCEPT, inbox.receive(byteArrayOf(2), fresh, System.currentTimeMillis()))
    }

    @Test fun aFailedTransferRemainsRecoverableWithoutANewShutter() {
        val inbox = GlassesPhotoInbox()
        inbox.begin(inbox.epoch())
        val waiting = inbox.current()!!
        try { inbox.begin(inbox.epoch()); fail("Retry must only receive the pending photo") }
        catch (_: IllegalStateException) { }
        assertEquals(GlassesPhotoInbox.Delivery.ACCEPT, inbox.receive(byteArrayOf(5), waiting.id, System.currentTimeMillis()))
        assertNull(inbox.current())
    }

    @Test fun processRestartDoesNotRestoreADeadTransferAsAnActiveJob() {
        var saved: String? = null
        val before = GlassesPhotoInbox(persist = { saved = it })
        before.begin(before.epoch(), "before-restart")
        val restored = GlassesPhotoInbox(saved)
        assertNull(restored.current())
        restored.begin(restored.epoch(), "after-restart")
        assertEquals(GlassesPhotoInbox.Delivery.ACCEPT, restored.receive(byteArrayOf(7), restored.current()!!.id, System.currentTimeMillis()))
    }

    @Test fun dataAlreadyArrivingBeforeTheShutterCannotBeClaimedByIt() {
        val inbox = GlassesPhotoInbox()
        val arrivingFor = inbox.current()?.id // Callback before the new request.
        inbox.begin(inbox.epoch())
        val current = inbox.current()!!.id
        assertEquals(GlassesPhotoInbox.Delivery.UNSOLICITED, inbox.receive(byteArrayOf(9), arrivingFor, System.currentTimeMillis()))
        assertEquals(current, inbox.current()!!.id)
        assertEquals(GlassesPhotoInbox.Delivery.ACCEPT, inbox.receive(byteArrayOf(10), current, System.currentTimeMillis()))
    }

    @Test fun cancellationInvalidatesAShutterThatHasNotRunOnTheWorkerYet() {
        val inbox = GlassesPhotoInbox()
        val queued = inbox.epoch()
        inbox.abandon()
        try { inbox.begin(queued); fail("Cancelled queued request must not take a photo") }
        catch (_: CancellationException) { }
        assertNull(inbox.current())
    }

    @Test fun fingerprintsAreBoundedAndContainNoPhotos() {
        var saved = ""
        val inbox = GlassesPhotoInbox(persist = { saved = it })
        repeat(70) { inbox.receive(byteArrayOf(it.toByte()), null, System.currentTimeMillis()) }
        assertEquals(66, saved.lines().size) // Two header lines, 64 hashes.
        assertTrue(saved.length < 5_000)
        val restored = GlassesPhotoInbox(saved)
        assertEquals(GlassesPhotoInbox.Delivery.DUPLICATE, restored.receive(byteArrayOf(69), null, System.currentTimeMillis()))
    }

    @Test fun storageFailureBeforeTheShutterDoesNotInventAnOutstandingPhoto() {
        val inbox = GlassesPhotoInbox(persist = { throw IllegalStateException("storage unavailable") })
        try { inbox.begin(inbox.epoch()); fail("Must stop before taking a photo") }
        catch (error: CaptureFailure) { assertEquals("photo_history_unavailable", error.code) }
        assertNull(inbox.current())
    }
    @Test fun aLateCancelFromAnOldRouteCannotDiscardANewRoutesPhoto() {
        val inbox = GlassesPhotoInbox()
        inbox.begin(inbox.epoch(), "old")
        inbox.receive(byteArrayOf(1), inbox.current()!!.id, System.currentTimeMillis())
        inbox.begin(inbox.epoch(), "new")
        val fresh = inbox.current()!!
        val epoch = inbox.epoch()
        inbox.abandon("old")
        assertEquals(epoch, inbox.epoch())
        assertEquals("new", inbox.current()!!.owner)
        assertEquals(GlassesPhotoInbox.Delivery.ACCEPT, inbox.receive(byteArrayOf(2), fresh.id, System.currentTimeMillis()))
    }

    @Test fun cancellingAClosedRouteReleasesItsOwnUnresolvedPhoto() {
        val inbox = GlassesPhotoInbox()
        inbox.begin(inbox.epoch(), "closed")
        inbox.abandon("closed")
        assertNull(inbox.current())
    }
    @Test fun legacyPendingIdFourCannotForceRecoveryAfterTheAppRestarts() {
        var saved = ""
        val before = GlassesPhotoInbox(persist = { saved = it })
        before.receive(byteArrayOf(3), null, System.currentTimeMillis())
        val legacy = "v1\n4\n4\n" + saved.lines().drop(2).joinToString("\n")
        val restored = GlassesPhotoInbox(legacy, persist = { saved = it })
        assertNull(restored.current())
        assertTrue(saved.startsWith("v2\n4"))
        restored.begin(restored.epoch(), "new")
        assertEquals(5, restored.current()!!.id.toInt())
        assertEquals(GlassesPhotoInbox.Delivery.DUPLICATE, restored.receive(byteArrayOf(3), restored.current()!!.id, System.currentTimeMillis()))
        assertTrue(saved.startsWith("v2\n"))
    }

    @Test fun aNewRouteCanReplaceAnOldRequestEvenBeforeItsLateCancelArrives() {
        val inbox = GlassesPhotoInbox()
        val oldEpoch = inbox.epoch()
        inbox.begin(oldEpoch, "old")
        inbox.begin(inbox.epoch(), "new")
        val fresh = inbox.current()!!.id
        inbox.abandon("old")
        assertEquals(fresh, inbox.current()!!.id)
        try { inbox.begin(oldEpoch, "old"); fail("Retired commands must not replace the new request") }
        catch (_: CancellationException) { }
    }
}
