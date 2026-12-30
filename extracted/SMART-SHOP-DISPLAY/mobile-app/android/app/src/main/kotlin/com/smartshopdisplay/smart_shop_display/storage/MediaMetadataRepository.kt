package com.smartshopdisplay.smart_shop_display.storage

import android.content.ContentValues
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase

/**
 * Owner-scoped metadata operations for the local media cache.
 *
 * This repository records metadata only. It does not create files, publish blobs,
 * communicate over MethodChannel, recover interrupted writes, or manage playlists.
 */
class MediaMetadataRepository(private val database: MediaCacheDatabase) {

    fun registerOwner(ownerId: String, createdAt: String) {
        require(ownerId.length in 1..160) { "Invalid owner id" }
        require(createdAt.isNotBlank()) { "createdAt is required" }
        val db = database.writableDatabase
        val values = ContentValues().apply {
            put("owner_id", ownerId)
            put("created_at", createdAt)
        }
        db.insertWithOnConflict("cache_owners", null, values, SQLiteDatabase.CONFLICT_IGNORE)
        check(queryExists(db, "SELECT 1 FROM cache_owners WHERE owner_id = ?", arrayOf(ownerId))) {
            "Owner registration did not persist"
        }
    }

    fun createWriteSession(
        ownerId: String,
        writeSessionId: String,
        assetId: String,
        stagingRelativePath: String,
        createdAt: String,
        expectedSha256: String? = null,
        expectedByteSize: Long? = null,
    ) {
        requireOwnerId(ownerId)
        requireIdentifier(writeSessionId, "writeSessionId")
        requireIdentifier(assetId, "assetId")
        requireRelativePath(stagingRelativePath)
        requireShaOrNull(expectedSha256)
        require(expectedByteSize == null || expectedByteSize in 1..MAX_MEDIA_BYTES)
        require(createdAt.isNotBlank())
        val db = database.writableDatabase
        checkOwnerExists(db, ownerId)
        val values = ContentValues().apply {
            put("owner_id", ownerId)
            put("write_session_id", writeSessionId)
            put("asset_id", assetId)
            put("staging_relative_path", stagingRelativePath)
            putNullable("expected_sha256", expectedSha256)
            if (expectedByteSize == null) putNull("expected_byte_size") else put("expected_byte_size", expectedByteSize)
            put("actual_byte_size", 0L)
            put("state", SESSION_OPEN)
            put("created_at", createdAt)
            put("updated_at", createdAt)
        }
        val inserted = db.insertOrThrow("media_write_sessions", null, values)
        check(inserted != -1L) { "Write session was not inserted" }
    }

    fun updateWriteSession(
        ownerId: String,
        writeSessionId: String,
        state: String,
        actualByteSize: Long,
        updatedAt: String,
    ) {
        requireOwnerId(ownerId)
        requireIdentifier(writeSessionId, "writeSessionId")
        require(state in SESSION_STATES)
        require(actualByteSize in 0..MAX_MEDIA_BYTES)
        require(updatedAt.isNotBlank())
        val db = database.writableDatabase
        val current = getWriteSession(db, ownerId, writeSessionId)
            ?: throw IllegalStateException("Write session not found for owner")
        check(isAllowedTransition(current.state, state)) {
            "Invalid write-session transition: ${current.state} -> $state"
        }
        val values = ContentValues().apply {
            put("state", state)
            put("actual_byte_size", actualByteSize)
            put("updated_at", updatedAt)
        }
        val changed = db.update(
            "media_write_sessions",
            values,
            "owner_id = ? AND write_session_id = ? AND state = ?",
            arrayOf(ownerId, writeSessionId, current.state),
        )
        check(changed == 1) { "Write session changed concurrently or is missing" }
    }

