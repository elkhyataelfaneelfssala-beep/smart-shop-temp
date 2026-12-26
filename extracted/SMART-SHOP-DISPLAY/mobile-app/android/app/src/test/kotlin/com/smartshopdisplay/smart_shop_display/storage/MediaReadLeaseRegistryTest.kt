package com.smartshopdisplay.smart_shop_display.storage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaReadLeaseRegistryTest {
    private class FakeMonotonicClock(var nowMillis: Long = 0L) {
        fun advanceBy(millis: Long) {
            require(millis >= 0L)
            nowMillis += millis
        }

        fun read(): Long = nowMillis
    }

    private fun registry(clock: FakeMonotonicClock) =
        MediaReadLeaseRegistry(monotonicNowMillis = clock::read)

    private fun opened(registry: MediaReadLeaseRegistry, owner: String, asset: String): String =
        (registry.open(owner, asset) as MediaReadLeaseRegistry.OpenResult.Opened).readHandle

    @Test
    fun opensExactly64LeasesAndRejectsThe65th() {
        val clock = FakeMonotonicClock()
        val registry = registry(clock)

        repeat(MediaReadLeaseRegistry.MAX_OPEN_LEASES) { index ->
            assertTrue(registry.open("owner-$index", "asset-$index")
                is MediaReadLeaseRegistry.OpenResult.Opened)
        }

        assertEquals(
            MediaReadLeaseRegistry.OpenResult.AtCapacity,
            registry.open("owner-overflow", "asset-overflow"),
        )
    }

    @Test
    fun closingLeaseImmediatelyFreesOneCapacitySlot() {
        val clock = FakeMonotonicClock()
        val registry = registry(clock)
        val handles = (0 until MediaReadLeaseRegistry.MAX_OPEN_LEASES)
            .map { index -> opened(registry, "owner-$index", "asset-$index") }

        registry.close(handles.first())

        assertTrue(registry.open("new-owner", "new-asset")
            is MediaReadLeaseRegistry.OpenResult.Opened)
    }

    @Test
    fun expiredLeaseIsPrunedLazilyAndFreesCapacitySlot() {
        val clock = FakeMonotonicClock()
        val registry = registry(clock)
        repeat(MediaReadLeaseRegistry.MAX_OPEN_LEASES) { index ->
            opened(registry, "owner-$index", "asset-$index")
        }

        clock.advanceBy(MediaReadLeaseRegistry.LEASE_DURATION_MILLIS)

        assertTrue(registry.open("replacement-owner", "replacement-asset")
            is MediaReadLeaseRegistry.OpenResult.Opened)
    }

    @Test
    fun leaseIsNotRenewedByActiveLeaseChecks() {
        val clock = FakeMonotonicClock()
        val registry = registry(clock)
        val handle = opened(registry, "owner-a", "asset-a")

        clock.advanceBy(MediaReadLeaseRegistry.LEASE_DURATION_MILLIS - 1L)
        assertTrue(registry.hasActiveLease("owner-a", "asset-a"))

        // The lookup above must not extend the original fixed deadline.
        clock.advanceBy(1L)
        assertFalse(registry.hasActiveLease("owner-a", "asset-a"))
        registry.close(handle)
        assertFalse(registry.hasActiveLease("owner-a", "asset-a"))
    }

    @Test
    fun closingSameUnknownOrExpiredHandleIsHarmless() {
        val clock = FakeMonotonicClock()
        val registry = registry(clock)
        val handle = opened(registry, "owner-a", "asset-a")

        registry.close(handle)
        registry.close(handle)
        registry.close("unknown-random-handle")

        val expiredHandle = opened(registry, "owner-b", "asset-b")
        clock.advanceBy(MediaReadLeaseRegistry.LEASE_DURATION_MILLIS)
        registry.close(expiredHandle)
        registry.close(expiredHandle)

        assertFalse(registry.hasActiveLease("owner-a", "asset-a"))
        assertFalse(registry.hasActiveLease("owner-b", "asset-b"))
    }

    @Test
    fun activeLeaseCheckIsScopedToExactOwnerAndAssetPair() {
        val clock = FakeMonotonicClock()
        val registry = registry(clock)
        opened(registry, "owner-a", "asset-a")
        opened(registry, "owner-a", "asset-b")
        opened(registry, "owner-b", "asset-a")

        assertTrue(registry.hasActiveLease("owner-a", "asset-a"))
        assertTrue(registry.hasActiveLease("owner-a", "asset-b"))
        assertTrue(registry.hasActiveLease("owner-b", "asset-a"))
        assertFalse(registry.hasActiveLease("owner-b", "asset-b"))
        assertFalse(registry.hasActiveLease("owner-c", "asset-a"))
    }

    @Test
    fun generatedHandleIsOpaqueAndDoesNotContainOwnerAssetOrPath() {
        val clock = FakeMonotonicClock()
        val registry = registry(clock)
        val owner = "private-owner-marker"
        val asset = "private-asset-marker"
        val path = "/data/user/0/private/app/media-cache/private-file.jpg"

        val handle = opened(registry, owner, asset)

        assertNotEquals(owner, handle)
        assertNotEquals(asset, handle)
        assertFalse(handle.contains(owner))
        assertFalse(handle.contains(asset))
        assertFalse(handle.contains(path))
        assertTrue(handle.matches(
            Regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$")
        ))
    }
}
