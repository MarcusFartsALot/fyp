package com.jm.notes

import com.meta.wearable.dat.core.types.PermissionError
import com.meta.wearable.dat.core.types.PermissionStatus
import com.meta.wearable.dat.core.types.LinkState
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import org.junit.Assert.*
import org.junit.Test

class GlassesCameraPermissionTest {
    @Test fun aPermissionRequestThatNeverRepliesReleasesItsOwnCoroutine() = runBlocking {
        val result = checkGlassesPermissionRequest(timeoutMs = 10) { kotlinx.coroutines.awaitCancellation() }
        assertNull(result.first)
        assertEquals(PermissionError.REQUEST_TIMEOUT, result.second)
    }
    @Test fun boundedPermissionRequestPreservesAnActualGrantOrDenial() = runBlocking {
        for (status in listOf(PermissionStatus.Granted, PermissionStatus.Denied)) {
            assertEquals(Pair(status, null), checkGlassesPermissionRequest { Pair(status, null) })
        }
    }
    @Test fun aHealthyConnectionDoesNotResetTheSdk() = runBlocking {
        GlassesConnectionRecovery().awaitLink(wait = {}, reset = { fail("Healthy SDK must not be reset") })
    }
    @Test fun aDisconnectedSdkGetsOneRecoveryAcrossRepeatedRoutes() = runBlocking {
        val recovery = GlassesConnectionRecovery()
        var resets = 0
        recovery.awaitLink(warmupMs = 10, recoveryMs = 20,
            wait = { if (resets == 0) kotlinx.coroutines.awaitCancellation() }, reset = { resets++ })
        assertEquals(1, resets)
        assertFalse(recovery.resetOnce { resets++ })
        assertEquals(1, resets)
    }
    @Test fun anUnrecoverableLinkReturnsAnErrorInsteadOfResettingForever() = runBlocking {
        val recovery = GlassesConnectionRecovery()
        var resets = 0
        repeat(2) {
            try {
                recovery.awaitLink(warmupMs = 10, recoveryMs = 10,
                    wait = { kotlinx.coroutines.awaitCancellation() }, reset = { resets++ })
                fail("Disconnected SDK cannot become ready")
            } catch (failure: CaptureFailure) { assertEquals("dat_connection_unavailable", failure.code) }
        }
        assertEquals(1, resets)
    }
    @Test fun transientBluetoothWarmupIsRetriedBeforeAnErrorIsShown() = runBlocking {
        var calls = 0
        val waits = mutableListOf<Long>()
        val result = awaitGlassesCameraPermission(
            check = { calls++; if (calls < 3) Pair(null, PermissionError.NO_DEVICE_WITH_CONNECTION) else Pair(PermissionStatus.Granted, null) },
            pause = { waits.add(it) },
        )
        assertSame(PermissionStatus.Granted, result)
        assertEquals(3, calls)
        assertEquals(listOf(300L, 600L), waits)
    }

    @Test fun anActualDenialIsReturnedWithoutRetryOrAssumingAccess() = runBlocking {
        var calls = 0
        val result = awaitGlassesCameraPermission(
            check = { calls++; Pair(PermissionStatus.Denied, null) },
            pause = { fail("Do not retry an authoritative denial") },
        )
        assertSame(PermissionStatus.Denied, result)
        assertEquals(1, calls)
    }

    @Test fun aPersistentConnectionFailureStopsAfterFourChecks() = runBlocking {
        var calls = 0
        var failure: CaptureFailure? = null
        try {
            awaitGlassesCameraPermission(check = { calls++; Pair(null, PermissionError.CONNECTION_ERROR) }, pause = {})
        } catch (error: CaptureFailure) { failure = error }
        assertEquals(4, calls)
        assertEquals("dat_connection_unavailable", failure?.code)
    }

    @Test fun aMissingMetaAppDoesNotEnterAConnectionRetryLoop() = runBlocking {
        var calls = 0
        var failure: CaptureFailure? = null
        try {
            awaitGlassesCameraPermission(check = { calls++; Pair(null, PermissionError.META_AI_NOT_INSTALLED) }, pause = { fail("No retry") })
        } catch (error: CaptureFailure) { failure = error }
        assertEquals(1, calls)
        assertEquals("meta_ai_unavailable", failure?.code)
    }
    @Test fun android12RequiresDiscoveryAsWellAsConnection() {
        assertEquals(setOf("android.permission.BLUETOOTH_CONNECT", "android.permission.BLUETOOTH_SCAN"),
            missingGlassesBluetoothPermissions(31) { false }.toSet())
    }

    @Test fun aPreviouslyGrantedConnectPermissionStillRequestsMissingScan() {
        assertEquals(listOf("android.permission.BLUETOOTH_SCAN"),
            missingGlassesBluetoothPermissions(35) { it == "android.permission.BLUETOOTH_CONNECT" })
        assertTrue(missingGlassesBluetoothPermissions(35) { true }.isEmpty())
    }

    @Test fun olderAndroidDoesNotRequestAndroid12Permissions() {
        assertTrue(missingGlassesBluetoothPermissions(30) { false }.isEmpty())
    }

    @Test fun discoveryWaitsForMetadataToBecomeConnected() = runBlocking {
        val link = MutableStateFlow(LinkState.CONNECTING)
        val discovered = MutableStateFlow<List<Flow<LinkState>>>(emptyList())
        val ready = async(start = CoroutineStart.UNDISPATCHED) { awaitGlassesLink(discovered) }
        discovered.value = listOf(link)
        yield()
        assertFalse(ready.isCompleted)
        link.value = LinkState.CONNECTED
        withTimeout(1_000) { ready.await() }
    }

    @Test fun aRemovedDeviceCannotCompleteTheNextConnection() = runBlocking {
        val old = MutableStateFlow(LinkState.DISCONNECTED)
        val current = MutableStateFlow(LinkState.CONNECTING)
        val discovered = MutableStateFlow<List<Flow<LinkState>>>(listOf(old))
        val ready = async(start = CoroutineStart.UNDISPATCHED) { awaitGlassesLink(discovered) }
        discovered.value = listOf(current)
        old.value = LinkState.CONNECTED
        repeat(5) { yield() }
        assertFalse(ready.isCompleted)
        current.value = LinkState.CONNECTED
        withTimeout(1_000) { ready.await() }
    }

}
