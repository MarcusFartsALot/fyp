package com.jm.notes

import java.security.MessageDigest
import java.util.concurrent.CancellationException

/** DAT Photo is an inbox, not a response to the most recent shutter call.
 * Keep at most one active route request and durable image fingerprints.
 * Abandoned requests are not restorable jobs and must never gate a new shutter. */
internal class GlassesPhotoInbox(initial: String? = null, private val persist: (String) -> Unit = {}) {
    data class Pending(val id: Long, val owner: String? = null, val issuedAtMillis: Long)
    enum class Delivery { ACCEPT, DUPLICATE, UNSOLICITED, STALE, UNVERIFIED }
    private val seen = LinkedHashSet<String>()
    private var sequence = 0L
    private var generation = 0L
    private var pending: Pending? = null

    init {
        if (initial != null) {
            val lines = initial.lines()
            require(lines.size >= 2 && lines[0] in setOf("v1", "v2"))
            sequence = lines[1].toLong()
            // Live SDK ownership cannot survive an app process/route. Migrate
            // v1 by ignoring its stale pending ID, preserving only known hashes.
            val historyStart = if (lines[0] == "v1") 3 else 2
            lines.drop(historyStart).filter { it.isNotEmpty() }.forEach {
                require(it.matches(Regex("[a-f0-9]{64}")))
                seen.add(it)
            }
            require(seen.size <= 64)
            if (lines[0] == "v1") save() // Drop the legacy gate on load, retaining history.
        }
    }

    @Synchronized fun epoch(): Long = generation
    @Synchronized fun current(): Pending? = pending

    @Synchronized fun begin(epoch: Long, owner: String? = null): Pending {
        if (epoch != generation) throw CancellationException("Capture was cancelled")
        check(pending == null || pending?.owner != owner) { "Retry the active photo instead of taking another" }
        if (pending != null) generation++ // Retire a closed route's queued commands.
        val request = Pending(++sequence, owner = owner, issuedAtMillis = System.currentTimeMillis())
        pending = request
        try { save() }
        catch (error: Exception) {
            // No SDK shutter has been issued if persistence fails here.
            pending = null
            throw error
        }
        return request
    }

    @Synchronized fun abandon(owner: String? = null) {
        if (owner != null && pending?.owner != owner) return
        generation++ // Also invalidates a shutter queued before cancellation.
        pending = null
        // v2 persists only fingerprints, never an active job. Cancelling cannot
        // leave a durable prerequisite that blocks all future photographs.
    }

    fun receive(bytes: ByteArray, arrivingFor: Long?, capturedAtMillis: Long?): Delivery {
        val fingerprint = MessageDigest.getInstance("SHA-256").digest(bytes)
            .joinToString("") { "%02x".format(it.toInt() and 0xff) }
        return synchronized(this) {
            if (!seen.add(fingerprint)) return@synchronized Delivery.DUPLICATE
            while (seen.size > 64) seen.remove(seen.first())
            val request = pending
            val result = if (request == null || arrivingFor != request.id) Delivery.UNSOLICITED
                else if (capturedAtMillis == null) Delivery.UNVERIFIED
                else if (capturedAtMillis < request.issuedAtMillis || capturedAtMillis > System.currentTimeMillis() + 2_000) Delivery.STALE
                else {
                    pending = null
                    Delivery.ACCEPT
                }
            save()
            result
        }
    }

    private fun save() {
        try { persist((listOf("v2", sequence.toString()) + seen).joinToString("\n")) }
        catch (error: Exception) {
            throw CaptureFailure("photo_history_unavailable", "Could not prepare photo recovery\nCheck free space on your phone and try again")
                .also { it.initCause(error) }
        }
    }
}
