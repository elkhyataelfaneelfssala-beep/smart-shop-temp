package com.smartshopdisplay.smart_shop_display.storage

import java.time.Instant
import java.time.format.DateTimeParseException

/** Versioned wire contract only; no handler or owner authentication is installed here. */
object MediaStorageChannelContract {
    const val CHANNEL_NAME =
        "com.smartshopdisplay.smart_shop_display/media_storage_v1"
    const val PROTOCOL_VERSION = 1
    const val MAX_CHUNK_BYTES = 256 * 1024
    const val MAX_VIDEO_DURATION_MS = 55_000L

    const val METHOD_RESOLVE_STORAGE_INFO = "resolveStorageInfo"
    const val METHOD_BEGIN_WRITE = "beginWrite"
    const val METHOD_APPEND_CHUNK = "appendChunk"
    const val METHOD_VERIFY_WRITE = "verifyWrite"
    const val METHOD_COMMIT_ASSET = "commitAsset"
    const val METHOD_REMOVE_STAGING = "removeStaging"
    const val METHOD_LIST_ASSETS = "listAssets"
    const val METHOD_RESOLVE_ASSET = "resolveAsset"
    const val METHOD_DELETE_ASSET = "deleteAsset"
    const val METHOD_OPEN_ASSET = "openAsset"
    const val METHOD_CLOSE_ASSET = "closeAsset"
    const val METHOD_RUN_RECOVERY = "runRecovery"
    const val METHOD_CREATE_AND_ACTIVATE_PLAYLIST = "createAndActivatePlaylist"
    const val METHOD_GET_ACTIVE_PLAYLIST = "getActivePlaylist"
    const val METHOD_DEACTIVATE_ACTIVE_PLAYLIST = "deactivateActivePlaylist"

    const val KEY_PROTOCOL_VERSION = "protocolVersion"
    const val KEY_OWNER_NAMESPACE = "ownerNamespace"
    const val KEY_ASSET_ID = "assetId"
    const val KEY_EXPECTED_BYTES = "expectedBytes"
    const val KEY_EXPECTED_SHA256 = "expectedSha256"
    const val KEY_MIME_TYPE = "mimeType"
    const val KEY_EXTENSION = "extension"
    const val KEY_WRITE_HANDLE = "writeHandle"
    const val KEY_READ_HANDLE = "readHandle"
    const val KEY_BYTE_SIZE = "byteSize"
    const val KEY_OFFSET = "offset"
    const val KEY_BYTES = "bytes"
    const val KEY_ASSET = "asset"
    const val KEY_OWNER_ID = "ownerId"
    const val KEY_MINIMUM_ORPHAN_BLOB_AGE_MILLIS = "minimumOrphanBlobAgeMillis"
    const val KEY_SCREEN_ID = "screenId"
    const val KEY_PLAYLIST_ID = "playlistId"
    const val KEY_REVISION = "revision"
    const val KEY_MANIFEST_SHA256 = "manifestSha256"
    const val KEY_GENERATED_AT = "generatedAt"
    const val KEY_PLAYLIST_ITEMS = "items"
    const val KEY_POSITION = "position"
    const val KEY_IS_REQUIRED = "isRequired"
    const val KEY_DURATION_OVERRIDE_MS = "durationOverrideMs"
    const val KEY_PLAYLIST_STATE = "state"
    const val KEY_ACTIVATED_AT = "activatedAt"
    const val KEY_ALL_STEPS_SUCCEEDED = "allStepsSucceeded"
    const val KEY_WRITE_SESSION_CLEANUP = "writeSessionCleanup"
    const val KEY_ORPHAN_BLOB_CLEANUP = "orphanBlobCleanup"
    const val KEY_MISSING_ASSET_MARKING = "missingAssetMarking"
    const val KEY_FINAL_AUDIT = "finalAudit"
    const val KEY_SUCCEEDED = "succeeded"
    const val KEY_FAILURE = "failure"
    const val KEY_REPORT = "report"
    const val KEY_INCOMPLETE_STAGING_FILES_DELETED = "incompleteStagingFilesDeleted"
    const val KEY_INCOMPLETE_SESSION_ROWS_DELETED = "incompleteSessionRowsDeleted"
    const val KEY_COMMITTED_STAGING_FILES_DELETED = "committedStagingFilesDeleted"
    const val KEY_INCOMPLETE_SESSION_ROWS_RETAINED = "incompleteSessionRowsRetained"
    const val KEY_FAILED_COUNT = "failedCount"
    const val KEY_IS_CLEAN = "isClean"
    const val KEY_DELETED_COUNT = "deletedCount"
    const val KEY_RETAINED_FOR_AGE_COUNT = "retainedForAgeCount"
    const val KEY_REGISTERED_PRESERVED = "registeredPreserved"
    const val KEY_NEWLY_MARKED_COUNT = "newlyMarkedCount"
    const val KEY_ALREADY_MARKED_COUNT = "alreadyMarkedCount"
    const val KEY_TOTAL_MISSING_COUNT = "totalMissingCount"
    const val KEY_INCOMPLETE_WRITES_WITH_STAGING = "incompleteWritesWithStaging"
    const val KEY_PUBLISHED_BLOBS_NOT_REGISTERED = "publishedBlobsNotRegistered"
    const val KEY_REGISTERED_ASSETS_WITH_MISSING_FILE = "registeredAssetsWithMissingFile"
    const val KEY_COMMITTED_SESSIONS_WITH_STAGING = "committedSessionsWithStaging"

