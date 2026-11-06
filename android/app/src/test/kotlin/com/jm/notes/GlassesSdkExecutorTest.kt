package com.jm.notes

import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors

class GlassesSdkExecutorTest {
    @Test(timeout = 5_000) fun cancelledQueuedWorkNeverStartsTheCameraLater() = runBlocking {
        val sdk = sdk()
        val gate = latch()
        val entered = java.util.concurrent.atomic.AtomicBoolean(false)
        val first = launch { sdk.call("first") { entered.set(true); gate.await() } }
        withTimeout(1_000) { while (!entered.get()) delay(1) }
        var ran = false
        val queued = launch { sdk.call("cancelled shutter") { ran = true } }
        delay(10)
        queued.cancelAndJoin()
        gate.countDown()
        first.join()
        withTimeout(1_000) { while (!sdk.available) delay(1) }
        assertFalse(ran)
    }

    @Test(timeout = 5_000) fun aSessionCreatedAfterCancellationIsStillStopped() = runBlocking {
        val sdk = sdk()
        val gate = latch()
        val entered = java.util.concurrent.atomic.AtomicBoolean(false)
        val closed = java.util.concurrent.atomic.AtomicBoolean(false)
        val request = launch {
            sdk.call("create", onDiscard = { _: String -> closed.set(true) }) {
                entered.set(true); gate.await(); "late-session"
            }
        }
        withTimeout(1_000) { while (!entered.get()) delay(1) }
        request.cancelAndJoin()
        gate.countDown()
        withTimeout(1_000) { while (!sdk.available) delay(1) }
        assertTrue(closed.get())
    }
    private val workers = mutableListOf<java.util.concurrent.ExecutorService>()
    private val blocked = mutableListOf<CountDownLatch>()
    private fun sdk(): GlassesSdkExecutor {
        val worker = Executors.newSingleThreadExecutor { Thread(it, "test-glasses-sdk").apply { isDaemon = true } }
        workers.add(worker)
        return GlassesSdkExecutor(worker)
    }
    private fun latch() = CountDownLatch(1).also { blocked.add(it) }
    @After fun close() { blocked.forEach { it.countDown() }; workers.forEach { it.shutdownNow() } }

    @Test(timeout = 5_000) fun aBlockedSdkCallCannotBlockTheCallingThreadOrItsTimeout() = runBlocking {
        val sdk = sdk()
        val gate = latch()
        val caller = Thread.currentThread().id
        var worker = caller
        var ticked = false
        val tick = launch { delay(5); ticked = true }
        var failure: CaptureFailure? = null
        try { sdk.call("read camera", timeoutMs = 50) { worker = Thread.currentThread().id; gate.await() } }
        catch (error: CaptureFailure) { failure = error }
        tick.join()
        assertTrue(ticked)
        assertNotEquals(caller, worker)
        assertEquals("sdk_connection_busy", failure?.code)
        assertFalse(sdk.available)
        gate.countDown()
        withTimeout(1_000) { while (!sdk.available) delay(1) }
    }

    @Test(timeout = 5_000) fun teardownStaysQueuedUntilTheOriginalChannelCallFinishes() = runBlocking {
        val sdk = sdk()
        val gate = latch()
        try { sdk.call("blocked", timeoutMs = 30) { gate.await() } } catch (_: CaptureFailure) {}
        var closed = false
        assertFalse(sdk.cleanup(timeoutMs = 30) { closed = true })
        assertFalse(sdk.available)
        var rejected = false
        try { sdk.call("new session") { fail("Must not start while old cleanup is pending") } }
        catch (error: CaptureFailure) { rejected = error.code == "sdk_connection_busy" }
        assertTrue(rejected)
        assertFalse(closed)
        gate.countDown()
        withTimeout(1_000) { while (!sdk.available) delay(1) }
        assertTrue(closed)
        assertEquals(7, sdk.call("new session") { 7 })
    }

    @Test(timeout = 5_000) fun cancellingARequestDoesNotWaitForANativeMonitor() = runBlocking {
        val sdk = sdk()
        val gate = latch()
        val started = java.util.concurrent.atomic.AtomicBoolean(false)
        val request = launch { sdk.call("blocked") { started.set(true); gate.await() } }
        withTimeout(1_000) { while (!started.get()) delay(1) }
        withTimeout(500) { request.cancelAndJoin() }
        assertFalse(sdk.available)
        gate.countDown()
        withTimeout(1_000) { while (!sdk.available) delay(1) }
    }
    @Test(timeout = 5_000) fun aSecondSessionWaitsForActualParentShutdown() = runBlocking {
        val sdk = sdk()
        val stopped = latch()
        assertFalse(sdk.cleanup(timeoutMs = 20) { stopped.await() })
        var opened = false
        val next = async {
            sdk.awaitAvailable(timeoutMs = 1_000)
            sdk.call("new session") { opened = true }
        }
        delay(20)
        assertFalse(opened)
        stopped.countDown()
        withTimeout(1_000) { next.await() }
        assertTrue(opened)
    }

    @Test(timeout = 5_000) fun aStuckShutdownGetsBoundedFeedbackAndKeepsOwnership() = runBlocking {
        val sdk = sdk()
        val stopped = latch()
        sdk.cleanup(timeoutMs = 10) { stopped.await() }
        try { sdk.awaitAvailable(timeoutMs = 30); fail("Must report the stuck session") }
        catch (error: CaptureFailure) { assertEquals("sdk_connection_busy", error.code) }
        assertFalse(sdk.available)
    }
}
