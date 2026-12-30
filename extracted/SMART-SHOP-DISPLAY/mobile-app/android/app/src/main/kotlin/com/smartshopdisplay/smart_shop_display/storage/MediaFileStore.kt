package com.smartshopdisplay.smart_shop_display.storage

import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.UUID

/** Opaque, owner-relative result of a verified content-addressed publication. */
data class PublishedMediaBlob(
    val sha256: String,
    val byteSize: Long,
    val mimeType: String,
    val extension: String,
    val relativePath: String,
    val reusedExisting: Boolean,
)

/** Testable errno carrier; Android ErrnoException remains the production source. */
internal interface ErrnoCodeCarrier {
    val errnoCode: Int
}

/**
 * Filesystem primitives are injectable for local JVM tests. link() must be an atomic,
 * same-filesystem, no-replace hard-link operation and return false only for EEXIST.
 */
interface AtomicMediaFileOperations {
    @Throws(IOException::class)
    fun linkNoReplace(source: File, destination: File): Boolean
    @Throws(IOException::class)
    fun unlink(file: File)
    /**
     * Atomically moves source to destination without replacing an existing destination.
     * Returns false only when destination already exists.
     */
    @Throws(IOException::class)
    fun renameNoReplace(source: File, destination: File): Boolean {
        throw IOException("No-replace rename is unavailable")
    }
    @Throws(IOException::class)
    /** Returns true only when directory fsync completed; false means unsupported. */
    fun syncDirectory(directory: File): Boolean
}

/** Android implementation: link(2) is atomic and fails with EEXIST rather than replacing. */
object AndroidAtomicMediaFileOperations : AtomicMediaFileOperations {
    override fun linkNoReplace(source: File, destination: File): Boolean {
        try {
            Os.link(source.absolutePath, destination.absolutePath)
            return true
        } catch (error: ErrnoException) {
            if (error.errno == OsConstants.EEXIST) return false
            throw IOException("Atomic media placement failed", error)
        }
    }

    override fun unlink(file: File) {
        // File.delete() removes the directory entry itself (including a symlink), without
        // following it. Check the result so a failed cleanup is never silently accepted.
        if (!file.delete() && file.exists()) {
            throw IOException("Media file deletion failed")
        }
    }

    override fun renameNoReplace(source: File, destination: File): Boolean {
        // Reserve the destination with O_EXCL semantics before rename(2). Since the
        // destination is in the app-private blob directory, the reservation prevents
        // an existing blob from being overwritten while rename atomically replaces
        // only the placeholder created by this call.
        if (!destination.createNewFile()) return false
        try {
            Os.rename(source.absolutePath, destination.absolutePath)
            return true
        } catch (error: ErrnoException) {
            removeRenameReservation(destination, error)
            throw IOException("Atomic media rename failed", error)
        } catch (error: IOException) {
            removeRenameReservation(destination, error)
            throw error
        }
    }

    private fun removeRenameReservation(destination: File, failure: Throwable) {
        try {
            if (!destination.delete() && destination.exists()) {
                failure.addSuppressed(IOException("Unable to remove reserved media destination"))
            }
        } catch (cleanup: SecurityException) {
            failure.addSuppressed(IOException("Unable to remove reserved media destination", cleanup))
        }
    }

    override fun syncDirectory(directory: File): Boolean {
        var descriptor: java.io.FileDescriptor? = null
        try {
            // O_RDONLY directory open is supported on Android API levels without O_DIRECTORY.
            descriptor = Os.open(directory.absolutePath, OsConstants.O_RDONLY, 0)
            Os.fsync(descriptor)
            return true
        } catch (error: ErrnoException) {
            // EINVAL/EBADF indicate that this filesystem/runtime does not support
            // fsync on directory descriptors. Report unsupported, not successful.
            if (error.errno == OsConstants.EINVAL || error.errno == OsConstants.EBADF) {
                return false
            }
            throw IOException("Media directory synchronization failed", error)
        } finally {
            if (descriptor != null) {
                try { Os.close(descriptor) } catch (_: ErrnoException) { /* best effort */ }
            }
        }
    }
}

/**
 * Creates owner-isolated staging files and publishes only fully verified, synchronized
 * payloads into content-addressed blobs. Final placement uses same-filesystem hard links
 * (atomic and no-replace); staging and blobs share the documented owner cache volume.
 */
