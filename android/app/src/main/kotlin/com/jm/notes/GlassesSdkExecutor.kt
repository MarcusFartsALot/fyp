package com.jm.notes

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** SDK stop/send can wait on native channel locks. Never run them on Android's
 * main thread, and never make a coroutine timeout wait for an uninterruptible
 * Java monitor. Queued teardown retains ownership until the SDK actually closes.
 */
internal class GlassesSdkExecutor(private val worker: ExecutorService = Executors.newSingleThreadExecutor { action ->
    Thread(action, "JMGlassesSdk").apply { isDaemon = true }
}) {
    @Volatile private var stalled: CompletableDeferred<*>? = null
    @Volatile private var closing: CompletableDeferred<*>? = null
    val available: Boolean get() = stalled?.isCompleted != false && closing?.isCompleted != false

    /** A new screen may open while asynchronous parent shutdown is finishing. */
    suspend fun awaitAvailable(timeoutMs: Long = 10_000) {
        try {
            withTimeout(timeoutMs) {
                while (!available) (closing ?: stalled)?.join()
            }
        } catch (error: TimeoutCancellationException) { throw busy() }
    }

    suspend fun <T> call(operation: String, timeoutMs: Long = 8_000, onDiscard: ((T) -> Unit)? = null, action: () -> T): T {
        if (!available) throw busy()
        val caller = currentCoroutineContext()
        val result = enqueue { caller.ensureActive(); action() }
        try {
            return withTimeout(timeoutMs) { result.await() }
        } catch (error: TimeoutCancellationException) {
            markPending(result)
            discardLateResult(result, onDiscard)
            throw CaptureFailure("sdk_connection_busy", "The camera connection did not respond\nOpen the camera again to retry")
        } catch (error: CancellationException) {
            markPending(result)
            discardLateResult(result, onDiscard)
            throw error
        } catch (error: Exception) {
            if (error is CaptureFailure) throw error
            throw CaptureFailure("sdk_operation_failed", "Could not $operation\nCheck your glasses connection and try again").also { it.initCause(error) }
        }
    }

    /** A created SDK resource must still be closed if its caller left while
     * the worker was creating it. Cleanup stays behind that same SDK command. */
    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    private fun <T> discardLateResult(result: CompletableDeferred<T>, discard: ((T) -> Unit)?) {
        if (discard == null) return
        val cleanup = enqueue { runCatching { discard(result.getCompleted()) }; Unit }
        closing = cleanup
        cleanup.invokeOnCompletion { if (closing === cleanup) closing = null }
    }

    private fun markPending(result: CompletableDeferred<*>) {
        if (result.isCompleted) return
        stalled = result
        result.invokeOnCompletion { if (stalled === result) stalled = null }
    }

    /** Always queues after in-flight commands, even if a timed-out call remains.
     * Returns promptly to the app while actual SDK teardown finishes off-thread.
     */
    suspend fun cleanup(timeoutMs: Long = 2_000, action: () -> Unit): Boolean {
        val result = enqueue(action)
        closing = result
        result.invokeOnCompletion { if (closing === result) closing = null }
        return withTimeoutOrNull(timeoutMs) { result.await(); true } ?: false
    }

    private fun <T> enqueue(action: () -> T): CompletableDeferred<T> {
        val result = CompletableDeferred<T>()
        worker.execute {
            try { result.complete(action()) }
            catch (error: OutOfMemoryError) { result.completeExceptionally(CaptureFailure("camera_memory", "The phone needs more free memory to use the glasses camera")) }
            catch (error: Exception) { result.completeExceptionally(error) }
        }
        return result
    }

    fun busy() = CaptureFailure("sdk_connection_busy", "The camera connection did not finish closing\nOpen the camera again to retry")

    companion object { val shared = GlassesSdkExecutor() }
}