    /**
     * Inserts/reuses the owner-scoped blob, inserts the logical asset, and commits
     * the write session in one SQLite transaction. Any failure rolls all three back.
     */
    fun commitAsset(
        ownerId: String,
        writeSessionId: String,
        blob: BlobMetadata,
        asset: AssetMetadata,
    ): MediaAssetRecord {
        requireOwnerId(ownerId)
        requireIdentifier(writeSessionId, "writeSessionId")
        requireSha(blob.sha256)
        require(blob.byteSize in 1..MAX_MEDIA_BYTES)
        requireRelativePath(blob.relativePath)
        require(blob.createdAt.isNotBlank() && blob.verifiedAt.isNotBlank())
        requireIdentifier(asset.assetId, "assetId")
        require(asset.mimeType.isNotBlank() && asset.extension.isNotBlank())
        require(asset.byteSize in 1..MAX_MEDIA_BYTES)
        require(asset.durationMs == null || asset.durationMs > 0)
        require(asset.widthPx == null || asset.widthPx > 0)
        require(asset.heightPx == null || asset.heightPx > 0)
        require((asset.widthPx == null) == (asset.heightPx == null))
        require(asset.createdAt.isNotBlank() && asset.verifiedAt.isNotBlank())

        val db = database.writableDatabase
        db.beginTransaction()
        try {
            checkOwnerExists(db, ownerId)
            val session = getWriteSession(db, ownerId, writeSessionId)
                ?: throw IllegalStateException("Write session not found for owner")
            check(session.state == SESSION_VERIFYING) { "Write session is not VERIFYING" }
            check(session.assetId == asset.assetId) { "Asset id does not match write session" }
            check(session.expectedSha256 == null || session.expectedSha256 == blob.sha256) {
                "Blob digest differs from write-session expectation"
            }
            check(session.expectedByteSize == null || session.expectedByteSize == blob.byteSize) {
                "Blob size differs from write-session expectation"
            }
            check(session.actualByteSize == blob.byteSize) {
                "Written byte size differs from blob metadata"
            }
            check(asset.sha256 == blob.sha256) { "Asset digest differs from blob digest" }
            check(asset.byteSize == blob.byteSize) { "Asset byte size differs from blob size" }

            val existingBlob = findBlob(db, ownerId, blob.sha256)
            val effectivePath = if (existingBlob != null) {
                check(existingBlob.byteSize == blob.byteSize) {
                    "Existing blob digest has a conflicting byte size"
                }
                existingBlob.relativePath
            } else {
                val blobValues = ContentValues().apply {
                    put("owner_id", ownerId)
                    put("sha256", blob.sha256)
                    put("relative_path", blob.relativePath)
                    put("byte_size", blob.byteSize)
                    put("created_at", blob.createdAt)
                    put("verified_at", blob.verifiedAt)
                }
                db.insertOrThrow("media_blobs", null, blobValues)
                blob.relativePath
            }

            check(findAsset(db, ownerId, asset.assetId) == null) {
                "Asset id already exists for owner"
            }
            val assetValues = ContentValues().apply {
                put("owner_id", ownerId)
                put("asset_id", asset.assetId)
                put("sha256", blob.sha256)
                put("mime_type", asset.mimeType)
                put("extension", asset.extension)
                put("byte_size", asset.byteSize)
                putNullable("duration_ms", asset.durationMs)
                putNullable("width_px", asset.widthPx)
                putNullable("height_px", asset.heightPx)
                put("state", ASSET_VERIFIED)
                putNullable("expires_at", asset.expiresAt)
                put("created_at", asset.createdAt)
                put("verified_at", asset.verifiedAt)
                putNullable("last_accessed_at", asset.lastAccessedAt)
            }
            db.insertOrThrow("media_assets", null, assetValues)

            val sessionValues = ContentValues().apply {
                put("state", SESSION_COMMITTED)
                put("actual_byte_size", blob.byteSize)
                put("updated_at", asset.verifiedAt)
            }
            val updated = db.update(
                "media_write_sessions",
                sessionValues,
                "owner_id = ? AND write_session_id = ? AND state = ?",
                arrayOf(ownerId, writeSessionId, SESSION_VERIFYING),
            )
            check(updated == 1) { "Write session could not be committed" }
            db.setTransactionSuccessful()

            return requireNotNull(findAsset(db, ownerId, asset.assetId)).copy(
                blobRelativePath = effectivePath
            )
        } finally {
            db.endTransaction()
        }
    }


