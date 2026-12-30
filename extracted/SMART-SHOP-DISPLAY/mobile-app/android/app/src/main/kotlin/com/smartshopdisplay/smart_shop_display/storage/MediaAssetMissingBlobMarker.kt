package com.smartshopdisplay.smart_shop_display.storage

import android.database.sqlite.SQLiteDatabase
import java.io.File

/**
 * Marks metadata assets whose registered blob file is missing.
 *
 * It never deletes rows or files, does not expose a channel, and is not invoked
 * from application startup. All changes are limited to media_assets.state.
 */
internal class MediaAssetMissingBlobMarker(
    private val database: MediaCacheDatabase,
    private val appPrivateRoot: File,
) {
    data class AssetFinding(
        val ownerId: String,
        val assetId: String,
        val sha256: String,
        val relativePath: String,
    )

    data class Report(
        val newlyMarked: List<AssetFinding>,
        val alreadyMarked: List<AssetFinding>,
    ) {
        val newlyMarkedCount: Int get() = newlyMarked.size
        val alreadyMarkedCount: Int get() = alreadyMarked.size
        val totalMissingCount: Int get() = newlyMarkedCount + alreadyMarkedCount
    }

    private data class AssetRow(
        val ownerId: String,
        val assetId: String,
        val sha256: String,
        val state: String,
        val relativePath: String,
    )

    /**
     * Repeated calls are idempotent: ERROR assets remain ERROR and are reported
     * as already marked. Missing shared blobs are evaluated per logical asset.
     */
    fun markMissingBlobAssets(): Report {
        val db = database.writableDatabase
        val missing = readAssets(db).filter { row ->
            !resolveBlob(row).isFile
        }
        val newlyMarked = mutableListOf<AssetFinding>()
        val alreadyMarked = mutableListOf<AssetFinding>()

        db.beginTransaction()
        try {
            missing.forEach { row ->
                val finding = row.toFinding()
                if (row.state == ASSET_ERROR) {
                    alreadyMarked += finding
                } else {
                    val values = android.content.ContentValues().apply {
                        put("state", ASSET_ERROR)
                    }
                    val changed = db.update(
                        "media_assets",
                        values,
                        "owner_id = ? AND asset_id = ? AND state = ?",
                        arrayOf(row.ownerId, row.assetId, row.state),
                    )
                    check(changed == 1) {
                        "Asset state changed concurrently: ${row.ownerId}/${row.assetId}"
                    }
                    newlyMarked += finding
                }
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }

        return Report(
            newlyMarked = newlyMarked.sortedWith(compareBy({ it.ownerId }, { it.assetId })),
            alreadyMarked = alreadyMarked.sortedWith(compareBy({ it.ownerId }, { it.assetId })),
        )
    }

    private fun readAssets(db: SQLiteDatabase): List<AssetRow> =
        db.rawQuery(
            """SELECT a.owner_id, a.asset_id, a.sha256, a.state, b.relative_path
               FROM media_assets a
               JOIN media_blobs b
                 ON b.owner_id = a.owner_id AND b.sha256 = a.sha256
               ORDER BY a.owner_id, a.asset_id""",
            null,
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(
                        AssetRow(
                            ownerId = cursor.getString(0),
                            assetId = cursor.getString(1),
                            sha256 = cursor.getString(2),
                            state = cursor.getString(3),
                            relativePath = cursor.getString(4),
                        )
                    )
                }
            }
        }

    private fun resolveBlob(row: AssetRow): File {
        require(row.ownerId.matches(OWNER_PATTERN)) {
            "Invalid owner namespace in asset metadata"
        }
        require(
            row.relativePath.isNotBlank() &&
                !row.relativePath.startsWith('/') &&
                !row.relativePath.contains("..") &&
                !row.relativePath.contains('\\')
        ) { "Invalid blob path in asset metadata" }
        require(row.relativePath.startsWith("$OWNERS_PATH/${row.ownerId}/blobs/")) {
            "Blob path does not belong to asset owner"
        }

        val root = appPrivateRoot.canonicalFile
        val target = File(root, row.relativePath).canonicalFile
        val prefix = root.path.trimEnd(File.separatorChar) + File.separator
        require(target.path.startsWith(prefix)) { "Blob path escapes app-private root" }
        return target
    }

    private fun AssetRow.toFinding() = AssetFinding(
        ownerId = ownerId,
        assetId = assetId,
        sha256 = sha256,
        relativePath = relativePath,
    )

    private companion object {
        const val ASSET_ERROR = "ERROR"
        const val OWNERS_PATH = "media-cache/v1/owners"
        val OWNER_PATTERN = Regex("^[A-Za-z0-9_-]{1,64}$")
    }
}
