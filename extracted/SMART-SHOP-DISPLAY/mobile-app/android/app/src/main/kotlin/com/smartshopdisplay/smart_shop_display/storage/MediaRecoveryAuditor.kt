package com.smartshopdisplay.smart_shop_display.storage

import android.database.sqlite.SQLiteDatabase
import java.io.File

/**
 * Read-only inventory for a future Recovery workflow.
 *
 * This class never repairs metadata or changes filesystem entries. It only queries
 * the existing metadata database and inspects the cache directory tree.
 */
class MediaRecoveryAuditor(
    private val database: MediaCacheDatabase,
    private val appPrivateRoot: File,
) {
    data class Finding(val ownerId: String, val id: String, val relativePath: String)

    data class Report(
        val incompleteWritesWithStaging: List<Finding>,
        val publishedBlobsNotRegistered: List<Finding>,
        val registeredAssetsWithMissingFile: List<Finding>,
        val committedSessionsWithStaging: List<Finding>,
    ) {
        val counts: Map<String, Int>
            get() = linkedMapOf(
                "incompleteWritesWithStaging" to incompleteWritesWithStaging.size,
                "publishedBlobsNotRegistered" to publishedBlobsNotRegistered.size,
                "registeredAssetsWithMissingFile" to registeredAssetsWithMissingFile.size,
                "committedSessionsWithStaging" to committedSessionsWithStaging.size,
            )

        val isClean: Boolean get() = counts.values.all { it == 0 }
    }

    private data class SessionRow(
        val owner: String, val id: String, val state: String, val stagingPath: String
    )
    private data class BlobRow(
        val owner: String, val sha: String, val relativePath: String
    )
    private data class AssetRow(
        val owner: String, val id: String, val relativePath: String
    )

    /** Produces the same report on repeated calls when underlying state is unchanged. */
    fun audit(): Report {
        val db = database.readableDatabase
        val sessions = readSessions(db)
        val blobs = readBlobs(db)
        val assets = readAssets(db)

        val registeredBlobPaths = blobs.map { key(it.owner, it.relativePath) }.toSet()
        val incomplete = sessions.filter {
            it.state in INCOMPLETE_STATES && resolve(it.owner, it.stagingPath).isFile
        }.map { Finding(it.owner, it.id, it.stagingPath) }

        val publishedUnregistered = discoverPublishedBlobs()
            .filter { key(it.ownerId, it.relativePath) !in registeredBlobPaths }

        val missingAssets = assets.filter {
            !resolve(it.owner, it.relativePath).isFile
        }.map { Finding(it.owner, it.id, it.relativePath) }

        val committedStaging = sessions.filter {
            it.state == COMMITTED && resolve(it.owner, it.stagingPath).exists()
        }.map { Finding(it.owner, it.id, it.stagingPath) }

        return Report(
            incompleteWritesWithStaging = incomplete.sortedBy { key(it.ownerId, it.id) },
            publishedBlobsNotRegistered = publishedUnregistered.sortedBy { key(it.ownerId, it.relativePath) },
            registeredAssetsWithMissingFile = missingAssets.sortedBy { key(it.ownerId, it.id) },
            committedSessionsWithStaging = committedStaging.sortedBy { key(it.ownerId, it.id) },
        )
    }

    private fun readSessions(db: SQLiteDatabase): List<SessionRow> =
        db.rawQuery(
            """SELECT owner_id, write_session_id, state, staging_relative_path
               FROM media_write_sessions ORDER BY owner_id, write_session_id""",
            null,
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) add(
                    SessionRow(cursor.getString(0), cursor.getString(1),
                        cursor.getString(2), cursor.getString(3))
                )
            }
        }

    private fun readBlobs(db: SQLiteDatabase): List<BlobRow> =
        db.rawQuery(
            "SELECT owner_id, sha256, relative_path FROM media_blobs ORDER BY owner_id, sha256",
            null,
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) add(
                    BlobRow(cursor.getString(0), cursor.getString(1), cursor.getString(2))
                )
            }
        }

    private fun readAssets(db: SQLiteDatabase): List<AssetRow> =
        db.rawQuery(
            """SELECT a.owner_id, a.asset_id, b.relative_path
               FROM media_assets a
               JOIN media_blobs b ON b.owner_id = a.owner_id AND b.sha256 = a.sha256
               ORDER BY a.owner_id, a.asset_id""",
            null,
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) add(
                    AssetRow(cursor.getString(0), cursor.getString(1), cursor.getString(2))
                )
            }
        }

    private fun discoverPublishedBlobs(): List<Finding> {
        val owners = File(appPrivateRoot, CACHE_OWNERS_PATH)
        val ownerDirectories = owners.listFiles()?.filter { it.isDirectory }.orEmpty()
        return buildList {
            ownerDirectories.sortedBy { it.name }.forEach { ownerDirectory ->
                val blobsDirectory = File(ownerDirectory, BLOBS_DIRECTORY)
                blobsDirectory.walkTopDown().filter { it.isFile }.sortedBy { it.path }.forEach { file ->
                    val relative = relativePath(file) ?: return@forEach
                    add(Finding(ownerDirectory.name, file.name, relative))
                }
            }
        }
    }

    private fun resolve(owner: String, relativePath: String): File {
        require(owner.matches(OWNER_PATTERN)) { "Invalid owner namespace in Recovery metadata" }
        require(relativePath.isNotBlank() && !relativePath.startsWith("/") &&
            !relativePath.contains("..") && !relativePath.contains('\\')) {
            "Invalid relative path in Recovery metadata"
        }
        val root = appPrivateRoot.canonicalFile
        val target = File(root, relativePath).canonicalFile
        val prefix = root.path.trimEnd(File.separatorChar) + File.separator
        require(target.path.startsWith(prefix)) { "Recovery path escapes cache root" }
        require(relativePath.startsWith("media-cache/v1/owners/$owner/")) {
            "Recovery path does not belong to its owner"
        }
        return target
    }

    private fun relativePath(file: File): String? {
        val root = appPrivateRoot.canonicalFile
        val canonical = file.canonicalFile
        val prefix = root.path.trimEnd(File.separatorChar) + File.separator
        if (!canonical.path.startsWith(prefix)) return null
        return canonical.path.removePrefix(prefix).replace(File.separatorChar, '/')
    }

    private fun key(owner: String, value: String) = "$owner\u0000$value"

    private companion object {
        const val CACHE_OWNERS_PATH = "media-cache/v1/owners"
        const val BLOBS_DIRECTORY = "blobs"
        const val COMMITTED = "COMMITTED"
        val INCOMPLETE_STATES = setOf("OPEN", "VERIFYING", "ABORTED", "FAILED")
        val OWNER_PATTERN = Regex("^[A-Za-z0-9_-]{1,64}$")
    }
}
