package com.smartshopdisplay.smart_shop_display.storage

import android.os.SystemClock
import java.util.UUID

/**
 * In-memory leases that prevent an asset from being deleted while a reader is using it.
 *
 * Expiration is lazy: every public operation first removes leases whose fixed lifetime
 * has elapsed. A lease is never renewed by lookup or by any other operation.
 */
class MediaReadLeaseRegistry(
    private val monotonicNowMillis: () -> Long = { SystemClock.elapsedRealtime() },
) {
    sealed class OpenResult {
        data class Opened(val readHandle: String) : OpenResult()
        object AtCapacity : OpenResult()
    }

    private data class LeaseRecord(
        val ownerId: String,
        val assetId: String,
        val expiresAtElapsedMillis: Long,
    )

    private val leasesByHandle = mutableMapOf<String, LeaseRecord>()

    /**
     * Opens a lease for this owner/asset pair, or returns [OpenResult.AtCapacity]
     * when all 64 lease slots are occupied.
     *
     * The returned UUID is opaque and contains no owner, asset, or filesystem data.
     */
    @Synchronized
    fun open(ownerId: String, assetId: String): OpenResult {
        require(ownerId.isNotBlank()) { "ownerId must not be blank" }
        require(assetId.isNotBlank()) { "assetId must not be blank" }

        pruneExpiredLeases()
        if (leasesByHandle.size >= MAX_OPEN_LEASES) {
            return OpenResult.AtCapacity
        }

        val handle = UUID.randomUUID().toString()
        val now = monotonicNowMillis()
        leasesByHandle[handle] = LeaseRecord(
            ownerId = ownerId,
            assetId = assetId,
            expiresAtElapsedMillis = now + LEASE_DURATION_MILLIS,
        )
        return OpenResult.Opened(handle)
    }

    /**
     * Closes a lease. Unknown, already-closed, and expired handles are harmless no-ops.
     */
    @Synchronized
    fun close(readHandle: String) {
        pruneExpiredLeases()
        leasesByHandle.remove(readHandle)
    }

    /**
     * Returns whether this exact owner/asset pair currently has an unexpired lease.
     */
    @Synchronized
    fun hasActiveLease(ownerId: String, assetId: String): Boolean {
        pruneExpiredLeases()
        return leasesByHandle.values.any {
            it.ownerId == ownerId && it.assetId == assetId
        }
    }

    private fun pruneExpiredLeases() {
        val now = monotonicNowMillis()
        val iterator = leasesByHandle.entries.iterator()
        while (iterator.hasNext()) {
            if (now >= iterator.next().value.expiresAtElapsedMillis) {
                iterator.remove()
            }
        }
    }

    companion object {
        const val MAX_OPEN_LEASES = 64
        const val LEASE_DURATION_MILLIS = 15L * 60L * 1000L
    }
}
