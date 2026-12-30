package com.smartshopdisplay.smart_shop_display.storage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaStorageChannelContractTest {
    @Test fun channelVersionAndChunkLimitMatchWireContract() {
        assertEquals(
            "com.smartshopdisplay.smart_shop_display/media_storage_v1",
            MediaStorageChannelContract.CHANNEL_NAME
        )
        assertEquals(1, MediaStorageChannelContract.PROTOCOL_VERSION)
        assertEquals(262144, MediaStorageChannelContract.MAX_CHUNK_BYTES)
    }

    @Test fun approvedMethodsAndArgumentSetsAreDeclaredIncludingRecovery() {
        assertEquals(
            setOf("resolveStorageInfo", "beginWrite", "appendChunk",
                "verifyWrite", "commitAsset", "removeStaging", "listAssets", "getActivePlaylist", "deactivateActivePlaylist", "resolveAsset",
                "deleteAsset", "openAsset", "closeAsset", "runRecovery",
                "createAndActivatePlaylist"),
            MediaStorageChannelContract.METHOD_ARGUMENTS.keys
        )
        assertEquals(
            setOf("protocolVersion", "ownerNamespace", "assetId",
                "expectedBytes", "expectedSha256", "mimeType", "extension"),
            MediaStorageChannelContract.METHOD_ARGUMENTS["beginWrite"]
        )
        assertEquals(
            setOf("protocolVersion", "ownerId", "screenId"),
            MediaStorageChannelContract.METHOD_ARGUMENTS["getActivePlaylist"]
        )
        assertEquals(
            setOf("protocolVersion", "ownerId", "assetId"),
            MediaStorageChannelContract.METHOD_ARGUMENTS["deleteAsset"]
        )
        assertEquals("openAsset", MediaStorageChannelContract.METHOD_OPEN_ASSET)
        assertEquals(
            setOf("protocolVersion", "ownerId", "assetId"),
            MediaStorageChannelContract.METHOD_ARGUMENTS["openAsset"]
        )
        assertEquals("closeAsset", MediaStorageChannelContract.METHOD_CLOSE_ASSET)
        assertEquals(
            setOf("protocolVersion", "readHandle"),
            MediaStorageChannelContract.METHOD_ARGUMENTS["closeAsset"]
        )
        assertEquals("readHandle", MediaStorageChannelContract.KEY_READ_HANDLE)
        assertEquals(
            setOf("readHandle", "byteSize", "mimeType"),
            MediaStorageChannelContract.OPEN_ASSET_RESULT_KEYS
        )
        assertEquals(
            setOf("protocolVersion", "minimumOrphanBlobAgeMillis"),
            MediaStorageChannelContract.METHOD_ARGUMENTS["runRecovery"]
        )
        assertEquals(
            setOf(
                "protocolVersion", "ownerId", "screenId", "playlistId", "revision",
                "manifestSha256", "generatedAt", "expiresAt", "items"
            ),
            MediaStorageChannelContract.METHOD_ARGUMENTS["createAndActivatePlaylist"]
        )
        assertEquals(
            setOf("protocolVersion", "writeHandle", "offset", "bytes"),
            MediaStorageChannelContract.METHOD_ARGUMENTS["appendChunk"]
        )
        assertTrue(MediaStorageChannelContract.METHOD_ARGUMENTS.values.all {
            "protocolVersion" in it
        })
    }

    @Test fun commitAssetAcceptsOnlyBaseAndApprovedOptionalAssetFields() {
        assertEquals(
            setOf(
                "assetId", "ownerId", "sha256", "mimeType", "extension", "byteSize",
                "durationMs", "widthPx", "heightPx", "expiresAt"
            ),
            MediaStorageChannelContract.ASSET_DESCRIPTION_KEYS
        )
        assertEquals(
            setOf("durationMs", "widthPx", "heightPx", "expiresAt"),
            MediaStorageChannelContract.OPTIONAL_ASSET_METADATA_KEYS
        )
        assertFalse("state" in MediaStorageChannelContract.ASSET_DESCRIPTION_KEYS)
        assertFalse("createdAt" in MediaStorageChannelContract.ASSET_DESCRIPTION_KEYS)
        assertFalse("verifiedAt" in MediaStorageChannelContract.ASSET_DESCRIPTION_KEYS)
    }

    @Test fun webmDurationIsAcceptedAndVideoDurationIsRequiredAndBounded() {
        MediaStorageChannelContract.validateCommitAssetMetadata(
            mimeType = "video/webm",
            durationMs = 55_000L
        )
        assertIllegalArgument {
            MediaStorageChannelContract.validateCommitAssetMetadata(mimeType = "video/mp4")
        }
        assertIllegalArgument {
            MediaStorageChannelContract.validateCommitAssetMetadata(
                mimeType = "video/webm",
                durationMs = 55_001L
            )
        }
    }

    @Test fun dimensionsMustBeAbsentTogetherOrPositiveTogether() {
        assertIllegalArgument {
            MediaStorageChannelContract.validateCommitAssetMetadata(
                mimeType = "image/jpeg",
                widthPx = 640
            )
        }
        MediaStorageChannelContract.validateCommitAssetMetadata(
            mimeType = "image/jpeg",
            widthPx = 640,
            heightPx = 480
        )
    }

    @Test fun expiryMustBeValidIso8601UtcTimestampEndingInZ() {
        assertIllegalArgument {
            MediaStorageChannelContract.validateCommitAssetMetadata(
                mimeType = "image/png",
                expiresAt = "not-a-timestamp"
            )
        }
        MediaStorageChannelContract.validateCommitAssetMetadata(
            mimeType = "image/png",
            expiresAt = "2026-12-25T12:30:00Z"
        )
    }

    @Test fun nonVideoDurationFollowsSchemaOptionalButPositiveRule() {
        MediaStorageChannelContract.validateCommitAssetMetadata(mimeType = "audio/mpeg")
        assertIllegalArgument {
            MediaStorageChannelContract.validateCommitAssetMetadata(
                mimeType = "image/jpeg",
                durationMs = 0L
            )
        }
    }

    @Test fun nativeFormatsMatchTheUnifiedSevenMimeEightExtensionPairs() {
        assertEquals(
            mapOf(
                "image/jpeg" to setOf(".jpg", ".jpeg"),
                "image/png" to setOf(".png"),
                "image/webp" to setOf(".webp"),
                "video/mp4" to setOf(".mp4"),
                "audio/mpeg" to setOf(".mp3"),
                "audio/mp4" to setOf(".m4a"),
                "video/webm" to setOf(".webm"),
            ),
            MediaStorageChannelContract.SUPPORTED_FORMATS
        )
        assertEquals(
            MediaStorageChannelContract.SUPPORTED_FORMATS,
            MediaSha256Verifier.SUPPORTED_TYPES
        )
    }

    @Test fun everyNativeReasonHasExactlyOneStableWireErrorMapping() {
        assertEquals(
            MediaStorageException.Reason.values().toSet(),
            MediaStorageChannelContract.ERROR_MAPPING.keys
        )
        assertEquals(
            mapOf(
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
            ),
            MediaStorageChannelContract.ERROR_MAPPING
        )
    }

    private fun assertIllegalArgument(block: () -> Unit) {
        try {
            block()
            throw AssertionError("Expected IllegalArgumentException")
        } catch (_: IllegalArgumentException) {
            // Expected validation failure.
        }
    }
}
