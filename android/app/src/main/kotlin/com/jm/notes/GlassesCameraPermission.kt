package com.jm.notes

import android.Manifest
import com.meta.wearable.dat.core.types.PermissionError
import com.meta.wearable.dat.core.types.PermissionStatus
import com.meta.wearable.dat.core.types.LinkState
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.withTimeoutOrNull

/** Meta recommends at most one reset per process: repeated resets retain old
 * connections in DAT 1.0.x. This budget survives route/Activity recreation. */
internal class GlassesConnectionRecovery {
    private val resetUsed = AtomicBoolean(false)
    suspend fun resetOnce(reset: suspend () -> Unit): Boolean {
        if (!resetUsed.compareAndSet(false, true)) return false
        reset()
        return true
    }

    suspend fun awaitLink(warmupMs: Long = 4_000, recoveryMs: Long = 8_000, wait: suspend () -> Unit, reset: suspend () -> Unit) {
        if (withTimeoutOrNull(warmupMs) { wait(); true } == true) return
        if (resetOnce(reset) && withTimeoutOrNull(recoveryMs) { wait(); true } == true) return
        throw CaptureFailure("dat_connection_unavailable",
            "Open Meta AI, unfold your glasses and put them on, then try again")
    }
}

/** Bound the suspend request itself, not just the coroutine waiting on the
 * SDK worker. Otherwise runBlocking can keep that worker occupied forever. */
internal suspend fun checkGlassesPermissionRequest(
    timeoutMs: Long = 2_500,
    check: suspend () -> Pair<PermissionStatus?, PermissionError?>,
): Pair<PermissionStatus?, PermissionError?> =
    withTimeoutOrNull(timeoutMs) { check() } ?: Pair(null, PermissionError.REQUEST_TIMEOUT)

/** Discovery can precede a usable DAT link. Observe metadata changes too;
 * the device list alone does not change when that link finishes connecting. */
@OptIn(ExperimentalCoroutinesApi::class)
internal suspend fun awaitGlassesLink(devices: Flow<List<Flow<LinkState>>>) {
    devices.flatMapLatest { links ->
        if (links.isEmpty()) flowOf(false)
        else combine(links) { states -> states.any { it == LinkState.CONNECTED } }
    }.first { it }
}

/** Nearby discovery and connection are separate Android 12+ grants. */
internal fun missingGlassesBluetoothPermissions(api: Int, granted: (String) -> Boolean): List<String> =
    if (api >= 31) listOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN).filterNot(granted)
    else emptyList()

/** A discovered device can precede the usable Bluetooth permission channel. */
internal suspend fun awaitGlassesCameraPermission(
    check: suspend () -> Pair<PermissionStatus?, PermissionError?>,
    pause: suspend (Long) -> Unit = { delay(it) },
    report: (PermissionError, Int) -> Unit = { _, _ -> },
): PermissionStatus {
    repeat(4) { attempt ->
        val (status, error) = check()
        if (status != null) return status // Granted and denied are both authoritative.
        val cause = error ?: PermissionError.INTERNAL_ERROR
        report(cause, attempt + 1)
        val retryable = cause in setOf(PermissionError.NO_DEVICE, PermissionError.NO_DEVICE_WITH_CONNECTION,
            PermissionError.CONNECTION_ERROR, PermissionError.REQUEST_IN_PROGRESS, PermissionError.REQUEST_TIMEOUT)
        if (!retryable || attempt == 3) throw glassesPermissionFailure(cause)
        pause(300L * (attempt + 1))
    }
    error("Unreachable permission state")
}

internal fun glassesPermissionFailure(error: PermissionError) = when (error) {
    PermissionError.META_AI_NOT_INSTALLED -> CaptureFailure("meta_ai_unavailable", "Install Meta AI and pair your glasses before connecting")
    PermissionError.NO_DEVICE, PermissionError.NO_DEVICE_WITH_CONNECTION, PermissionError.CONNECTION_ERROR ->
        CaptureFailure("dat_connection_unavailable", "J&M Notes could not open the glasses connection\nOpen Meta AI, reconnect the glasses and try again")
    PermissionError.REQUEST_IN_PROGRESS, PermissionError.REQUEST_TIMEOUT ->
        CaptureFailure("camera_permission_timeout", "The glasses access check did not finish\nReturn from Meta AI and try again")
    else -> CaptureFailure("camera_permission_failed", "Could not confirm glasses camera access\nTry connecting again")
}
