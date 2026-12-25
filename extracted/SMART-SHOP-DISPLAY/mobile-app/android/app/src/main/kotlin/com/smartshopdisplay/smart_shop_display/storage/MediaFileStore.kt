package com.smartshopdisplay.smart_shop_display.storage

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.UUID

/**
 * Creates owner-isolated staging files using exclusive creation. It does not publish,
 * verify, rename, or move completed assets into the permanent blobs directory.
 */
class MediaFileStore(
    private val appPrivateRoot: File,
    private val maxBytes: Long = MediaSha256Verifier.MAX_MEDIA_BYTES,
    private val sessionIdGenerator: () -> String = { UUID.randomUUID().toString() },
) {
    init { require(maxBytes > 0L) { "maxBytes must be positive" } }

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
            return MediaWriteSession(id, expectedBytes, file, FileOutputStream(file, false), maxBytes)
        } catch (error: MediaStorageException) {
            throw error
        } catch (_: IOException) {
            if (file.exists()) file.delete()
            throw MediaStorageException(MediaStorageException.Reason.WRITE_FAILED)
        }
    }

    private companion object {
        val SESSION_ID_PATTERN = Regex("[A-Za-z0-9_-]{1,64}")
    }
}