class MediaFileStore(
    private val appPrivateRoot: File,
    private val maxBytes: Long = MediaSha256Verifier.MAX_MEDIA_BYTES,
    private val sessionIdGenerator: () -> String = { UUID.randomUUID().toString() },
    private val fileOperations: AtomicMediaFileOperations = AndroidAtomicMediaFileOperations,
    private val verifier: MediaSha256Verifier = MediaSha256Verifier(maxBytes),
) {
    init { require(maxBytes > 0L) { "maxBytes must be positive" } }

    /** Resolves only a regular, non-symlink file within the requested owner's cache. */
    fun resolveExistingAssetFile(ownerNamespace: String, relativePath: String): File {
        if (!Regex("^[A-Za-z0-9_-]{1,64}$").matches(ownerNamespace) ||
            relativePath.isBlank() || relativePath.startsWith("/") ||
            relativePath.contains('\\') || relativePath.split('/').any { it.isBlank() || it == "." || it == ".." }) {
            throw MediaStorageException(MediaStorageException.Reason.PATH_TRAVERSAL)
        }
        val root = appPrivateRoot.canonicalFile
        val owner = File(root, "media-cache/v1/owners/$ownerNamespace").canonicalFile
        val ownerPrefix = root.path.trimEnd(File.separatorChar) + File.separator
        if (!owner.path.startsWith(ownerPrefix) || !owner.isDirectory) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }
        val candidate = File(root, relativePath)
        val canonical = candidate.canonicalFile
        val ownerRoot = File(owner, "blobs").canonicalFile
        val blobPrefix = ownerRoot.path.trimEnd(File.separatorChar) + File.separator
        if (!canonical.path.startsWith(blobPrefix) || !candidate.isFile ||
            candidate.canonicalPath != candidate.absolutePath) {
            throw MediaStorageException(MediaStorageException.Reason.ASSET_FILE_MISSING)
        }
        return canonical
    }

    /**
     * Deletes a blob only when its repository-provided relative path resolves to a
     * regular file directly inside this owner's blob tree. A missing file is already
     * clean; filesystem errors are reported as false for Recovery to retry.
     */
    @Synchronized
    fun deleteBlobFile(ownerNamespace: String, relativePath: String): Boolean {
        if (!Regex("^[A-Za-z0-9_-]{1,64}$").matches(ownerNamespace) ||
            relativePath.isBlank() || relativePath.startsWith("/") ||
            relativePath.contains('\\') ||
            relativePath.split('/').any { it.isBlank() || it == "." || it == ".." }) {
            throw MediaStorageException(MediaStorageException.Reason.PATH_TRAVERSAL)
        }
        val root = appPrivateRoot.canonicalFile
        val owner = File(root, "media-cache/v1/owners/$ownerNamespace").canonicalFile
        val rootPrefix = root.path.trimEnd(File.separatorChar) + File.separator
        if (!owner.path.startsWith(rootPrefix) || !owner.isDirectory) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }
        val ownerPrefix = owner.path.trimEnd(File.separatorChar) + File.separator
        val blobs = File(owner, "blobs").canonicalFile
        if (!blobs.path.startsWith(ownerPrefix) || !blobs.isDirectory) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }
        val blobsPrefix = blobs.path.trimEnd(File.separatorChar) + File.separator
        val candidate = File(root, relativePath)
        val canonical = candidate.canonicalFile
        if (!canonical.path.startsWith(blobsPrefix) ||
            candidate.canonicalPath != candidate.absolutePath) {
            throw MediaStorageException(MediaStorageException.Reason.PATH_TRAVERSAL)
        }
        if (!candidate.exists()) return true
        if (!candidate.isFile) {
            throw MediaStorageException(MediaStorageException.Reason.PATH_TRAVERSAL)
        }
        return try {
            fileOperations.unlink(candidate)
            !candidate.exists()
        } catch (_: IOException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    @Synchronized
    fun beginWrite(ownerNamespace: String, expectedBytes: Long): MediaWriteSession {
        if (expectedBytes <= 0L || expectedBytes > maxBytes ||
            expectedBytes > MediaSha256Verifier.MAX_MEDIA_BYTES
        ) {
            throw MediaStorageException(MediaStorageException.Reason.INVALID_EXPECTED_METADATA)
        }

        MediaCachePaths(appPrivateRoot).ensureOwnerLayout(ownerNamespace)
        val root = appPrivateRoot.canonicalFile
        val owner = File(root, "media-cache/v1/owners/$ownerNamespace").canonicalFile
        val staging = File(owner, "staging").canonicalFile
        val prefix = root.path.trimEnd(File.separatorChar) + File.separator
        if (!staging.path.startsWith(prefix) || !staging.isDirectory) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }

        val id = sessionIdGenerator()
        if (!SESSION_ID_PATTERN.matches(id)) {
            throw MediaStorageException(MediaStorageException.Reason.INVALID_SESSION_ID)
        }
        val file = File(staging, "$id.part")
        try {
            if (!file.createNewFile()) {
                throw MediaStorageException(MediaStorageException.Reason.SESSION_ALREADY_EXISTS)
            }
            return MediaWriteSession(
                id, ownerNamespace, expectedBytes, file, FileOutputStream(file, false), maxBytes
            )
        } catch (error: MediaStorageException) {
            throw error
        } catch (_: IOException) {
            if (file.exists()) file.delete()
            throw MediaStorageException(MediaStorageException.Reason.WRITE_FAILED)
        }
    }

    /**
     * Durably closes, verifies and atomically publishes a completed session. A failed
     * candidate is moved into owner quarantine when possible; it is never exposed in blobs.
     */
    @Synchronized
    fun publish(
        session: MediaWriteSession,
        expectedSha256: String,
        mimeType: String,
        extension: String,
    ): PublishedMediaBlob {
        val owner = ownerDirectory(session.ownerNamespace)
        val stagingDirectory = safeChildDirectory(owner, "staging")
        val expectedStagingFile = File(stagingDirectory, "${session.sessionId}.part").absoluteFile
        if (session.stagingFile.canonicalPath != expectedStagingFile.path ||
            session.stagingFile.canonicalPath != session.stagingFile.absolutePath
        ) {
            throw MediaStorageException(MediaStorageException.Reason.SESSION_OWNER_MISMATCH)
        }
        session.prepareForPublish()
        val blobsDirectory = safeChildDirectory(owner, "blobs")
        val quarantineDirectory = safeChildDirectory(owner, "quarantine")

        val verified = try {
            verifier.verify(
                session.stagingFile,
                session.expectedBytes,
                expectedSha256,
                mimeType,
                extension
            )
        } catch (error: MediaStorageException) {
            quarantineStaging(session, quarantineDirectory, error.reason)
            throw error
        }

        val shard = safeChildDirectory(blobsDirectory, verified.sha256.take(2))
        val finalFile = File(shard, "${verified.sha256}${verified.extension}")
        ensureDirectChild(shard, finalFile)
        if (finalFile.exists() && finalFile.canonicalPath != finalFile.absolutePath) {
            quarantineStaging(session, quarantineDirectory, MediaStorageException.Reason.BLOB_CONFLICT)
            throw MediaStorageException(MediaStorageException.Reason.BLOB_CONFLICT)
        }

        var stage = "link"
        try {
            var publishedByRename = false
            val created = try {
                fileOperations.linkNoReplace(session.stagingFile, finalFile)
            } catch (error: IOException) {
                if (!isRenameFallbackErrno(error) || finalFile.exists()) throw error
                val moved = fileOperations.renameNoReplace(session.stagingFile, finalFile)
                if (moved) publishedByRename = true
                moved
            }
            if (!created) {
                // Never trust a matching filename: verify the existing bytes in full.
                try {
                    verifier.verify(
                        finalFile,
                        session.expectedBytes,
                        verified.sha256,
                        verified.mimeType,
                        verified.extension
                    )
                } catch (error: MediaStorageException) {
                    quarantineStaging(session, quarantineDirectory, MediaStorageException.Reason.BLOB_CONFLICT)
                    throw MediaStorageException(MediaStorageException.Reason.BLOB_CONFLICT, error)
                }
                stage = "removeStaging"
                fileOperations.unlink(session.stagingFile)
                stage = "syncStagingDir"
                fileOperations.syncDirectory(stagingDirectory)
                return publishedResult(verified, session.ownerNamespace, reused = true)
            }

            stage = "syncBlobsDir"
            try {
                fileOperations.syncDirectory(shard)
            } catch (error: IOException) {
                // Roll back the just-created final name; payload itself was verified.
                try {
                    if (publishedByRename) {
                        fileOperations.renameNoReplace(finalFile, session.stagingFile)
                    } else {
                        fileOperations.unlink(finalFile)
                    }
                    fileOperations.syncDirectory(shard)
                    if (publishedByRename) fileOperations.syncDirectory(stagingDirectory)
                } catch (rollback: IOException) {
                    error.addSuppressed(rollback)
                }
                quarantineStaging(session, quarantineDirectory, MediaStorageException.Reason.PUBLISH_FAILED)
                throw publishFailure(stage, error)
            }

            if (publishedByRename) {
                // rename already removed staging; syncing its directory makes that
                // removal durable. Do not unlink the staging path after a successful move.
                stage = "syncStagingDir"
                try {
                    fileOperations.syncDirectory(stagingDirectory)
                } catch (error: IOException) {
                    try {
                        fileOperations.renameNoReplace(finalFile, session.stagingFile)
                        fileOperations.syncDirectory(shard)
                        fileOperations.syncDirectory(stagingDirectory)
                    } catch (rollback: IOException) {
                        error.addSuppressed(rollback)
                    }
                    quarantineStaging(session, quarantineDirectory, MediaStorageException.Reason.PUBLISH_FAILED)
                    throw publishFailure(stage, error)
                }
                return publishedResult(verified, session.ownerNamespace, reused = false)
            }

            // The final hard link is already durable. Removing staging cannot expose
            // partial content; if cleanup fails, recovery can safely remove the extra link.
            stage = "removeStaging"
            fileOperations.unlink(session.stagingFile)
            stage = "syncStagingDir"
            fileOperations.syncDirectory(stagingDirectory)
            return publishedResult(verified, session.ownerNamespace, reused = false)
        } catch (error: MediaStorageException) {
            throw error
        } catch (error: IOException) {
            quarantineStaging(session, quarantineDirectory, MediaStorageException.Reason.PUBLISH_FAILED)
            throw publishFailure(stage, error)
        }
    }

    private fun isRenameFallbackErrno(error: IOException): Boolean {
        var current: Throwable? = error
        while (current != null) {
            when (current) {
                is ErrnoException -> return isRenameFallbackErrno(current.errno)
                is ErrnoCodeCarrier -> return isRenameFallbackErrno(current.errnoCode)
            }
            current = current.cause
        }
        return false
    }

    companion object {
        private val SESSION_ID_PATTERN = Regex("[A-Za-z0-9_-]{1,64}")

        /** Pure Linux errno policy shared by publication and direct unit tests. */
        internal fun isRenameFallbackErrno(errno: Int): Boolean =
            errno == 1 ||   // EPERM
                errno == 13 ||  // EACCES
                errno == 18 ||  // EXDEV
                errno == 95 ||  // EOPNOTSUPP
                errno == 38     // ENOSYS
    }

    private fun publishFailure(stage: String, cause: IOException): MediaStorageException {
        var originalCause: Throwable = cause
        while (originalCause.cause != null) {
            originalCause = originalCause.cause!!
        }
        return MediaStorageException(
            MediaStorageException.Reason.PUBLISH_FAILED,
            cause,
            "Unable to publish verified media atomically (stage=$stage, cause=${originalCause.javaClass.simpleName})"
        )
    }

    private fun publishedResult(
        verified: MediaSha256Verifier.VerificationResult,
        ownerNamespace: String,
        reused: Boolean,
    ) = PublishedMediaBlob(
        sha256 = verified.sha256,
        byteSize = verified.byteSize,
        mimeType = verified.mimeType,
        extension = verified.extension,
        relativePath = "media-cache/v1/owners/$ownerNamespace/blobs/${verified.sha256.take(2)}/${verified.sha256}${verified.extension}",
        reusedExisting = reused
    )

    private fun ownerDirectory(ownerNamespace: String): File {
        MediaCachePaths(appPrivateRoot).ensureOwnerLayout(ownerNamespace)
        val root = appPrivateRoot.canonicalFile
        val owner = File(root, "media-cache/v1/owners/$ownerNamespace").canonicalFile
        val prefix = root.path.trimEnd(File.separatorChar) + File.separator
        if (!owner.path.startsWith(prefix)) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }
        return owner
    }

    private fun safeChildDirectory(parent: File, name: String): File {
        if (!SESSION_ID_PATTERN.matches(name)) {
            throw MediaStorageException(MediaStorageException.Reason.PATH_TRAVERSAL)
        }
        val child = File(parent, name).absoluteFile
        if (!child.exists() && !child.mkdir() && !child.isDirectory) {
            throw MediaStorageException(MediaStorageException.Reason.DIRECTORY_CREATION_FAILED)
        }
        if (!child.isDirectory || child.canonicalPath != child.path) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }
        val prefix = parent.canonicalPath.trimEnd(File.separatorChar) + File.separator
        if (!child.canonicalPath.startsWith(prefix)) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }
        return child.canonicalFile
    }

    private fun ensureDirectChild(parent: File, child: File) {
        val prefix = parent.canonicalPath.trimEnd(File.separatorChar) + File.separator
        if (!child.absolutePath.startsWith(prefix) || child.name.contains('/') || child.name.contains('\\')) {
            throw MediaStorageException(MediaStorageException.Reason.PATH_TRAVERSAL)
        }
    }

    private fun quarantineStaging(
        session: MediaWriteSession,
        quarantineDirectory: File,
        reason: MediaStorageException.Reason,
    ) {
        val suffix = reason.name.lowercase(java.util.Locale.ROOT)
        val target = File(quarantineDirectory, "${session.sessionId}.$suffix")
        try {
            val moved = fileOperations.linkNoReplace(session.stagingFile, target)
            if (moved) {
                fileOperations.syncDirectory(quarantineDirectory)
                fileOperations.unlink(session.stagingFile)
                fileOperations.syncDirectory(File(session.stagingFile.parentFile, "."))
            }
        } catch (_: IOException) {
            // Preserve staging for a later recovery attempt if quarantine cannot be made safe.
        }
    }

}
