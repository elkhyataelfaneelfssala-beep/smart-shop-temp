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
class MediaAssetMissingBlobMarkerTest {
    @get:Rule val temporary = TemporaryFolder()
    private lateinit var database: MediaCacheDatabase
    private lateinit var repository: MediaMetadataRepository
    private lateinit var root: File

    private val bytes = byteArrayOf(41, 42, 43, 44)
    private val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { "%02x".format(it) }

    @Before fun setUp() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        context.deleteDatabase(MediaCacheDatabase.DATABASE_NAME)
        database = MediaCacheDatabase(context)
        repository = MediaMetadataRepository(database)
        root = temporary.newFolder("asset-marker-root")
    }

    @After fun tearDown() {
        database.close()
    }

    private fun registerAsset(
        owner: String,
        assetId: String,
        sessionId: String,
        relativeBlob: String,
        createBlobFile: Boolean,
        payload: ByteArray = bytes,
    ) {
        val payloadDigest = MessageDigest.getInstance("SHA-256").digest(payload)
            .joinToString("") { "%02x".format(it) }
        repository.registerOwner(owner, "2026-12-25T00:00:00Z")
        val blobFile = File(root, relativeBlob)
        if (createBlobFile) {
            blobFile.parentFile!!.mkdirs()
            blobFile.writeBytes(payload)
        }

        val staging = "media-cache/v1/owners/$owner/staging/$sessionId.part"
        repository.createWriteSession(
            owner, sessionId, assetId, staging,
            "2026-12-25T00:00:00Z", payloadDigest, payload.size.toLong()
        )
        repository.updateWriteSession(
            owner, sessionId, "VERIFYING", bytes.size.toLong(),
            "2026-12-25T00:00:01Z"
        )
        repository.commitAsset(
            owner,
            sessionId,
            BlobMetadata(
                payloadDigest, payload.size.toLong(), relativeBlob,
                "2026-12-25T00:00:02Z", "2026-12-25T00:00:03Z"
            ),
            AssetMetadata(
                assetId, payloadDigest, "image/png", "png", payload.size.toLong(),
                createdAt = "2026-12-25T00:00:02Z",
                verifiedAt = "2026-12-25T00:00:03Z"
            )
        )
    }

    private fun marker() = MediaAssetMissingBlobMarker(database, root)

    private fun countRows(table: String): Long =
        database.readableDatabase.rawQuery("SELECT COUNT(*) FROM $table", null).use {
            assertTrue(it.moveToFirst())
            it.getLong(0)
        }

    @Test fun healthyAssetRemainsUnchangedAndMissingAssetIsMarked() {
        val healthyPath = "media-cache/v1/owners/owner_mix/blobs/aa/healthy.png"
        val missingPath = "media-cache/v1/owners/owner_mix/blobs/bb/missing.png"
        registerAsset("owner_mix", "asset_healthy", "session_healthy", healthyPath, true)
        registerAsset(
            "owner_mix", "asset_missing", "session_missing", missingPath, false,
            payload = byteArrayOf(91, 92, 93, 94),
        )
        val healthyFile = File(root, healthyPath)
        val healthyBytesBefore = healthyFile.readBytes()
        val assetsBefore = countRows("media_assets")
        val blobsBefore = countRows("media_blobs")

        // Prove the fixture is in the expected state before invoking the marker:
        // the healthy payload exists, the missing payload does not, and the new
        // asset is still VERIFIED (not already ERROR).
        assertTrue(healthyFile.isFile)
        assertFalse(File(root, missingPath).exists())
        assertEquals("VERIFIED", repository.getAsset("owner_mix", "asset_missing")!!.state)
        val transitionSql = database.readableDatabase.rawQuery(
            "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = ?",
            arrayOf("trg_media_asset_state_transition")
        ).use { cursor ->
            assertTrue("State transition trigger must be installed", cursor.moveToFirst())
            cursor.getString(0)
        }
        assertTrue(transitionSql.contains("OLD.state = 'VERIFIED'"))
        assertTrue(transitionSql.contains("OLD.state = 'ACTIVE'"))
        assertTrue(transitionSql.contains("(OLD.state = 'ACTIVE' AND NEW.state IN ('VERIFIED','EXPIRED','ERROR'))"))
        assertTrue(transitionSql.contains("OLD.state = 'EXPIRED'"))

        val report = marker().markMissingBlobAssets()

        assertEquals(1, report.newlyMarkedCount)
        assertEquals("asset_missing", report.newlyMarked.single().assetId)
        assertTrue(report.alreadyMarked.isEmpty())
        assertEquals("VERIFIED", repository.getAsset("owner_mix", "asset_healthy")!!.state)
        assertEquals("ERROR", repository.getAsset("owner_mix", "asset_missing")!!.state)

        // Assert the persisted state directly, independently of repository mapping.
        val persistedState = database.readableDatabase.rawQuery(
            "SELECT state FROM media_assets WHERE owner_id = ? AND asset_id = ?",
            arrayOf("owner_mix", "asset_missing")
        ).use { cursor ->
            assertTrue("Missing asset row must remain present", cursor.moveToFirst())
            cursor.getString(0)
        }
        assertEquals("ERROR", persistedState)
        assertArrayEquals(healthyBytesBefore, healthyFile.readBytes())
        assertEquals(assetsBefore, countRows("media_assets"))
        assertEquals(blobsBefore, countRows("media_blobs"))
        assertFalse(File(root, missingPath).exists())
    }

    @Test fun everyAssetSharingMissingBlobIsMarked() {
        val sharedPath = "media-cache/v1/owners/owner_shared/blobs/cc/shared.png"
        registerAsset("owner_shared", "asset_one", "session_one", sharedPath, false)
        registerAsset("owner_shared", "asset_two", "session_two", sharedPath, false)

        val report = marker().markMissingBlobAssets()

        assertEquals(2, report.newlyMarkedCount)
        assertEquals(
            setOf("asset_one", "asset_two"),
            report.newlyMarked.map { it.assetId }.toSet()
        )
        assertEquals("ERROR", repository.getAsset("owner_shared", "asset_one")!!.state)
        assertEquals("ERROR", repository.getAsset("owner_shared", "asset_two")!!.state)
        assertEquals(2L, countRows("media_assets"))
        assertEquals(1L, countRows("media_blobs"))
    }

    @Test fun repeatedRunReportsPreviouslyMarkedAssetsWithoutFurtherChanges() {
        val missingPath = "media-cache/v1/owners/owner_repeat/blobs/dd/missing.png"
        registerAsset("owner_repeat", "asset_repeat", "session_repeat", missingPath, false)

        val first = marker().markMissingBlobAssets()
        val second = marker().markMissingBlobAssets()
        val third = marker().markMissingBlobAssets()

        assertEquals(1, first.newlyMarkedCount)
        assertTrue(first.alreadyMarked.isEmpty())
        assertTrue(second.newlyMarked.isEmpty())
        assertEquals(1, second.alreadyMarkedCount)
        assertEquals(second, third)
        assertEquals("ERROR", repository.getAsset("owner_repeat", "asset_repeat")!!.state)
        assertEquals(1L, countRows("media_assets"))
        assertEquals(1L, countRows("media_blobs"))
    }

    @Test fun alreadyErrorAssetIsReportedAsPreviouslyMarked() {
        val missingPath = "media-cache/v1/owners/owner_error/blobs/ee/missing.png"
        registerAsset("owner_error", "asset_error", "session_error", missingPath, false)
        database.writableDatabase.execSQL(
            "UPDATE media_assets SET state = 'ERROR' WHERE owner_id = ? AND asset_id = ?",
            arrayOf("owner_error", "asset_error")
        )

        val report = marker().markMissingBlobAssets()

        assertTrue(report.newlyMarked.isEmpty())
        assertEquals(listOf("asset_error"), report.alreadyMarked.map { it.assetId })
    }
}