    const val KEY_DURATION_MS = "durationMs"
    const val KEY_WIDTH_PX = "widthPx"
    const val KEY_HEIGHT_PX = "heightPx"
    const val KEY_EXPIRES_AT = "expiresAt"

    val METHOD_ARGUMENTS: Map<String, Set<String>> = mapOf(
        METHOD_RESOLVE_STORAGE_INFO to setOf(KEY_PROTOCOL_VERSION),
        METHOD_BEGIN_WRITE to setOf(
            KEY_PROTOCOL_VERSION, KEY_OWNER_NAMESPACE, KEY_ASSET_ID,
            KEY_EXPECTED_BYTES, KEY_EXPECTED_SHA256, KEY_MIME_TYPE, KEY_EXTENSION
        ),
        METHOD_APPEND_CHUNK to setOf(
            KEY_PROTOCOL_VERSION, KEY_WRITE_HANDLE, KEY_OFFSET, KEY_BYTES
        ),
        METHOD_VERIFY_WRITE to setOf(KEY_PROTOCOL_VERSION, KEY_WRITE_HANDLE),
        METHOD_COMMIT_ASSET to setOf(KEY_PROTOCOL_VERSION, KEY_WRITE_HANDLE, KEY_ASSET),
        METHOD_REMOVE_STAGING to setOf(KEY_PROTOCOL_VERSION, KEY_WRITE_HANDLE),
        METHOD_LIST_ASSETS to setOf(KEY_PROTOCOL_VERSION, KEY_OWNER_ID),
        METHOD_GET_ACTIVE_PLAYLIST to setOf(KEY_PROTOCOL_VERSION, KEY_OWNER_ID, KEY_SCREEN_ID),
        METHOD_DEACTIVATE_ACTIVE_PLAYLIST to setOf(KEY_PROTOCOL_VERSION, KEY_OWNER_ID, KEY_SCREEN_ID),
        METHOD_RESOLVE_ASSET to setOf(KEY_PROTOCOL_VERSION, KEY_OWNER_ID, KEY_ASSET_ID),
        METHOD_DELETE_ASSET to setOf(KEY_PROTOCOL_VERSION, KEY_OWNER_ID, KEY_ASSET_ID),
        METHOD_OPEN_ASSET to setOf(KEY_PROTOCOL_VERSION, KEY_OWNER_ID, KEY_ASSET_ID),
        METHOD_CLOSE_ASSET to setOf(KEY_PROTOCOL_VERSION, KEY_READ_HANDLE),
        METHOD_RUN_RECOVERY to setOf(KEY_PROTOCOL_VERSION, KEY_MINIMUM_ORPHAN_BLOB_AGE_MILLIS),
        METHOD_CREATE_AND_ACTIVATE_PLAYLIST to setOf(
            KEY_PROTOCOL_VERSION, KEY_OWNER_ID, KEY_SCREEN_ID, KEY_PLAYLIST_ID,
            KEY_REVISION, KEY_MANIFEST_SHA256, KEY_GENERATED_AT, KEY_EXPIRES_AT,
            KEY_PLAYLIST_ITEMS
        ),
    )