    /** Create an immutable-identity DRAFT playlist for one owner and screen. */
    fun createDraftPlaylist(
        ownerId: String,
        screenId: String,
        playlistId: String,
        revision: Long,
        manifestSha256: String,
        generatedAt: String,
        createdAt: String,
        expiresAt: String? = null,
    ) {
        requireOwnerId(ownerId)
        requireIdentifier(screenId, "screenId")
        requireIdentifier(playlistId, "playlistId")
        require(revision > 0) { "revision must be positive" }
        requireSha(manifestSha256)
        require(generatedAt.isNotBlank() && createdAt.isNotBlank())
        require(expiresAt == null || expiresAt.isNotBlank())
        val db = database.writableDatabase
        checkOwnerExists(db, ownerId)
        val values = ContentValues().apply {
            put("owner_id", ownerId)
            put("screen_id", screenId)
            put("playlist_id", playlistId)
            put("revision", revision)
            put("manifest_sha256", manifestSha256)
            put("state", PLAYLIST_DRAFT)
            put("generated_at", generatedAt)
            putNullable("expires_at", expiresAt)
            put("created_at", createdAt)
            putNull("activated_at")
        }
        db.insertOrThrow("playlists", null, values)
    }

    /** Insert a playlist item. The schema's composite FKs enforce same-owner asset references. */
    fun addPlaylistItem(
        ownerId: String,
        screenId: String,
        playlistId: String,
        item: PlaylistItemMetadata,
    ) {
        requirePlaylistKeys(ownerId, screenId, playlistId)
        requirePlaylistItem(item)
        val db = database.writableDatabase
        requireDraftPlaylist(db, ownerId, screenId, playlistId)
        db.insertOrThrow("playlist_items", null, playlistItemValues(ownerId, screenId, playlistId, item))
    }

    /** Replace an item's content/position, but only while its parent remains DRAFT. */
    fun updatePlaylistItem(
        ownerId: String,
        screenId: String,
        playlistId: String,
        oldPosition: Int,
        item: PlaylistItemMetadata,
    ) {
        requirePlaylistKeys(ownerId, screenId, playlistId)
        require(oldPosition >= 0)
        requirePlaylistItem(item)
        val db = database.writableDatabase
        requireDraftPlaylist(db, ownerId, screenId, playlistId)
        val changed = db.update(
            "playlist_items",
            playlistItemValues(ownerId, screenId, playlistId, item),
            "owner_id = ? AND screen_id = ? AND playlist_id = ? AND position = ?",
            arrayOf(ownerId, screenId, playlistId, oldPosition.toString()),
        )
        check(changed == 1) { "Playlist item not found for owner and screen" }
    }

    fun removePlaylistItem(ownerId: String, screenId: String, playlistId: String, position: Int) {
        requirePlaylistKeys(ownerId, screenId, playlistId)
        require(position >= 0)
        val db = database.writableDatabase
        requireDraftPlaylist(db, ownerId, screenId, playlistId)
        val removed = db.delete(
            "playlist_items",
            "owner_id = ? AND screen_id = ? AND playlist_id = ? AND position = ?",
            arrayOf(ownerId, screenId, playlistId, position.toString()),
        )
        check(removed == 1) { "Playlist item not found for owner and screen" }
    }

