package com.smartshopdisplay.smart_shop_display.storage

import java.io.IOException

/** Typed storage failure. Messages intentionally never include filesystem paths. */
class MediaStorageException(
    val reason: Reason,
    cause: Throwable? = null,
    safeMessage: String? = null,
) : IOException(safeMessage ?: reason.description, cause) {
    enum class Reason(val description: String) {
        ASSET_NOT_FOUND("Media asset was not found"),
        ASSET_OWNER_MISMATCH("Media asset belongs to another owner"),
        ASSET_FILE_MISSING("Media asset file is missing"),
        ASSET_ERROR_STATE("Media asset is in ERROR state"),
        ASSET_IN_USE("Media asset is protected by an active use or playlist"),
        READ_LEASE_LIMIT("Maximum number of open media read leases has been reached"),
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
        INVALID_SESSION_ID("Generated write session identifier is invalid"),
        SESSION_ALREADY_EXISTS("A write session with this identifier already exists"),
        SESSION_CLOSED("Write session is no longer active"),
        INVALID_WRITE_OFFSET("Write chunk offset is not the next expected offset"),
        WRITE_SIZE_EXCEEDED("Write exceeds the expected media size or configured limit"),
        WRITE_FAILED("Unable to write or synchronize staged media"),
        SESSION_OWNER_MISMATCH("Write session does not belong to the requested owner staging area"),
        BLOB_CONFLICT("An existing content-addressed blob failed integrity verification"),
        PUBLISH_FAILED("Unable to publish verified media atomically"),
    }
}
