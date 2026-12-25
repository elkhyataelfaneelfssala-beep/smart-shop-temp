package com.smartshopdisplay.smart_shop_display.storage

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import java.io.File
import java.security.MessageDigest
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MediaOrphanBlobCleanerTest {
    @get:Rule val temporary = TemporaryFolder()
    private lateinit var database: MediaCacheDatabase
    private lateinit var repository: MediaMetadataRepository
    private lateinit var root: File

    private val now = 1_800_000_000_000L
    private val minimumAge = 24L * 60L * 60L * 1000L
    private val payload = byteArrayOf(21, 22, 23, 24)
    private val digest = MessageDigest.getInstance("SHA-256").digest(payload)
        .joinToString("") { "%02x".format(it) }

    @Before fun setUp() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        context.deleteDatabase(MediaCacheDatabase.DATABASE_NAME)
        database = MediaCacheDatabase(context)
        repository = MediaMetadataRepository(database)
        root = temporary.newFolder("orphan-blob-root")
    }

    @After fun tearDown() {
        database.close()
    }

    private fun blob(owner: String, name: String, modifiedAt: Long): File {
        val file = File(
            root,
            "media-cache/v1/owners/$owner/blobs/${name.take(2)}/$name.bin"
        )
        file.parentFile!!.mkdirs()
        file.writeBytes(payload)
        assertTrue(file.setLastModified(modifiedAt))
        return file
    }

    private fun registerBlob(owner: String, file: File) {
        repository.registerOwner(owner, "2026-12-25T00:00:00Z")
        val relative = file.relativeTo(root).invariantSeparatorsPath
        val session = "session_registered"
        repository.createWriteSession(
            owner, session, "asset_registered",
            "media-cache/v1/owners/$owner/staging/$session.part",
            "2026-12-25T00:00:00Z", digest, payload.size.toLong()
        )
        repository.updateWriteSession(
            owner, session, "VERIFYING", payload.size.toLong(),
            "2026-12-25T00:00:01Z"
        )
        repository.commitAsset(
            owner, session,
            BlobMetadata(
                digest, payload.size.toLong(), relative,
                "2026-12-25T00:00:02Z", "2026-12-25T00:00:03Z"
            ),
            AssetMetadata(
                "asset_registered", digest, "image/png", "png", payload.size.toLong(),
                createdAt = "2026-12-25T00:00:02Z",
                verifiedAt = "2026-12-25T00:00:03Z"
            )
        )
    }

    private fun cleaner(delete: (File) -> Boolean = { it.delete() }) =
        MediaOrphanBlobCleaner(database, root, delete)

    @Test fun deletesOldUnregisteredBlobAndReportsIt() {
        val old = blob("owner_old", "oldhash", now - minimumAge - 1L)

        val report = cleaner().clean(minimumAge, now)

        assertFalse(old.exists())
        assertEquals(1, report.deletedCount)
        assertEquals(old.relativeTo(root).invariantSeparatorsPath, report.deleted.single().relativePath)
        assertEquals(0, report.retainedForAgeCount)
        assertTrue(report.failures.isEmpty())
    }

    @Test fun retainsRecentUnregisteredBlob() {
        val recent = blob("owner_recent", "recent", now - minimumAge + 1L)

        val report = cleaner().clean(minimumAge, now)

        assertTrue(recent.exists())
        assertEquals(0, report.deletedCount)
        assertEquals(1, report.retainedForAgeCount)
        assertEquals(recent.relativeTo(root).invariantSeparatorsPath,
            report.retainedForAge.single().relativePath)
    }

    @Test fun preservesRegisteredBlobRegardlessOfAge() {
        val registered = blob("owner_registered", digest, now - minimumAge * 10L)
        registerBlob("owner_registered", registered)

        val report = cleaner().clean(minimumAge, now)

        assertTrue(registered.exists())
        assertEquals(0, report.deletedCount)
        assertEquals(0, report.retainedForAgeCount)
        assertEquals(1, report.registeredPreserved)
        assertTrue(report.failures.isEmpty())
    }

    @Test fun repeatedCleanupIsIdempotent() {
        blob("owner_repeat", "repeat", now - minimumAge - 1L)

        val first = cleaner().clean(minimumAge, now)
        val second = cleaner().clean(minimumAge, now)

        assertEquals(1, first.deletedCount)
        assertEquals(0, second.deletedCount)
        assertEquals(0, second.retainedForAgeCount)
        assertEquals(0, second.failedCount)
    }

    @Test fun oneDeletionFailureDoesNotStopOtherCandidates() {
        val failed = blob("owner_a_fail", "fail", now - minimumAge - 1L)
        val succeeds = blob("owner_b_ok", "okay", now - minimumAge - 1L)

        val report = cleaner { file ->
            if (file == failed) false else file.delete()
        }.clean(minimumAge, now)

        assertTrue(failed.exists())
        assertFalse(succeeds.exists())
        assertEquals(1, report.deletedCount)
        assertEquals(1, report.failedCount)
        assertEquals(failed.relativeTo(root).invariantSeparatorsPath,
            report.failures.single().relativePath)
    }

    @Test fun futureDatedBlobIsRetainedAsRecent() {
        val future = blob("owner_future", "future", now + 60_000L)

        val report = cleaner().clean(minimumAge, now)

        assertTrue(future.exists())
        assertEquals(0, report.deletedCount)
        assertEquals(1, report.retainedForAgeCount)
        assertTrue(report.retainedForAge.single().ageMillis < 0L)
    }
}