    /** Retires the active playlist for one owner and screen without deleting its assets. */
    fun deactivateActivePlaylist(ownerId: String, screenId: String) {
        requirePlaylistKeys(ownerId, screenId, "active-playlist")
        val db = database.writableDatabase
        db.beginTransaction()
        try {
            checkOwnerExists(db, ownerId)
            val retired = ContentValues().apply { put("state", PLAYLIST_RETIRED) }
            db.update(
                "playlists",
                retired,
                "owner_id = ? AND screen_id = ? AND state = ?",
                arrayOf(ownerId, screenId, PLAYLIST_ACTIVE),
            )
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    /** Returns the single ACTIVE playlist for an owner and screen, if one exists. */
    fun getActivePlaylist(ownerId: String, screenId: String): PlaylistRecord? {
        requirePlaylistKeys(ownerId, screenId, "active-playlist")
        val playlistId = database.readableDatabase.rawQuery(
            """SELECT playlist_id FROM playlists
                WHERE owner_id = ? AND screen_id = ? AND state = ?
                LIMIT 1""",
            arrayOf(ownerId, screenId, PLAYLIST_ACTIVE),
        ).use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        } ?: return null
        return getPlaylist(ownerId, screenId, playlistId)
    }

    fun getPlaylist(ownerId: String, screenId: String, playlistId: String): PlaylistRecord? {
        requirePlaylistKeys(ownerId, screenId, playlistId)
        val db = database.readableDatabase
        return db.rawQuery(
            """SELECT owner_id, screen_id, playlist_id, revision, manifest_sha256,
                state, generated_at, expires_at, created_at, activated_at
                FROM playlists
                WHERE owner_id = ? AND screen_id = ? AND playlist_id = ?""",
            arrayOf(ownerId, screenId, playlistId),
        ).use { cursor ->
            if (!cursor.moveToFirst()) null else PlaylistRecord(
                ownerId = cursor.getString(0),
                screenId = cursor.getString(1),
                playlistId = cursor.getString(2),
                revision = cursor.getLong(3),
                manifestSha256 = cursor.getString(4),
                state = cursor.getString(5),
                generatedAt = cursor.getString(6),
                expiresAt = cursor.nullableString(7),
                createdAt = cursor.getString(8),
                activatedAt = cursor.nullableString(9),
                items = getPlaylistItems(ownerId, screenId, playlistId),
            )
        }
    }

    fun getPlaylistItems(
        ownerId: String,
        screenId: String,
        playlistId: String,
    ): List<PlaylistItemRecord> {
        requirePlaylistKeys(ownerId, screenId, playlistId)
        return database.readableDatabase.rawQuery(
            """SELECT owner_id, screen_id, playlist_id, asset_id, position,
                is_required, duration_override_ms
                FROM playlist_items
                WHERE owner_id = ? AND screen_id = ? AND playlist_id = ?
                ORDER BY position ASC""",
            arrayOf(ownerId, screenId, playlistId),
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(
                        PlaylistItemRecord(
                            ownerId = cursor.getString(0),
                            screenId = cursor.getString(1),
                            playlistId = cursor.getString(2),
                            assetId = cursor.getString(3),
                            position = cursor.getInt(4),
                            isRequired = cursor.getInt(5) == 1,
                            durationOverrideMs = cursor.nullableLong(6),
                        )
                    )
                }
            }
        }
    }

    /**
     * Atomically retires the previous active playlist for this owner+screen,
     * transitions this DRAFT through READY, and activates it. Schema triggers
     * and the partial unique index remain enabled and authoritative.
     */
    fun activatePlaylist(
        ownerId: String,
        screenId: String,
        playlistId: String,
        activatedAt: String,
    ): PlaylistRecord {
        requirePlaylistKeys(ownerId, screenId, playlistId)
        require(activatedAt.isNotBlank())
        val db = database.writableDatabase
        db.beginTransaction()
        try {
            checkOwnerExists(db, ownerId)
            val state = getPlaylistState(db, ownerId, screenId, playlistId)
                ?: throw IllegalStateException("Playlist not found for owner and screen")
            check(state == PLAYLIST_DRAFT) { "Only a DRAFT playlist can be activated" }
            check(queryExists(
                db,
                """SELECT 1 FROM playlist_items
                    WHERE owner_id = ? AND screen_id = ? AND playlist_id = ? LIMIT 1""",
                arrayOf(ownerId, screenId, playlistId),
            )) { "Cannot activate an empty playlist" }

            val retire = ContentValues().apply { put("state", PLAYLIST_RETIRED) }
            db.update(
                "playlists",
                retire,
                "owner_id = ? AND screen_id = ? AND state = ?",
                arrayOf(ownerId, screenId, PLAYLIST_ACTIVE),
            )

            val ready = ContentValues().apply { put("state", PLAYLIST_READY) }
            val readyCount = db.update(
                "playlists",
                ready,
                "owner_id = ? AND screen_id = ? AND playlist_id = ? AND state = ?",
                arrayOf(ownerId, screenId, playlistId, PLAYLIST_DRAFT),
            )
            check(readyCount == 1) { "Playlist could not transition from DRAFT to READY" }

            val active = ContentValues().apply {
                put("state", PLAYLIST_ACTIVE)
                put("activated_at", activatedAt)
            }
            val activeCount = db.update(
                "playlists",
                active,
                "owner_id = ? AND screen_id = ? AND playlist_id = ? AND state = ?",
                arrayOf(ownerId, screenId, playlistId, PLAYLIST_READY),
            )
            check(activeCount == 1) { "Playlist could not transition from READY to ACTIVE" }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return requireNotNull(getPlaylist(ownerId, screenId, playlistId))
    }

    /**
     * Creates and activates a complete playlist as one SQLite transaction.
     * Nested repository transactions participate in this outer transaction, so
     * any validation, insert, or activation failure rolls back the whole change.
     */
    fun createAndActivatePlaylistAtomically(
        ownerId: String,
        screenId: String,
        playlistId: String,
        revision: Long,
        manifestSha256: String,
        generatedAt: String,
        expiresAt: String? = null,
        createdAt: String,
        activatedAt: String,
        items: List<PlaylistItemMetadata>,
    ): PlaylistRecord {
        require(items.isNotEmpty()) { "Cannot create an empty playlist" }
        require(items.map { it.assetId }.toSet().size == items.size) {
            "Playlist contains duplicate assetId values"
        }
        require(items.map { it.position }.toSet().size == items.size) {
            "Playlist contains duplicate position values"
        }
        require(items.all { it.position >= 0 }) { "Playlist positions must be non-negative" }

        val db = database.writableDatabase
        db.beginTransaction()
        var activated: PlaylistRecord? = null
        try {
            createDraftPlaylist(
                ownerId = ownerId,
                screenId = screenId,
                playlistId = playlistId,
                revision = revision,
                manifestSha256 = manifestSha256,
                generatedAt = generatedAt,
                createdAt = createdAt,
                expiresAt = expiresAt,
            )
            items.forEach { item ->
                addPlaylistItem(ownerId, screenId, playlistId, item)
            }
            activated = activatePlaylist(ownerId, screenId, playlistId, activatedAt)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return requireNotNull(activated)
    }

    private fun getPlaylistState(
        db: SQLiteDatabase,
        ownerId: String,
        screenId: String,
        playlistId: String,
    ): String? = db.rawQuery(
        "SELECT state FROM playlists WHERE owner_id = ? AND screen_id = ? AND playlist_id = ?",
        arrayOf(ownerId, screenId, playlistId),
    ).use { if (it.moveToFirst()) it.getString(0) else null }

    private fun requireDraftPlaylist(
        db: SQLiteDatabase,
        ownerId: String,
        screenId: String,
        playlistId: String,
    ) {
        val state = getPlaylistState(db, ownerId, screenId, playlistId)
            ?: throw IllegalStateException("Playlist not found for owner and screen")
        check(state == PLAYLIST_DRAFT) { "Playlist items can only be changed in DRAFT" }
    }

    private fun requirePlaylistKeys(ownerId: String, screenId: String, playlistId: String) {
        requireOwnerId(ownerId)
        requireIdentifier(screenId, "screenId")
        requireIdentifier(playlistId, "playlistId")
    }

    private fun requirePlaylistItem(item: PlaylistItemMetadata) {
        requireIdentifier(item.assetId, "assetId")
        require(item.position >= 0)
        require(item.durationOverrideMs == null || item.durationOverrideMs > 0)
    }

    private fun playlistItemValues(
        ownerId: String,
        screenId: String,
        playlistId: String,
        item: PlaylistItemMetadata,
    ) = ContentValues().apply {
        put("owner_id", ownerId)
        put("screen_id", screenId)
        put("playlist_id", playlistId)
        put("asset_id", item.assetId)
        put("position", item.position)
        put("is_required", if (item.isRequired) 1 else 0)
        putNullable("duration_override_ms", item.durationOverrideMs)
    }

    fun listAssets(ownerId: String): List<MediaAssetRecord> {
        requireOwnerId(ownerId)
        return database.readableDatabase.rawQuery(
            """SELECT a.owner_id, a.asset_id, a.sha256, a.mime_type, a.extension,
                a.byte_size, a.duration_ms, a.width_px, a.height_px, a.state,
                a.expires_at, a.created_at, a.verified_at, a.last_accessed_at, b.relative_path
                FROM media_assets a JOIN media_blobs b
                ON b.owner_id = a.owner_id AND b.sha256 = a.sha256
                WHERE a.owner_id = ? ORDER BY a.created_at DESC, a.asset_id ASC""",
            arrayOf(ownerId),
        ).use { cursor ->
            buildList { while (cursor.moveToNext()) add(cursor.toAssetRecord()) }
        }
    }

    fun assetExistsForAnotherOwner(ownerId: String, assetId: String): Boolean {
        requireOwnerId(ownerId)
        requireIdentifier(assetId, "assetId")
        return queryExists(database.readableDatabase,
            "SELECT 1 FROM media_assets WHERE asset_id = ? AND owner_id <> ? LIMIT 1",
            arrayOf(assetId, ownerId))
    }

    fun getAsset(ownerId: String, assetId: String): MediaAssetRecord? {
        requireOwnerId(ownerId)
        requireIdentifier(assetId, "assetId")
        return findAsset(database.readableDatabase, ownerId, assetId)
    }

    /**
     * Deletes one logical asset for its owner. The blob row is removed only
     * when no other asset in the same owner namespace references it. The
     * returned relative path is then eligible for file cleanup by a later layer.
     */
    fun deleteAsset(ownerId: String, assetId: String): AssetDeletionResult {
        requireOwnerId(ownerId)
        requireIdentifier(assetId, "assetId")
        val db = database.writableDatabase
        db.beginTransaction()
        try {
            checkOwnerExists(db, ownerId)
            val sha256 = db.rawQuery(
                "SELECT sha256 FROM media_assets WHERE owner_id = ? AND asset_id = ?",
                arrayOf(ownerId, assetId),
            ).use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
            if (sha256 == null) {
                val existsForAnotherOwner = queryExists(
                    db,
                    "SELECT 1 FROM media_assets WHERE asset_id = ? AND owner_id <> ? LIMIT 1",
                    arrayOf(assetId, ownerId),
                )
                throw MediaStorageException(
                    if (existsForAnotherOwner) {
                        MediaStorageException.Reason.ASSET_OWNER_MISMATCH
                    } else {
                        MediaStorageException.Reason.ASSET_NOT_FOUND
                    }
                )
            }

            // Surface protected playlist references as a stable domain error.
            // Keep the SQLite trigger as the final race-safe enforcement.
            val protectedByPlaylist = queryExists(
                db,
                """SELECT 1
                    FROM playlist_items pi
                    JOIN playlists p
                      ON p.owner_id = pi.owner_id
                     AND p.screen_id = pi.screen_id
                     AND p.playlist_id = pi.playlist_id
                    WHERE pi.owner_id = ?
                      AND pi.asset_id = ?
                      AND p.state IN (?, ?)
                    LIMIT 1""",
                arrayOf(ownerId, assetId, PLAYLIST_READY, PLAYLIST_ACTIVE),
            )
            if (protectedByPlaylist) {
                throw MediaStorageException(MediaStorageException.Reason.ASSET_IN_USE)
            }

            // Retired playlists are historical metadata, not active references.
            // Remove their item rows before deleting the asset to satisfy the
            // playlist_items foreign key while preserving all active/ready guards.
            db.delete(
                "playlist_items",
                """owner_id = ? AND asset_id = ? AND playlist_id IN (
                    SELECT playlist_id FROM playlists
                    WHERE owner_id = ? AND state = ?
                )""",
                arrayOf(ownerId, assetId, ownerId, PLAYLIST_RETIRED),
            )

            val removedAssetCount = db.delete(
                "media_assets",
                "owner_id = ? AND asset_id = ?",
                arrayOf(ownerId, assetId),
            )
            check(removedAssetCount == 1) { "Asset changed concurrently or is missing" }

            val blobStillReferenced = queryExists(
                db,
                "SELECT 1 FROM media_assets WHERE owner_id = ? AND sha256 = ? LIMIT 1",
                arrayOf(ownerId, sha256),
            )
            val blobRelativePath = if (blobStillReferenced) {
                null
            } else {
                val path = db.rawQuery(
                    "SELECT relative_path FROM media_blobs WHERE owner_id = ? AND sha256 = ?",
                    arrayOf(ownerId, sha256),
                ).use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                }
                val removedBlobCount = db.delete(
                    "media_blobs",
                    "owner_id = ? AND sha256 = ?",
                    arrayOf(ownerId, sha256),
                )
                check(removedBlobCount == 1) { "Unreferenced blob row is missing" }
                path
            }

            db.setTransactionSuccessful()
            return AssetDeletionResult(
                assetDeleted = true,
                blobDeleted = !blobStillReferenced,
                blobStillReferenced = blobStillReferenced,
                blobRelativePath = blobRelativePath,
            )
        } finally {
            db.endTransaction()
        }
    }

    fun getWriteSession(ownerId: String, writeSessionId: String): WriteSessionRecord? {
        requireOwnerId(ownerId)
        requireIdentifier(writeSessionId, "writeSessionId")
        return getWriteSession(database.readableDatabase, ownerId, writeSessionId)
    }

    private fun checkOwnerExists(db: SQLiteDatabase, ownerId: String) {
        check(queryExists(db, "SELECT 1 FROM cache_owners WHERE owner_id = ?", arrayOf(ownerId))) {
            "Owner is not registered"
        }
    }

    private fun findBlob(db: SQLiteDatabase, ownerId: String, sha256: String): BlobRecord? =
        db.rawQuery(
            "SELECT byte_size, relative_path FROM media_blobs WHERE owner_id = ? AND sha256 = ?",
            arrayOf(ownerId, sha256),
        ).use { cursor ->
            if (!cursor.moveToFirst()) null else BlobRecord(cursor.getLong(0), cursor.getString(1))
        }

    private fun findAsset(db: SQLiteDatabase, ownerId: String, assetId: String): MediaAssetRecord? =
        db.rawQuery(
            """SELECT a.owner_id, a.asset_id, a.sha256, a.mime_type, a.extension,
                a.byte_size, a.duration_ms, a.width_px, a.height_px, a.state,
                a.expires_at, a.created_at, a.verified_at, a.last_accessed_at, b.relative_path
                FROM media_assets a
                JOIN media_blobs b ON b.owner_id = a.owner_id AND b.sha256 = a.sha256
                WHERE a.owner_id = ? AND a.asset_id = ?""",
            arrayOf(ownerId, assetId),
        ).use { cursor -> if (!cursor.moveToFirst()) null else cursor.toAssetRecord() }

    private fun getWriteSession(db: SQLiteDatabase, ownerId: String, sessionId: String): WriteSessionRecord? =
        db.rawQuery(
            """SELECT owner_id, write_session_id, asset_id, staging_relative_path,
                expected_sha256, expected_byte_size, actual_byte_size, state, created_at, updated_at
                FROM media_write_sessions WHERE owner_id = ? AND write_session_id = ?""",
            arrayOf(ownerId, sessionId),
        ).use { cursor ->
            if (!cursor.moveToFirst()) null else WriteSessionRecord(
                ownerId = cursor.getString(0),
                writeSessionId = cursor.getString(1),
                assetId = cursor.getString(2),
                stagingRelativePath = cursor.getString(3),
                expectedSha256 = cursor.nullableString(4),
                expectedByteSize = cursor.nullableLong(5),
                actualByteSize = cursor.getLong(6),
                state = cursor.getString(7),
                createdAt = cursor.getString(8),
                updatedAt = cursor.getString(9),
            )
        }

    private fun Cursor.toAssetRecord() = MediaAssetRecord(
        ownerId = getString(0),
        assetId = getString(1),
        sha256 = getString(2),
        mimeType = getString(3),
        extension = getString(4),
        byteSize = getLong(5),
        durationMs = nullableLong(6),
        widthPx = nullableInt(7),
        heightPx = nullableInt(8),
        state = getString(9),
        expiresAt = nullableString(10),
        createdAt = getString(11),
        verifiedAt = nullableString(12),
        lastAccessedAt = nullableString(13),
        blobRelativePath = getString(14),
    )

    private fun Cursor.nullableString(index: Int): String? =
        if (isNull(index)) null else getString(index)

    private fun Cursor.nullableLong(index: Int): Long? =
        if (isNull(index)) null else getLong(index)

    private fun Cursor.nullableInt(index: Int): Int? =
        if (isNull(index)) null else getInt(index)

    private fun queryExists(db: SQLiteDatabase, sql: String, args: Array<String>) =
        db.rawQuery(sql, args).use { it.moveToFirst() }

    private fun ContentValues.putNullable(key: String, value: String?) {
        if (value == null) putNull(key) else put(key, value)
    }

    private fun ContentValues.putNullable(key: String, value: Long?) {
        if (value == null) putNull(key) else put(key, value)
    }

    private fun ContentValues.putNullable(key: String, value: Int?) {
        if (value == null) putNull(key) else put(key, value)
    }

    private fun requireOwnerId(value: String) {
        require(value.length in 1..160) { "Invalid owner id" }
    }

    private fun requireIdentifier(value: String, field: String) {
        require(value.isNotBlank() && value.length <= 200 && !value.contains('/') && !value.contains('\\')) {
            "Invalid $field"
        }
    }

    private fun requireRelativePath(value: String) {
        require(value.isNotBlank() && !value.startsWith('/') && !value.contains("..") &&
            !value.contains('\\') && value.length <= 1024) { "Invalid relative path" }
    }

    private fun requireSha(value: String) {
        require(SHA256_PATTERN.matches(value)) { "Invalid SHA-256" }
    }

    private fun requireShaOrNull(value: String?) {
        if (value != null) requireSha(value)
    }

    private fun isAllowedTransition(old: String, new: String) = old == new || when (old) {
        SESSION_OPEN -> new in setOf(SESSION_VERIFYING, SESSION_ABORTED, SESSION_FAILED)
        SESSION_VERIFYING -> new in setOf(SESSION_COMMITTED, SESSION_ABORTED, SESSION_FAILED)
        else -> false
    }

    private data class BlobRecord(val byteSize: Long, val relativePath: String)

    companion object {
        private const val MAX_MEDIA_BYTES = 104857600L
        private val SHA256_PATTERN = Regex("^[0-9a-f]{64}$")
        private const val SESSION_OPEN = "OPEN"
        private const val SESSION_VERIFYING = "VERIFYING"
        private const val SESSION_COMMITTED = "COMMITTED"
        private const val SESSION_ABORTED = "ABORTED"
        private const val SESSION_FAILED = "FAILED"
        private const val ASSET_VERIFIED = "VERIFIED"
        private const val PLAYLIST_DRAFT = "DRAFT"
        private const val PLAYLIST_READY = "READY"
        private const val PLAYLIST_ACTIVE = "ACTIVE"
        private const val PLAYLIST_RETIRED = "RETIRED"
        private val SESSION_STATES = setOf(
            SESSION_OPEN, SESSION_VERIFYING, SESSION_COMMITTED, SESSION_ABORTED, SESSION_FAILED
        )
    }
}

