package com.smartshopdisplay.smart_shop_display.storage

import android.database.sqlite.SQLiteDatabase
import java.io.File

/**
 * Removes only old published blob files that have no matching Repository row.
 *
 * This is an internal Recovery operation. It is not exposed through a MethodChannel
 * and is not invoked by application startup. Write sessions, staging files, assets,
 * and registered blobs are outside its deletion scope.
 */
internal class MediaOrphanBlobCleaner(
    private val database: MediaCacheDatabase,
    private val appPrivateRoot: File,
    private val deleteBlobFile: (File) -> Boolean = { it.delete() },
) {
    data class Finding(
        val ownerId: String,
        val relativePath: String,
        val fileModifiedAtMillis: Long,
        val ageMillis: Long,
    )

    data class Failure(
        val ownerId: String,
        val relativePath: String,
        val reason: String,
    )

    data class Report(
        val deleted: List<Finding>,
        val retainedForAge: List<Finding>,
        val registeredPreserved: Int,
        val failures: List<Failure>,
    ) {
        val deletedCount: Int get() = deleted.size
        val retainedForAgeCount: Int get() = retainedForAge.size
        val failedCount: Int get() = failures.size
    }

    private data class Candidate(
        val ownerId: String,
        val file: File,
        val relativePath: String,
    )

    /**
     * minimumAgeMillis is deliberately mandatory: callers must choose a retention
     * window. A per-file SQLite transaction rechecks Repository registration before
     * unlinking, preventing a concurrent metadata commit from racing the check.
     */
    fun clean(
        minimumAgeMillis: Long,
        nowMillis: Long = System.currentTimeMillis(),
    ): Report {
        require(minimumAgeMillis >= 0L) { "minimumAgeMillis must not be negative" }
        val candidates = discoverBlobFiles()
        val deleted = mutableListOf<Finding>()
        val retainedForAge = mutableListOf<Finding>()
        val failures = mutableListOf<Failure>()
        var registeredPreserved = 0
        val db = database.writableDatabase

        candidates.forEach { candidate ->
            try {
                db.beginTransaction()
                try {
                    if (isRegistered(db, candidate.ownerId, candidate.relativePath)) {
                        registeredPreserved++
                        db.setTransactionSuccessful()
                        return@forEach
                    }

                    // A file may disappear between discovery and this check. That is
                    // already-cleaned state, so it is a successful idempotent no-op.
                    if (!candidate.file.exists()) {
                        db.setTransactionSuccessful()
                        return@forEach
                    }
                    if (!candidate.file.isFile) {
                        failures += Failure(
                            candidate.ownerId,
                            candidate.relativePath,
                            "Blob candidate is not a regular file",
                        )
                        db.setTransactionSuccessful()
                        return@forEach
                    }

                    val modifiedAt = candidate.file.lastModified()
                    val age = if (modifiedAt <= 0L || modifiedAt > nowMillis) {
                        -1L
                    } else {
                        nowMillis - modifiedAt
                    }
                    val finding = Finding(
                        ownerId = candidate.ownerId,
                        relativePath = candidate.relativePath,
                        fileModifiedAtMillis = modifiedAt,
                        ageMillis = age,
                    )

                    // Unknown timestamps and future-dated files are conservatively
                    // retained rather than treated as old.
                    if (age < minimumAgeMillis) {
                        retainedForAge += finding
                        db.setTransactionSuccessful()
                        return@forEach
                    }

                    val deleteReturned = deleteBlobFile(candidate.file)
                    if (candidate.file.exists()) {
                        failures += Failure(
                            candidate.ownerId,
                            candidate.relativePath,
                            if (deleteReturned) {
                                "Blob file still exists after deletion"
                            } else {
                                "Blob file deletion returned false"
                            },
                        )
                    } else {
                        deleted += finding
                    }
                    db.setTransactionSuccessful()
                } finally {
                    db.endTransaction()
                }
            } catch (error: Exception) {
                failures += Failure(
                    candidate.ownerId,
                    candidate.relativePath,
                    error.message ?: "Unexpected orphan-blob cleanup failure",
                )
            }
        }

        return Report(
            deleted = deleted.sortedBy { it.relativePath },
            retainedForAge = retainedForAge.sortedBy { it.relativePath },
            registeredPreserved = registeredPreserved,
            failures = failures.toList(),
        )
    }

    private fun isRegistered(
        db: SQLiteDatabase,
        ownerId: String,
        relativePath: String,
    ): Boolean = db.rawQuery(
        "SELECT 1 FROM media_blobs WHERE owner_id = ? AND relative_path = ? LIMIT 1",
        arrayOf(ownerId, relativePath),
    ).use { it.moveToFirst() }

    private fun discoverBlobFiles(): List<Candidate> {
        val root = appPrivateRoot.canonicalFile
        val ownersDirectory = File(root, OWNERS_PATH).canonicalFile
        require(isInside(root, ownersDirectory)) { "Blob owners directory escapes private root" }

        return buildList {
            ownersDirectory.listFiles()?.filter { it.isDirectory }?.sortedBy { it.name }
                .orEmpty().forEach { ownerDirectory ->
                    if (!ownerDirectory.name.matches(OWNER_PATTERN)) return@forEach
                    val canonicalOwner = ownerDirectory.canonicalFile
                    // Do not follow an owner-directory symlink outside the cache namespace.
                    if (!isInside(ownersDirectory, canonicalOwner)) return@forEach
                    val blobsDirectory = File(canonicalOwner, BLOBS_DIRECTORY).canonicalFile
                    if (!blobsDirectory.exists() || !blobsDirectory.isDirectory) return@forEach
                    if (!isInside(canonicalOwner, blobsDirectory)) return@forEach

                    blobsDirectory.walkTopDown().filter { it.isFile }.forEach { file ->
                        val canonical = file.canonicalFile
                        if (!isInside(blobsDirectory, canonical)) return@forEach
                        val relative = canonical.relativeTo(root).invariantSeparatorsPath
                        if (!relative.startsWith("$OWNERS_PATH/${ownerDirectory.name}/$BLOBS_DIRECTORY/")) {
                            return@forEach
                        }
                        add(Candidate(ownerDirectory.name, canonical, relative))
                    }
                }
        }.sortedWith(compareBy<Candidate>({ it.ownerId }, { it.relativePath }))
    }

    private fun isInside(parent: File, child: File): Boolean {
        val prefix = parent.path.trimEnd(File.separatorChar) + File.separator
        return child.path.startsWith(prefix)
    }

    private companion object {
        const val OWNERS_PATH = "media-cache/v1/owners"
        const val BLOBS_DIRECTORY = "blobs"
        val OWNER_PATTERN = Regex("^[A-Za-z0-9_-]{1,64}$")
    }
}
