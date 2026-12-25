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
    }
}
