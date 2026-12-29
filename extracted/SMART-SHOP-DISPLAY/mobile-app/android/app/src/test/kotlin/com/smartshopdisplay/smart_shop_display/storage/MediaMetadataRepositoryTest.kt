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


    @Test fun deletingUnsharedAssetRemovesAssetAndBlobRowAndReturnsRelativePath() {
        val created = createVerifiedAsset("owner-a", "asset-delete", SHA_A)
        val result = repository.deleteAsset("owner-a", "asset-delete")

        assertTrue(result.assetDeleted)
        assertTrue(result.blobDeleted)
        assertFalse(result.blobStillReferenced)
        assertEquals(created.blobRelativePath, result.blobRelativePath)
        assertNull(repository.getAsset("owner-a", "asset-delete"))
        assertEquals(0, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-a' AND sha256='$SHA_A'"))
    }

    @Test fun deletingOneOfTwoAssetsKeepsSharedBlobRowAndDoesNotReturnPath() {
        createVerifiedAsset("owner-a", "asset-shared-1", SHA_A)
        createVerifiedAsset("owner-a", "asset-shared-2", SHA_A)

        val result = repository.deleteAsset("owner-a", "asset-shared-1")

        assertTrue(result.assetDeleted)
        assertFalse(result.blobDeleted)
        assertTrue(result.blobStillReferenced)
        assertNull(result.blobRelativePath)
        assertNull(repository.getAsset("owner-a", "asset-shared-1"))
        assertNotNull(repository.getAsset("owner-a", "asset-shared-2"))
        assertEquals(1, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-a' AND sha256='$SHA_A'"))
    }

    @Test fun deleteAssetRejectsAnotherOwnersAssetWithoutChangingEitherOwnersRows() {
        createVerifiedAsset("owner-a", "asset-owned-a", SHA_A)
        repository.registerOwner("owner-b", TIME_1)

        val error = assertThrows(MediaStorageException::class.java) {
            repository.deleteAsset("owner-b", "asset-owned-a")
        }

        assertEquals(MediaStorageException.Reason.ASSET_OWNER_MISMATCH, error.reason)
        assertNotNull(repository.getAsset("owner-a", "asset-owned-a"))
        assertEquals(1, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-a'"))
        assertEquals(0, count("SELECT count(*) FROM media_assets WHERE owner_id='owner-b'"))
    }

    @Test fun deletingSameAssetTwiceReturnsNotFoundOnSecondAttempt() {
        createVerifiedAsset("owner-a", "asset-delete-twice", SHA_A)
        val first = repository.deleteAsset("owner-a", "asset-delete-twice")
        assertTrue(first.assetDeleted)

        val error = assertThrows(MediaStorageException::class.java) {
            repository.deleteAsset("owner-a", "asset-delete-twice")
        }

        assertEquals(MediaStorageException.Reason.ASSET_NOT_FOUND, error.reason)
        assertEquals(0, count("SELECT count(*) FROM media_assets WHERE owner_id='owner-a' AND asset_id='asset-delete-twice'"))
        assertEquals(0, count("SELECT count(*) FROM media_blobs WHERE owner_id='owner-a' AND sha256='$SHA_A'"))
    }

    @Test fun rejectsActivationOfEmptyDraftPlaylist() {
        createDraft("owner-a", "screen-a", "empty", 1)
        assertThrows(IllegalStateException::class.java) {
            repository.activatePlaylist("owner-a", "screen-a", "empty", TIME_2)
        }
        assertEquals("DRAFT", repository.getPlaylist("owner-a", "screen-a", "empty")?.state)
    }

    @Test fun rejectsItemReferencingAssetOwnedByAnotherOwner() {
        createVerifiedAsset("owner-a", "asset-a", SHA_A)
        repository.registerOwner("owner-b", TIME_1)
        createDraft("owner-b", "screen-a", "playlist-b", 1)
        assertThrows(android.database.sqlite.SQLiteException::class.java) {
            repository.addPlaylistItem(
                "owner-b", "screen-a", "playlist-b", PlaylistItemMetadata("asset-a", 0)
            )
        }
        assertTrue(repository.getPlaylistItems("owner-b", "screen-a", "playlist-b").isEmpty())
    }

    @Test fun rejectsEditingItemsWhenPlaylistIsNotDraft() {
        createVerifiedAsset("owner-a", "asset-a", SHA_A)
        createDraft("owner-a", "screen-a", "playlist-a", 1)
        repository.addPlaylistItem("owner-a", "screen-a", "playlist-a", PlaylistItemMetadata("asset-a", 0))
        repository.activatePlaylist("owner-a", "screen-a", "playlist-a", TIME_2)
        assertThrows(IllegalStateException::class.java) {
            repository.addPlaylistItem("owner-a", "screen-a", "playlist-a", PlaylistItemMetadata("asset-a", 1))
        }
        assertThrows(IllegalStateException::class.java) {
            repository.updatePlaylistItem("owner-a", "screen-a", "playlist-a", 0, PlaylistItemMetadata("asset-a", 2))
        }
        assertThrows(IllegalStateException::class.java) {
            repository.removePlaylistItem("owner-a", "screen-a", "playlist-a", 0)
        }
        assertEquals(listOf(0), repository.getPlaylistItems("owner-a", "screen-a", "playlist-a").map { it.position })
    }

    @Test fun activatingSecondPlaylistRetiresFirstAndLeavesExactlyOneActivePerScreen() {
        createVerifiedAsset("owner-a", "asset-a", SHA_A)
        createVerifiedAsset("owner-a", "asset-b", SHA_B)
        createDraft("owner-a", "screen-a", "playlist-1", 1)
        repository.addPlaylistItem("owner-a", "screen-a", "playlist-1", PlaylistItemMetadata("asset-a", 0))
        repository.activatePlaylist("owner-a", "screen-a", "playlist-1", TIME_2)
        createDraft("owner-a", "screen-a", "playlist-2", 2)
        repository.addPlaylistItem("owner-a", "screen-a", "playlist-2", PlaylistItemMetadata("asset-b", 0))
        repository.activatePlaylist("owner-a", "screen-a", "playlist-2", TIME_2)
        assertEquals("RETIRED", repository.getPlaylist("owner-a", "screen-a", "playlist-1")?.state)
        assertEquals("ACTIVE", repository.getPlaylist("owner-a", "screen-a", "playlist-2")?.state)
        assertEquals(
            1,
            count("SELECT count(*) FROM playlists WHERE owner_id='owner-a' AND screen_id='screen-a' AND state='ACTIVE'")
        )
    }

    @Test fun activationFailureRollsBackPreviousRetirementAndNewPlaylistTransitions() {
        createVerifiedAsset("owner-a", "asset-a", SHA_A)
        createVerifiedAsset("owner-a", "asset-b", SHA_B)
        createDraft("owner-a", "screen-a", "playlist-1", 1)
        repository.addPlaylistItem("owner-a", "screen-a", "playlist-1", PlaylistItemMetadata("asset-a", 0))
        repository.activatePlaylist("owner-a", "screen-a", "playlist-1", TIME_2)
        createDraft("owner-a", "screen-a", "playlist-2", 2)
        repository.addPlaylistItem("owner-a", "screen-a", "playlist-2", PlaylistItemMetadata("asset-b", 0))
        helper.writableDatabase.execSQL(
            """CREATE TRIGGER fail_playlist_activation_for_test
                BEFORE UPDATE OF state ON playlists
                WHEN NEW.state = 'ACTIVE'
                BEGIN SELECT RAISE(ABORT, 'injected activation failure'); END"""
        )
        assertThrows(android.database.sqlite.SQLiteException::class.java) {
            repository.activatePlaylist("owner-a", "screen-a", "playlist-2", TIME_2)
        }
        assertEquals("ACTIVE", repository.getPlaylist("owner-a", "screen-a", "playlist-1")?.state)
        assertEquals("DRAFT", repository.getPlaylist("owner-a", "screen-a", "playlist-2")?.state)
        assertEquals(
            1,
            count("SELECT count(*) FROM playlists WHERE owner_id='owner-a' AND screen_id='screen-a' AND state='ACTIVE'")
        )
    }

    @Test fun playlistsAreIsolatedByOwnerEvenWhenScreenIdMatches() {
        createVerifiedAsset("owner-a", "asset-a", SHA_A)
        createVerifiedAsset("owner-b", "asset-b", SHA_B)
        createDraft("owner-a", "screen-shared", "playlist-a", 1)
        createDraft("owner-b", "screen-shared", "playlist-b", 1)
        repository.addPlaylistItem("owner-a", "screen-shared", "playlist-a", PlaylistItemMetadata("asset-a", 0))
        repository.addPlaylistItem("owner-b", "screen-shared", "playlist-b", PlaylistItemMetadata("asset-b", 0))
        repository.activatePlaylist("owner-a", "screen-shared", "playlist-a", TIME_2)
        repository.activatePlaylist("owner-b", "screen-shared", "playlist-b", TIME_2)
        assertEquals("ACTIVE", repository.getPlaylist("owner-a", "screen-shared", "playlist-a")?.state)
        assertEquals("ACTIVE", repository.getPlaylist("owner-b", "screen-shared", "playlist-b")?.state)
        assertNull(repository.getPlaylist("owner-a", "screen-shared", "playlist-b"))
        assertNull(repository.getPlaylist("owner-b", "screen-shared", "playlist-a"))
        assertEquals(2, count("SELECT count(*) FROM playlists WHERE screen_id='screen-shared' AND state='ACTIVE'"))
    }

    @Test fun playlistReadReturnsItemsOrderedByPositionAndSupportsDraftUpdates() {
        createVerifiedAsset("owner-a", "asset-a", SHA_A)
        createVerifiedAsset("owner-a", "asset-b", SHA_B)
        createDraft("owner-a", "screen-a", "ordered", 1)
        repository.addPlaylistItem("owner-a", "screen-a", "ordered", PlaylistItemMetadata("asset-b", 8, false, 5000))
        repository.addPlaylistItem("owner-a", "screen-a", "ordered", PlaylistItemMetadata("asset-a", 2))
        repository.updatePlaylistItem("owner-a", "screen-a", "ordered", 8, PlaylistItemMetadata("asset-b", 4, false, 6000))
        val playlist = repository.getPlaylist("owner-a", "screen-a", "ordered")
        assertEquals(listOf(2, 4), playlist?.items?.map { it.position })
        assertEquals("asset-a", playlist?.items?.first()?.assetId)
        assertEquals(6000L, playlist?.items?.last()?.durationOverrideMs)
    }

    @Test fun deactivateActivePlaylistRetiresOnlyMatchingOwnerAndScreen() {
        createVerifiedAsset("owner-a", "asset-a", SHA_A)
        createVerifiedAsset("owner-b", "asset-b", SHA_B)
        createDraft("owner-a", "screen-a", "playlist-a", 1)
        repository.addPlaylistItem("owner-a", "screen-a", "playlist-a", PlaylistItemMetadata("asset-a", 0))
        repository.activatePlaylist("owner-a", "screen-a", "playlist-a", TIME_2)
        createDraft("owner-b", "screen-a", "playlist-b", 1)
        repository.addPlaylistItem("owner-b", "screen-a", "playlist-b", PlaylistItemMetadata("asset-b", 0))
        repository.activatePlaylist("owner-b", "screen-a", "playlist-b", TIME_2)

        repository.deactivateActivePlaylist("owner-a", "screen-a")

        assertNull(repository.getActivePlaylist("owner-a", "screen-a"))
        assertEquals("RETIRED", repository.getPlaylist("owner-a", "screen-a", "playlist-a")?.state)
        assertEquals("ACTIVE", repository.getPlaylist("owner-b", "screen-a", "playlist-b")?.state)
    }

    @Test fun atomicPlaylistCreationReplacesPreviousActivePlaylist() {
        createVerifiedAsset("owner-a", "asset-old", SHA_A)
        createVerifiedAsset("owner-a", "asset-new", SHA_B)
        createDraft("owner-a", "screen-a", "playlist-old", 1)
        repository.addPlaylistItem(
            "owner-a", "screen-a", "playlist-old", PlaylistItemMetadata("asset-old", 0)
        )
        repository.activatePlaylist("owner-a", "screen-a", "playlist-old", TIME_2)

        val created = repository.createAndActivatePlaylistAtomically(
            ownerId = "owner-a",
            screenId = "screen-a",
            playlistId = "playlist-new",
            revision = 2,
            manifestSha256 = SHA_B,
            generatedAt = TIME_1,
            expiresAt = null,
            createdAt = TIME_1,
            activatedAt = TIME_2,
            items = listOf(PlaylistItemMetadata("asset-new", 0)),
        )

        assertEquals("ACTIVE", created.state)
        assertEquals("RETIRED", repository.getPlaylist("owner-a", "screen-a", "playlist-old")?.state)
        assertEquals("ACTIVE", repository.getPlaylist("owner-a", "screen-a", "playlist-new")?.state)
        assertEquals(
            1,
            count("SELECT count(*) FROM playlists WHERE owner_id='owner-a' AND screen_id='screen-a' AND state='ACTIVE'")
        )
    }

    @Test fun atomicPlaylistFailureForMissingOrExpiredRequiredAssetPreservesPreviousActiveAndLeavesNoDraft() {
        createVerifiedAsset("owner-a", "asset-old", SHA_A)
        createVerifiedAsset("owner-a", "asset-expired", SHA_B)
        helper.writableDatabase.execSQL(
            "UPDATE media_assets SET expires_at = ? WHERE owner_id = ? AND asset_id = ?",
            arrayOf(TIME_1, "owner-a", "asset-expired"),
        )
        createDraft("owner-a", "screen-a", "playlist-old", 1)
        repository.addPlaylistItem(
            "owner-a", "screen-a", "playlist-old", PlaylistItemMetadata("asset-old", 0)
        )
        repository.activatePlaylist("owner-a", "screen-a", "playlist-old", TIME_2)

        assertThrows(android.database.sqlite.SQLiteException::class.java) {
            repository.createAndActivatePlaylistAtomically(
                "owner-a", "screen-a", "playlist-missing", 2, SHA_B, TIME_1,
                null, TIME_1, TIME_2, listOf(PlaylistItemMetadata("missing-required-asset", 0)),
            )
        }
        assertNull(repository.getPlaylist("owner-a", "screen-a", "playlist-missing"))
        assertEquals("ACTIVE", repository.getPlaylist("owner-a", "screen-a", "playlist-old")?.state)

        assertThrows(android.database.sqlite.SQLiteException::class.java) {
            repository.createAndActivatePlaylistAtomically(
                "owner-a", "screen-a", "playlist-expired", 3, SHA_B, TIME_1,
                null, TIME_1, TIME_2, listOf(PlaylistItemMetadata("asset-expired", 0)),
            )
        }
        assertNull(repository.getPlaylist("owner-a", "screen-a", "playlist-expired"))
        assertEquals("ACTIVE", repository.getPlaylist("owner-a", "screen-a", "playlist-old")?.state)
        assertEquals(
            0,
            count("SELECT count(*) FROM playlists WHERE owner_id='owner-a' AND screen_id='screen-a' AND state='DRAFT'")
        )
    }

    @Test fun atomicPlaylistRejectsDuplicateAssetIdsOrPositionsWithoutChangingActivePlaylist() {
        createVerifiedAsset("owner-a", "asset-a", SHA_A)
        createVerifiedAsset("owner-a", "asset-b", SHA_B)
        createDraft("owner-a", "screen-a", "playlist-old", 1)
        repository.addPlaylistItem(
            "owner-a", "screen-a", "playlist-old", PlaylistItemMetadata("asset-a", 0)
        )
        repository.activatePlaylist("owner-a", "screen-a", "playlist-old", TIME_2)

        assertThrows(IllegalArgumentException::class.java) {
            repository.createAndActivatePlaylistAtomically(
                "owner-a", "screen-a", "duplicate-assets", 2, SHA_B, TIME_1,
                null, TIME_1, TIME_2,
                listOf(PlaylistItemMetadata("asset-b", 0), PlaylistItemMetadata("asset-b", 1)),
            )
        }
        assertThrows(IllegalArgumentException::class.java) {
            repository.createAndActivatePlaylistAtomically(
                "owner-a", "screen-a", "duplicate-positions", 3, SHA_B, TIME_1,
                null, TIME_1, TIME_2,
                listOf(PlaylistItemMetadata("asset-a", 0), PlaylistItemMetadata("asset-b", 0)),
            )
        }

        assertNull(repository.getPlaylist("owner-a", "screen-a", "duplicate-assets"))
        assertNull(repository.getPlaylist("owner-a", "screen-a", "duplicate-positions"))
        assertEquals("ACTIVE", repository.getPlaylist("owner-a", "screen-a", "playlist-old")?.state)
        assertEquals(
            1,
            count("SELECT count(*) FROM playlists WHERE owner_id='owner-a' AND screen_id='screen-a' AND state='ACTIVE'")
        )
    }

    @Test fun atomicPlaylistRejectsNegativePositionsWithoutLeavingDraft() {
        createVerifiedAsset("owner-a", "asset-a", SHA_A)
        assertThrows(IllegalArgumentException::class.java) {
            repository.createAndActivatePlaylistAtomically(
                "owner-a", "screen-a", "negative-position", 1, SHA_A, TIME_1,
                null, TIME_1, TIME_2, listOf(PlaylistItemMetadata("asset-a", -1)),
            )
        }
        assertNull(repository.getPlaylist("owner-a", "screen-a", "negative-position"))
    }

    @Test fun atomicPlaylistRejectsEmptyItemsWithoutChangingActivePlaylist() {
        createVerifiedAsset("owner-a", "asset-old", SHA_A)
        createDraft("owner-a", "screen-a", "playlist-old", 1)
        repository.addPlaylistItem(
            "owner-a", "screen-a", "playlist-old", PlaylistItemMetadata("asset-old", 0)
        )
        repository.activatePlaylist("owner-a", "screen-a", "playlist-old", TIME_2)

        assertThrows(IllegalArgumentException::class.java) {
            repository.createAndActivatePlaylistAtomically(
                "owner-a", "screen-a", "empty-candidate", 2, SHA_B, TIME_1,
                null, TIME_1, TIME_2, emptyList(),
            )
        }

        assertNull(repository.getPlaylist("owner-a", "screen-a", "empty-candidate"))
        assertEquals("ACTIVE", repository.getPlaylist("owner-a", "screen-a", "playlist-old")?.state)
        assertEquals(
            1,
            count("SELECT count(*) FROM playlists WHERE owner_id='owner-a' AND screen_id='screen-a' AND state='ACTIVE'")
        )
    }

    private fun createDraft(owner: String, screen: String, id: String, revision: Long) {
        repository.registerOwner(owner, TIME_1)
        repository.createDraftPlaylist(owner, screen, id, revision, SHA_A, TIME_1, TIME_1)
    }

    private fun createVerifiedAsset(owner: String, assetId: String, sha: String): MediaAssetRecord {
        prepareOwnerAndSession(owner, "session-$assetId", assetId, sha, 10)
        return repository.commitAsset(
            owner, "session-$assetId", blob(sha, 10, path(owner, sha)),
            asset(assetId, sha, "video/webm", "webm", 10, 1000),
        )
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
        val SHA_A = "a".repeat(64)
        val SHA_B = "b".repeat(64)
    }
}
