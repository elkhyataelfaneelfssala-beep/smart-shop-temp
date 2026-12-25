package com.smartshopdisplay.smart_shop_display.storage

import org.junit.Assert.assertEquals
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

    @Test fun onlyTheSixApprovedMethodsAndArgumentSetsAreDeclared() {
        assertEquals(
            setOf("resolveStorageInfo", "beginWrite", "appendChunk",
                "verifyWrite", "commitAsset", "removeStaging"),
            MediaStorageChannelContract.METHOD_ARGUMENTS.keys
        )
        assertEquals(
            setOf("protocolVersion", "ownerNamespace", "assetId",
                "expectedBytes", "expectedSha256", "mimeType", "extension"),
            MediaStorageChannelContract.METHOD_ARGUMENTS["beginWrite"]
        )
        assertEquals(
            setOf("protocolVersion", "writeHandle", "offset", "bytes"),
            MediaStorageChannelContract.METHOD_ARGUMENTS["appendChunk"]
        )
        assertTrue(MediaStorageChannelContract.METHOD_ARGUMENTS.values.all {
            "protocolVersion" in it
        })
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
}
