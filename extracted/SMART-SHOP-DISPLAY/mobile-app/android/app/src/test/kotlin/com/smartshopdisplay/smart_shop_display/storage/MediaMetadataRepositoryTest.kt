package com.smartshopdisplay.smart_shop_display.storage

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MediaMetadataRepositoryTest {
    private lateinit var helper: MediaCacheDatabase
    private lateinit var repository: MediaMetadataRepository

    @Before fun setUp() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        context.deleteDatabase(MediaCacheDatabase.DATABASE_NAME)
        helper = MediaCacheDatabase(context)
        repository = MediaMetadataRepository(helper)
    }

    @After fun tearDown() {
        helper.close()
    }

    @Test fun registeringSameOwnerIsIdempotentAndPreservesOriginalCreationTime() {
        repository.registerOwner("owner-a", TIME_1)
        repository.registerOwner("owner-a", TIME_2)
        helper.readableDatabase.rawQuery(
            "SELECT count(*), min(created_at) FROM cache_owners WHERE owner_id = ?",
            arrayOf("owner-a"),
        ).use {
            assertTrue(it.moveToFirst())
            assertEquals(1, it.getInt(0))
            assertEquals(TIME_1, it.getString(1))
        }
    }

    @Test fun commitsWebmAssetWithDotlessExtensionAndReadsOwnerScopedMetadata() {
        prepareOwnerAndSession("owner-a", "session-a", "asset-webm", SHA_A, 10)
        val result = repository.commitAsset(
            "owner-a", "session-a",
            blob(SHA_A, 10, "media-cache/v1/owners/owner-a/blobs/aa/blob.webm"),
            asset("asset-webm", SHA_A, "video/webm", "webm", 10, 55_000),
        )
        assertEquals("video/webm", result.mimeType)
        assertEquals("webm", result.extension)
        assertFalse(result.extension.startsWith("."))
        assertEquals(55_000L, result.durationMs)
        assertEquals("VERIFIED", result.state)
        assertEquals("COMMITTED", repository.getWriteSession("owner-a", "session-a")?.state)
        assertEquals(result, repository.getAsset("owner-a", "asset-webm"))
    }

    @Test fun reusesExistingBlobForSameOwnerWhenDigestAndSizeMatch() {
        prepareOwnerAndSession("owner-a", "session-1", "asset-1", SHA_A, 10)
        val firstPath = "media-cache/v1/owners/owner-a/blobs/aa/original.bin"
        repository.commitAsset(
            "owner-a", "session-1", blob(SHA_A, 10, firstPath),
            asset("asset-1", SHA_A, "video/webm", "webm", 10, 1000),
        )
        prepareSessionOnly("owner-a", "session-2", "asset-2", SHA_A, 10)
        val second = repository.commitAsset(
            "owner-a", "session-2",
            blob(SHA_A, 10, "media-cache/v1/owners/owner-a/blobs/aa/ignored-new-path.bin"),
            asset("asset-2", SHA_A, "video/webm", "webm", 10, 1000),
        )
        assertEquals(firstPath, second.blobRelativePath)
        assertEquals(1, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-a'"))
        assertEquals(2, count("SELECT count(*) FROM media_assets WHERE owner_id='owner-a'"))
    }

    @Test fun rejectsConflictingAssetIdWithDifferentDigestAndKeepsSecondSessionUncommitted() {
        prepareOwnerAndSession("owner-a", "session-1", "same-asset", SHA_A, 10)
        repository.commitAsset(
            "owner-a", "session-1", blob(SHA_A, 10, path("owner-a", SHA_A)),
            asset("same-asset", SHA_A, "video/webm", "webm", 10, 1000),
        )
        prepareSessionOnly("owner-a", "session-2", "same-asset", SHA_B, 12)
        assertThrows(IllegalStateException::class.java) {
            repository.commitAsset(
                "owner-a", "session-2", blob(SHA_B, 12, path("owner-a", SHA_B)),
                asset("same-asset", SHA_B, "video/webm", "webm", 12, 1000),
            )
        }
        assertNull(repository.getAsset("owner-a", "same-asset")?.takeIf { it.sha256 == SHA_B })
        assertEquals("VERIFYING", repository.getWriteSession("owner-a", "session-2")?.state)
        assertEquals(1, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-a'"))
        assertEquals(1, count("SELECT count(*) FROM media_assets WHERE owner_id='owner-a'"))
    }

    @Test fun rejectsAssetSizeDifferentFromBlobAndDoesNotLeavePartialRows() {
        prepareOwnerAndSession("owner-a", "session-a", "asset-a", SHA_A, 10)
        assertThrows(IllegalStateException::class.java) {
            repository.commitAsset(
                "owner-a", "session-a", blob(SHA_A, 10, path("owner-a", SHA_A)),
                asset("asset-a", SHA_A, "video/webm", "webm", 11, 1000),
            )
        }
        assertEquals(0, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-a'"))
        assertEquals(0, count("SELECT count(*) FROM media_assets WHERE owner_id='owner-a'"))
        assertEquals("VERIFYING", repository.getWriteSession("owner-a", "session-a")?.state)
    }

    @Test fun rollsBackBlobAssetAndSessionWhenFinalSessionUpdateFails() {
        prepareOwnerAndSession("owner-a", "session-a", "asset-a", SHA_A, 10)
        helper.writableDatabase.execSQL(
            """CREATE TRIGGER fail_commit_for_test BEFORE UPDATE OF state ON media_write_sessions
                WHEN NEW.state = 'COMMITTED'
                BEGIN SELECT RAISE(ABORT, 'injected commit failure'); END"""
        )
        assertThrows(android.database.sqlite.SQLiteException::class.java) {
            repository.commitAsset(
                "owner-a", "session-a", blob(SHA_A, 10, path("owner-a", SHA_A)),
                asset("asset-a", SHA_A, "video/webm", "webm", 10, 1000),
            )
        }
        assertEquals(0, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-a'"))
        assertEquals(0, count("SELECT count(*) FROM media_assets WHERE owner_id='owner-a'"))
        assertEquals("VERIFYING", repository.getWriteSession("owner-a", "session-a")?.state)
    }

    @Test fun identicalDigestAcrossOwnersIsIsolatedAndNotCrossReadable() {
        repository.registerOwner("owner-a", TIME_1)
        repository.registerOwner("owner-b", TIME_1)
        prepareSessionOnly("owner-a", "session-a", "asset-a", SHA_A, 10)
        prepareSessionOnly("owner-b", "session-b", "asset-b", SHA_A, 10)
        val assetA = repository.commitAsset(
            "owner-a", "session-a", blob(SHA_A, 10, path("owner-a", SHA_A)),
            asset("asset-a", SHA_A, "video/webm", "webm", 10, 1000),
        )
        val assetB = repository.commitAsset(
            "owner-b", "session-b", blob(SHA_A, 10, path("owner-b", SHA_A)),
            asset("asset-b", SHA_A, "video/webm", "webm", 10, 1000),
        )
        assertNotEquals(assetA.blobRelativePath, assetB.blobRelativePath)
        assertEquals("asset-a", repository.getAsset("owner-a", "asset-a")?.assetId)
        assertNull(repository.getAsset("owner-a", "asset-b"))
        assertNull(repository.getAsset("owner-b", "asset-a"))
        assertEquals(1, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-a'"))
        assertEquals(1, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-b'"))
    }

    private fun prepareOwnerAndSession(owner: String, session: String, assetId: String, sha: String, size: Long) {
        repository.registerOwner(owner, TIME_1)
        prepareSessionOnly(owner, session, assetId, sha, size)
    }

    private fun prepareSessionOnly(owner: String, session: String, assetId: String, sha: String, size: Long) {
        repository.createWriteSession(
            owner, session, assetId,
            "media-cache/v1/owners/$owner/staging/$session.part",
            TIME_1, sha, size,
        )
        repository.updateWriteSession(owner, session, "VERIFYING", size, TIME_2)
    }

    private fun blob(sha: String, size: Long, relativePath: String) =
        BlobMetadata(sha, size, relativePath, TIME_1, TIME_2)

    private fun asset(id: String, sha: String, mime: String, ext: String, size: Long, duration: Long) =
        AssetMetadata(id, sha, mime, ext, size, durationMs = duration, createdAt = TIME_1, verifiedAt = TIME_2)

    private fun path(owner: String, sha: String) =
        "media-cache/v1/owners/$owner/blobs/${sha.take(2)}/$sha.webm"

    private fun count(sql: String) = helper.readableDatabase.rawQuery(sql, null).use {
        assertTrue(it.moveToFirst())
        it.getInt(0)
    }

    private companion object {
        const val TIME_1 = "2026-12-25T10:00:00Z"
        const val TIME_2 = "2026-12-25T10:01:00Z"
        const val SHA_A = "a".repeat(64)
        const val SHA_B = "b".repeat(64)
    }
}
