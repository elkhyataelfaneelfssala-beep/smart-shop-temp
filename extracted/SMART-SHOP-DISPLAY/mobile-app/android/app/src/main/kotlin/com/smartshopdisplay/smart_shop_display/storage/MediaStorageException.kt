package com.smartshopdisplay.smart_shop_display.storage

import java.io.IOException

/** Typed storage failure. Messages intentionally never include filesystem paths. */
class MediaStorageException(
    val reason: Reason,
    cause: Throwable? = null,
) : IOException(reason.description, cause) {
    enum class Reason(val description: String) {
        INVALID_OWNER_NAMESPACE("Invalid owner namespace"),
        PATH_TRAVERSAL("Path traversal is not allowed"),
        SYMLINK_NOT_ALLOWED("Symbolic links are not allowed in the cache"),
        DIRECTORY_CREATION_FAILED("Unable to create the media cache directory"),
        INVALID_EXPECTED_METADATA("Expected media metadata is invalid"),
        UNSUPPORTED_FORMAT("Media MIME type or extension is not supported"),
        SIZE_MISMATCH("Media byte size does not match the expected size"),
        HASH_MISMATCH("Media SHA-256 digest does not match the expected digest"),
        SIGNATURE_MISMATCH("Media signature does not match its MIME type"),
        EMPTY_OR_TRUNCATED_MEDIA("Media file is empty or has a truncated header"),
        MEDIA_TOO_LARGE("Media file exceeds the configured size limit"),
        MEDIA_READ_FAILED("Unable to read media file"),
    }
}