data class BlobMetadata(
    val sha256: String,
    val byteSize: Long,
    val relativePath: String,
    val createdAt: String,
    val verifiedAt: String,
)

data class AssetMetadata(
    val assetId: String,
    val sha256: String,
    val mimeType: String,
    val extension: String,
    val byteSize: Long,
    val durationMs: Long? = null,
    val widthPx: Int? = null,
    val heightPx: Int? = null,
    val expiresAt: String? = null,
    val createdAt: String,
    val verifiedAt: String,
    val lastAccessedAt: String? = null,
)

data class WriteSessionRecord(
    val ownerId: String,
    val writeSessionId: String,
    val assetId: String,
    val stagingRelativePath: String,
    val expectedSha256: String?,
    val expectedByteSize: Long?,
    val actualByteSize: Long,
    val state: String,
    val createdAt: String,
    val updatedAt: String,
)

data class MediaAssetRecord(
    val ownerId: String,
    val assetId: String,
    val sha256: String,
    val mimeType: String,
    val extension: String,
    val byteSize: Long,
    val durationMs: Long?,
    val widthPx: Int?,
    val heightPx: Int?,
    val state: String,
    val expiresAt: String?,
    val createdAt: String,
    val verifiedAt: String?,
    val lastAccessedAt: String?,
    val blobRelativePath: String,
)

/** Database outcome for deleting one owner-scoped logical asset. */
data class AssetDeletionResult(
    val assetDeleted: Boolean,
    val blobDeleted: Boolean,
    val blobStillReferenced: Boolean,
    /** Non-null only when the blob row was deleted; a later layer may unlink this path. */
    val blobRelativePath: String?,
)

data class PlaylistItemMetadata(
    val assetId: String,
    val position: Int,
    val isRequired: Boolean = true,
    val durationOverrideMs: Long? = null,
)

data class PlaylistRecord(
    val ownerId: String,
    val screenId: String,
    val playlistId: String,
    val revision: Long,
    val manifestSha256: String,
    val state: String,
    val generatedAt: String,
    val expiresAt: String?,
    val createdAt: String,
    val activatedAt: String?,
    val items: List<PlaylistItemRecord>,
)

data class PlaylistItemRecord(
    val ownerId: String,
    val screenId: String,
    val playlistId: String,
    val assetId: String,
    val position: Int,
    val isRequired: Boolean,
    val durationOverrideMs: Long?,
)
