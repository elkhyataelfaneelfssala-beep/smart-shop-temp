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

    fun getAsset(ownerId: String, assetId: String): MediaAssetRecord? {
        requireOwnerId(ownerId)
        requireIdentifier(assetId, "assetId")
        return findAsset(database.readableDatabase, ownerId, assetId)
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
