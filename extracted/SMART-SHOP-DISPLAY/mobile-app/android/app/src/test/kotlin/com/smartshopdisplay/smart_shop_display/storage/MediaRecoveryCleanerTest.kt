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
class MediaRecoveryCleanerTest {
    @get:Rule val temporary = TemporaryFolder()
    private lateinit var database: MediaCacheDatabase
    private lateinit var repository: MediaMetadataRepository
    private lateinit var root: File
    private lateinit var cleaner: MediaRecoveryCleaner

    private val payload = byteArrayOf(7, 8, 9, 10)
    private val digest = MessageDigest.getInstance("SHA-256").digest(payload)
        .joinToString("") { "%02x".format(it) }

    @Before fun setUp() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        context.deleteDatabase(MediaCacheDatabase.DATABASE_NAME)
        database = MediaCacheDatabase(context)
        repository = MediaMetadataRepository(database)
        root = temporary.newFolder("recovery-root")
        cleaner = MediaRecoveryCleaner(database, root)
    }

    @After fun tearDown() {
        database.close()
    }

    private fun staging(owner: String, session: String): File {
        val file = File(
            root,
            "media-cache/v1/owners/$owner/staging/$session.part"
        )
        file.parentFile!!.mkdirs()
        file.writeBytes(payload)
        return file
    }

    private fun createSession(owner: String, session: String, terminalState: String? = null) {
        repository.registerOwner(owner, "2026-12-25T00:00:00Z")
        repository.createWriteSession(
            owner, session, "asset_$session",
            "media-cache/v1/owners/$owner/staging/$session.part",
            "2026-12-25T00:00:00Z", digest, payload.size.toLong()
        )
        if (terminalState != null) {
            repository.updateWriteSession(
                owner, session, "VERIFYING", payload.size.toLong(),
                "2026-12-25T00:00:01Z"
            )
            repository.updateWriteSession(
                owner, session, terminalState, payload.size.toLong(),
                "2026-12-25T00:00:02Z"
            )
        }
    }

    private fun createCommittedSession(owner: String, session: String): File {
        repository.registerOwner(owner, "2026-12-25T00:00:00Z")
        repository.createWriteSession(
            owner, session, "asset_$session",
            "media-cache/v1/owners/$owner/staging/$session.part",
            "2026-12-25T00:00:00Z", digest, payload.size.toLong()
        )
        repository.updateWriteSession(
            owner, session, "VERIFYING", payload.size.toLong(),
            "2026-12-25T00:00:01Z"
        )
        val blobRelative = "media-cache/v1/owners/$owner/blobs/${digest.take(2)}/$digest.png"
        val blob = File(root, blobRelative)
        blob.parentFile!!.mkdirs()
        blob.writeBytes(payload)
        repository.commitAsset(
            owner, session,
            BlobMetadata(digest, payload.size.toLong(), blobRelative,
                "2026-12-25T00:00:02Z", "2026-12-25T00:00:03Z"),
            AssetMetadata("asset_$session", digest, "image/png", "png",
                payload.size.toLong(), createdAt = "2026-12-25T00:00:02Z",
                verifiedAt = "2026-12-25T00:00:03Z")
        )
        return staging(owner, session)
    }

    private fun sessionCount(owner: String, session: String): Int =
        database.readableDatabase.rawQuery(
            "SELECT COUNT(*) FROM media_write_sessions WHERE owner_id = ? AND write_session_id = ?",
            arrayOf(owner, session)
        ).use { cursor ->
            assertTrue(cursor.moveToFirst())
            cursor.getInt(0)
        }

    @Test fun deletesIncompleteStagingThenRowsAndIsIdempotent() {
        val states = listOf("OPEN", "VERIFYING", "ABORTED", "FAILED")
        states.forEachIndexed { index, state ->
            val owner = "owner_$state"
            val session = "session_$state"
            createSession(owner, session, if (state == "OPEN") null else state)
            staging(owner, session)
        }

        val first = cleaner.clean()
        assertEquals(4, first.incompleteStagingFilesDeleted)
        assertEquals(4, first.incompleteSessionRowsDeleted)
        assertEquals(0, first.incompleteSessionRowsRetained)
        assertTrue(first.failures.isEmpty())
        states.forEach { state ->
            assertFalse(stagingPath("owner_$state", "session_$state").exists())
            assertEquals(0, sessionCount("owner_$state", "session_$state"))
        }

        val second = cleaner.clean()
        assertEquals(0, second.incompleteStagingFilesDeleted)
        assertEquals(0, second.incompleteSessionRowsDeleted)
        assertEquals(0, second.committedStagingFilesDeleted)
        assertTrue(second.failures.isEmpty())
    }

    @Test fun deletesCommittedStagingButRetainsCommittedSessionRowAndBlob() {
        val stagingFile = createCommittedSession("owner_committed", "session_committed")
        val blob = File(
            root,
            "media-cache/v1/owners/owner_committed/blobs/${digest.take(2)}/$digest.png"
        )
        assertTrue(stagingFile.exists())
        assertTrue(blob.exists())

        val report = cleaner.clean()

        assertEquals(1, report.committedStagingFilesDeleted)
        assertEquals(0, report.incompleteSessionRowsDeleted)
        assertFalse(stagingFile.exists())
        assertTrue(blob.exists())
        assertEquals(1, sessionCount("owner_committed", "session_committed"))
    }

    @Test fun oneFileDeletionFailureDoesNotStopOtherSessionsOrDeleteFailedRows() {
        createSession("owner_fail", "session_fail")
        createSession("owner_ok", "session_ok")
        val failedFile = staging("owner_fail", "session_fail")
        val successfulFile = staging("owner_ok", "session_ok")

        val faultInjectingCleaner = MediaRecoveryCleaner(database, root) { file ->
            if (file == failedFile) false else file.delete()
        }

        val report = faultInjectingCleaner.clean()

        assertEquals(1, report.incompleteStagingFilesDeleted)
        assertEquals(1, report.incompleteSessionRowsDeleted)
        assertEquals(1, report.incompleteSessionRowsRetained)
        assertEquals(1, report.failedCount)
        assertEquals("session_fail", report.failures.single().writeSessionId)
        assertTrue(failedFile.exists())
        assertFalse(successfulFile.exists())
        assertEquals(1, sessionCount("owner_fail", "session_fail"))
        assertEquals(0, sessionCount("owner_ok", "session_ok"))
    }

    @Test fun doesNotTouchPublishedOrphanBlobsOrRegisteredAssets() {
        createSession("owner_incomplete", "session_incomplete")
        staging("owner_incomplete", "session_incomplete")
        val committedStaging = createCommittedSession("owner_assets", "session_assets")

        val orphan = File(
            root,
            "media-cache/v1/owners/owner_orphan/blobs/ff/not-registered.bin"
        )
        orphan.parentFile!!.mkdirs()
        orphan.writeBytes(byteArrayOf(33, 44, 55))

        val registeredBlob = File(
            root,
            "media-cache/v1/owners/owner_assets/blobs/${digest.take(2)}/$digest.png"
        )
        val registeredBlobBytes = registeredBlob.readBytes()
        val orphanBytes = orphan.readBytes()

        cleaner.clean()

        assertTrue(orphan.exists())
        assertArrayEquals(orphanBytes, orphan.readBytes())
        assertTrue(registeredBlob.exists())
        assertArrayEquals(registeredBlobBytes, registeredBlob.readBytes())
        assertFalse(committedStaging.exists())
        assertEquals(1, sessionCount("owner_assets", "session_assets"))
    }

    @Test fun absentStagingFileStillAllowsIncompleteSessionRowRemoval() {
        createSession("owner_absent", "session_absent")
        val report = cleaner.clean()
        assertEquals(0, report.incompleteStagingFilesDeleted)
        assertEquals(1, report.incompleteSessionRowsDeleted)
        assertEquals(0, report.incompleteSessionRowsRetained)
        assertEquals(0, sessionCount("owner_absent", "session_absent"))
    }

    private fun stagingPath(owner: String, session: String) =
        File(root, "media-cache/v1/owners/$owner/staging/$session.part")
}