    /** Exact top-level result fields returned when reading the active playlist. */
    val GET_ACTIVE_PLAYLIST_RESULT_KEYS: Set<String> = setOf(
        KEY_OWNER_ID, KEY_SCREEN_ID, KEY_PLAYLIST_ID, KEY_REVISION,
        KEY_MANIFEST_SHA256, KEY_PLAYLIST_STATE, KEY_GENERATED_AT, KEY_EXPIRES_AT,
        "createdAt", KEY_ACTIVATED_AT, KEY_PLAYLIST_ITEMS
    )

    /** Exact fields returned for each active playlist item with its resolved asset. */
    val ACTIVE_PLAYLIST_ITEM_RESULT_KEYS: Set<String> = setOf(
        KEY_ASSET_ID, KEY_POSITION, KEY_IS_REQUIRED, KEY_DURATION_OVERRIDE_MS,
        KEY_MIME_TYPE, "filePath", KEY_PLAYLIST_STATE
    )

    /** Exact top-level result fields returned after atomic playlist activation. */
    val CREATE_AND_ACTIVATE_PLAYLIST_RESULT_KEYS: Set<String> = setOf(
        KEY_OWNER_ID, KEY_SCREEN_ID, KEY_PLAYLIST_ID, KEY_REVISION,
        KEY_MANIFEST_SHA256, KEY_PLAYLIST_STATE, KEY_GENERATED_AT, KEY_EXPIRES_AT,
        "createdAt", KEY_ACTIVATED_AT, KEY_PLAYLIST_ITEMS
    )

    /** Exact accepted fields for each playlist item. */
    val PLAYLIST_ITEM_ARGUMENT_KEYS: Set<String> = setOf(
        KEY_ASSET_ID, KEY_POSITION, KEY_IS_REQUIRED, KEY_DURATION_OVERRIDE_MS
    )

    /** Exact fields returned by openAsset; no owner, asset ID, or path is exposed. */
    val OPEN_ASSET_RESULT_KEYS: Set<String> = setOf(
        KEY_READ_HANDLE, KEY_BYTE_SIZE, KEY_MIME_TYPE
    )

    /** Accepted nested asset-description fields; state/timestamps are not client-controlled. */
    val ASSET_DESCRIPTION_KEYS: Set<String> = setOf(
        "assetId", "ownerId", "sha256", "mimeType", "extension", "byteSize",
        KEY_DURATION_MS, KEY_WIDTH_PX, KEY_HEIGHT_PX, KEY_EXPIRES_AT
    )

    val OPTIONAL_ASSET_METADATA_KEYS: Set<String> = setOf(
        KEY_DURATION_MS, KEY_WIDTH_PX, KEY_HEIGHT_PX, KEY_EXPIRES_AT
    )

