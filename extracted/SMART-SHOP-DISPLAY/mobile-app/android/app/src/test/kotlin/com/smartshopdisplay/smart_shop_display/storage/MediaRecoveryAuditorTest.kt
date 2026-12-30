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
class MediaRecoveryAuditorTest {
    @get:Rule val temporary = TemporaryFolder()
    private lateinit var database: MediaCacheDatabase
    private lateinit var repository: MediaMetadataRepository
    private lateinit var root: File
    private lateinit var auditor: MediaRecoveryAuditor

    private val bytes = byteArrayOf(1, 2, 3, 4)
    private val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { "%02x".format(it) }

    @Before fun setUp() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        context.deleteDatabase(MediaCacheDatabase.DATABASE_NAME)
        database = MediaCacheDatabase(context)
        repository = MediaMetadataRepository(database)
        root = temporary.newFolder("cache-root")
        auditor = MediaRecoveryAuditor(database, root)
    }

    @After fun tearDown() { database.close() }

    private fun owner(owner: String) {
        repository.registerOwner(owner, "2026-12-25T00:00:00Z")
    }

    private fun staging(owner: String, session: String): File {
        val relative = "media-cache/v1/owners/$owner/staging/$session.part"
        val file = File(root, relative)
        file.parentFile!!.mkdirs()
        file.writeBytes(bytes)
        return file
    }

    private fun registerCommittedAsset(owner: String, session: String, asset: String,
        relativeBlob: String, createBlobFile: Boolean) {
        owner(owner)
        val blob = File(root, relativeBlob)
        if (createBlobFile) {
            blob.parentFile!!.mkdirs()
            blob.writeBytes(bytes)
        }
        val relativeStaging = "media-cache/v1/owners/$owner/staging/$session.part"
        repository.createWriteSession(owner, session, asset, relativeStaging,
            "2026-12-25T00:00:00Z", digest, bytes.size.toLong())
        repository.updateWriteSession(owner, session, "VERIFYING", bytes.size.toLong(),
            "2026-12-25T00:00:01Z")
        repository.commitAsset(owner, session,
            BlobMetadata(digest, bytes.size.toLong(), relativeBlob,
                "2026-12-25T00:00:02Z", "2026-12-25T00:00:03Z"),
            AssetMetadata(asset, digest, "image/png", "png", bytes.size.toLong(),
                createdAt = "2026-12-25T00:00:02Z",
                verifiedAt = "2026-12-25T00:00:03Z"))
    }

    @Test fun cleanCacheReturnsZeroCounts() {
        val report = auditor.audit()
        assertTrue(report.isClean)
        assertEquals(mapOf(
            "incompleteWritesWithStaging" to 0,
            "publishedBlobsNotRegistered" to 0,
            "registeredAssetsWithMissingFile" to 0,
            "committedSessionsWithStaging" to 0,
        ), report.counts)
        assertEquals(report, auditor.audit())
        assertEquals(report, auditor.audit())
    }

    @Test fun detectsEachRecoveryClassAndReportsStableIdentifiers() {
        // Incomplete durable write with its staging payload still present.
        owner("owner_open")
        repository.createWriteSession("owner_open", "session_open", "asset_open",
            "media-cache/v1/owners/owner_open/staging/session_open.part",
            "2026-12-25T00:00:00Z", digest, bytes.size.toLong())
        staging("owner_open", "session_open")

        // Published content-addressed blob with no matching media_blobs row.
        val orphanRelative = "media-cache/v1/owners/owner_orphan/blobs/aa/orphan.png"
        val orphan = File(root, orphanRelative)
        orphan.parentFile!!.mkdirs()
        orphan.writeBytes(bytes)

        // Registered asset whose shared blob file is missing.
        registerCommittedAsset("owner_missing", "session_missing", "asset_missing",
            "media-cache/v1/owners/owner_missing/blobs/bb/missing.png", false)

        // COMMITTED session with an unexpected leftover staging entry.
        registerCommittedAsset("owner_committed", "session_committed", "asset_committed",
            "media-cache/v1/owners/owner_committed/blobs/cc/committed.png", true)
        staging("owner_committed", "session_committed")

        val report = auditor.audit()
        assertEquals(listOf("session_open"),
            report.incompleteWritesWithStaging.map { it.id })
        assertEquals(listOf("orphan.png"),
            report.publishedBlobsNotRegistered.map { File(it.relativePath).name })
        assertEquals(listOf("asset_missing"),
            report.registeredAssetsWithMissingFile.map { it.id })
        assertEquals(listOf("session_committed"),
            report.committedSessionsWithStaging.map { it.id })
        assertEquals(1, report.counts["incompleteWritesWithStaging"])
        assertEquals(1, report.counts["publishedBlobsNotRegistered"])
        assertEquals(1, report.counts["registeredAssetsWithMissingFile"])
        assertEquals(1, report.counts["committedSessionsWithStaging"])
    }

    @Test fun verifyingSessionWithStagingIsAlsoIncomplete() {
        owner("owner_verifying")
        repository.createWriteSession("owner_verifying", "session_verifying", "asset_verifying",
            "media-cache/v1/owners/owner_verifying/staging/session_verifying.part",
            "2026-12-25T00:00:00Z", digest, bytes.size.toLong())
        repository.updateWriteSession("owner_verifying", "session_verifying", "VERIFYING",
            bytes.size.toLong(), "2026-12-25T00:00:01Z")
        staging("owner_verifying", "session_verifying")

        val report = auditor.audit()
        assertEquals(listOf("session_verifying"),
            report.incompleteWritesWithStaging.map { it.id })
        assertTrue(report.committedSessionsWithStaging.isEmpty())
    }

    @Test fun auditIsReadOnlyAndRepeatedRunsAreIdentical() {
        owner("owner_repeat")
        repository.createWriteSession("owner_repeat", "session_repeat", "asset_repeat",
            "media-cache/v1/owners/owner_repeat/staging/session_repeat.part",
            "2026-12-25T00:00:00Z", digest, bytes.size.toLong())
        staging("owner_repeat", "session_repeat")

        val db = database.readableDatabase
        fun counts(): List<Long> = listOf(
            "cache_owners", "media_write_sessions", "media_blobs", "media_assets"
        ).map { table ->
            db.rawQuery("SELECT COUNT(*) FROM $table", null).use { c ->
                assertTrue(c.moveToFirst()); c.getLong(0)
            }
        }
        fun filesystemSnapshot(): Map<String, String> =
            root.walkTopDown().filter { it.isFile }.associate {
                it.relativeTo(root).invariantSeparatorsPath to
                    MessageDigest.getInstance("SHA-256").digest(it.readBytes())
                        .joinToString("") { b -> "%02x".format(b) }
            }

        val rowsBefore = counts()
        val filesBefore = filesystemSnapshot()
        val first = auditor.audit()
        val rowsAfterFirst = counts()
        val filesAfterFirst = filesystemSnapshot()
        val second = auditor.audit()
        val rowsAfterSecond = counts()
        val filesAfterSecond = filesystemSnapshot()

        assertEquals(first, second)
        assertEquals(rowsBefore, rowsAfterFirst)
        assertEquals(rowsBefore, rowsAfterSecond)
        assertEquals(filesBefore, filesAfterFirst)
        assertEquals(filesBefore, filesAfterSecond)
    }
}