    /**
     * Validate optional metadata against the Phase 5 SQLite v1 constraints.
     * Video duration is mandatory (1..55000 ms); other media may omit it and,
     * when supplied, it must be positive. Dimensions are paired positive values.
     * Expiry timestamps are normalized ISO-8601 UTC strings ending in Z.
     */
    fun validateCommitAssetMetadata(
        mimeType: String,
        durationMs: Long? = null,
        widthPx: Int? = null,
        heightPx: Int? = null,
        expiresAt: String? = null,
    ) {
        val isVideo = mimeType == "video/mp4" || mimeType == "video/webm"
        if (isVideo) {
            require(durationMs != null && durationMs in 1L..MAX_VIDEO_DURATION_MS) {
                "Video duration must be 1..55000 ms"
            }
        } else if (durationMs != null) {
            require(durationMs > 0L) { "Duration must be positive when supplied" }
        }

        require((widthPx == null) == (heightPx == null)) {
            "widthPx and heightPx must be absent together"
        }
        require(widthPx == null || widthPx > 0) { "widthPx must be positive" }
        require(heightPx == null || heightPx > 0) { "heightPx must be positive" }

        if (expiresAt != null) {
            require(expiresAt.endsWith("Z")) {
                "Expiry must be an ISO-8601 UTC timestamp ending in Z"
            }
            try {
                Instant.parse(expiresAt)
            } catch (_: DateTimeParseException) {
                throw IllegalArgumentException("Expiry must be a valid ISO-8601 UTC timestamp")
            }
        }
    }

    /** MIME to dotted extensions, matching MediaSha256Verifier.SUPPORTED_TYPES. */
    val SUPPORTED_FORMATS: Map<String, Set<String>> = mapOf(
        "image/jpeg" to setOf(".jpg", ".jpeg"),
        "image/png" to setOf(".png"),
        "image/webp" to setOf(".webp"),
        "video/mp4" to setOf(".mp4"),
        "audio/mpeg" to setOf(".mp3"),
        "audio/mp4" to setOf(".m4a"),
        "video/webm" to setOf(".webm"),
    )

    /** Maps every current native storage reason to a stable cross-platform wire code. */
    val ERROR_MAPPING: Map<MediaStorageException.Reason, String> = mapOf(
        MediaStorageException.Reason.ASSET_NOT_FOUND to "assetNotFound",
        MediaStorageException.Reason.ASSET_OWNER_MISMATCH to "assetOwnerMismatch",
        MediaStorageException.Reason.ASSET_FILE_MISSING to "assetFileMissing",
        MediaStorageException.Reason.ASSET_ERROR_STATE to "assetInErrorState",
        MediaStorageException.Reason.ASSET_IN_USE to "assetInUse",
        MediaStorageException.Reason.READ_LEASE_LIMIT to "busy",
        MediaStorageException.Reason.INVALID_OWNER_NAMESPACE to "invalidPath",
        MediaStorageException.Reason.PATH_TRAVERSAL to "invalidPath",
        MediaStorageException.Reason.SYMLINK_NOT_ALLOWED to "invalidPath",
        MediaStorageException.Reason.DIRECTORY_CREATION_FAILED to "platformFailure",
        MediaStorageException.Reason.INVALID_EXPECTED_METADATA to "invalidMetadata",
        MediaStorageException.Reason.UNSUPPORTED_FORMAT to "unsupportedOperation",
        MediaStorageException.Reason.SIZE_MISMATCH to "integrityCheckFailed",
        MediaStorageException.Reason.HASH_MISMATCH to "integrityCheckFailed",
        MediaStorageException.Reason.SIGNATURE_MISMATCH to "integrityCheckFailed",
        MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA to "integrityCheckFailed",
        MediaStorageException.Reason.MEDIA_TOO_LARGE to "invalidMetadata",
        MediaStorageException.Reason.MEDIA_READ_FAILED to "platformFailure",
        MediaStorageException.Reason.INVALID_SESSION_ID to "invalidMetadata",
        MediaStorageException.Reason.SESSION_ALREADY_EXISTS to "busy",
        MediaStorageException.Reason.SESSION_CLOSED to "invalidState",
        MediaStorageException.Reason.INVALID_WRITE_OFFSET to "invalidState",
        MediaStorageException.Reason.WRITE_SIZE_EXCEEDED to "invalidMetadata",
        MediaStorageException.Reason.WRITE_FAILED to "platformFailure",
        MediaStorageException.Reason.SESSION_OWNER_MISMATCH to "invalidPath",
        MediaStorageException.Reason.BLOB_CONFLICT to "integrityCheckFailed",
        MediaStorageException.Reason.PUBLISH_FAILED to "platformFailure",
    )
}
