package com.smartshopdisplay.smart_shop_display.storage

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MediaStorageMethodHandlerTest {
    @get:Rule val temporaryFolder = TemporaryFolder()

    private class CapturingResult : MethodChannel.Result {
        var successValue: Any? = null
        var errorCode: String? = null
        var errorMessage: String? = null
        var errorDetails: Any? = null
        var notImplemented = false
        override fun success(result: Any?) { successValue = result }
        override fun error(code: String, message: String?, details: Any?) {
            errorCode = code
            errorMessage = message
            errorDetails = details
        }
        override fun notImplemented() { notImplemented = true }
    }

    private fun newHandler(
        root: File = temporaryFolder.newFolder(),
        idGenerator: () -> String = { "session_" + System.nanoTime() },
        handleGenerator: () -> String = { "opaque_" + System.nanoTime() },
    ) = MediaStorageMethodHandler(
        storageInfoProvider = {
            mapOf("rootAvailable" to true, "totalBytes" to 1000L,
                "usedBytes" to 250L, "availableBytes" to 750L)
        },
        mediaFileStore = MediaFileStore(root, sessionIdGenerator = idGenerator),
        handleGenerator = handleGenerator,
    )

    private fun beginArgs(owner: String, assetId: String = "asset_1", bytes: Long = 4L) =
        mapOf<String, Any>(
            "protocolVersion" to 1,
            "ownerNamespace" to owner,
            "assetId" to assetId,
            "expectedBytes" to bytes,
            "expectedSha256" to "a".repeat(64),
            "mimeType" to "image/png",
            "extension" to ".png",
        )

    private fun call(
        handler: MediaStorageMethodHandler,
        method: String,
        args: Map<String, Any>,
    ): CapturingResult {
        val result = CapturingResult()
        handler.onMethodCall(MethodCall(method, args), result)
        return result
    }

    private fun handle(result: CapturingResult): String {
        assertNull(result.errorCode)
        val value = result.successValue as Map<*, *>
        return value["writeHandle"] as String
    }

    private fun appendArgs(handle: String, offset: Long, bytes: ByteArray) =
        mapOf<String, Any>(
            "protocolVersion" to 1,
            "writeHandle" to handle,
            "offset" to offset,
            "bytes" to bytes,
        )

    private fun staging(root: File, owner: String) =
        File(root, "media-cache/v1/owners/$owner/staging")

    @Test fun rejectsWrongProtocolVersionWithContractError() {
        val handler = newHandler()
        val result = call(handler, "resolveStorageInfo", mapOf("protocolVersion" to 2))
        assertEquals("invalidMetadata", result.errorCode)
    }

    @Test fun rejectsMissingMethodArgumentsWithContractError() {
        val handler = newHandler()
        val result = call(handler, "beginWrite", mapOf("protocolVersion" to 1))
        assertEquals("invalidMetadata", result.errorCode)
    }

    @Test fun unknownMethodReturnsNotImplemented() {
        val result = call(newHandler(), "notAStorageMethod", emptyMap())
        assertTrue(result.notImplemented)
        assertNull(result.errorCode)
    }

    @Test fun resolveStorageInfoReturnsProviderSnapshot() {
        val result = call(newHandler(), "resolveStorageInfo", mapOf("protocolVersion" to 1))
        assertEquals(1000L, (result.successValue as Map<*, *>)["totalBytes"])
    }

    @Test fun convertsStorageExceptionToApprovedWireCodeWithoutPathDetails() {
        val handler = MediaStorageMethodHandler(
            storageInfoProvider = { throw MediaStorageException(MediaStorageException.Reason.MEDIA_READ_FAILED) },
            mediaFileStore = MediaFileStore(temporaryFolder.newFolder()),
        )
        val result = call(handler, "resolveStorageInfo", mapOf("protocolVersion" to 1))
        assertEquals("platformFailure", result.errorCode)
        assertFalse(result.errorMessage.orEmpty().contains("/"))
        assertNull(result.errorDetails)
    }

    @Test fun successfulBeginReturnsOpaqueHandleWithoutFilesystemPath() {
        val root = temporaryFolder.newFolder("opaque")
        val handler = newHandler(root, { "internal_session_id" }, { "opaque_handle_value" })
        val result = call(handler, "beginWrite", beginArgs("owner_a"))
        val handle = handle(result)
        assertEquals("opaque_handle_value", handle)
        assertFalse(handle.contains(root.absolutePath))
        assertFalse(result.successValue.toString().contains(root.absolutePath))
        assertTrue(staging(root, "owner_a").resolve("internal_session_id.part").isFile)
    }

    @Test fun appendsTwoChunksInCorrectOrderThroughHandler() {
        val root = temporaryFolder.newFolder("chunks")
        val handler = newHandler(root, { "two_chunks" }, { "handle_two_chunks" })
        val handle = handle(call(handler, "beginWrite", beginArgs("owner_a", bytes = 4)))
        val first = call(handler, "appendChunk", appendArgs(handle, 0, byteArrayOf(1, 2)))
        val second = call(handler, "appendChunk", appendArgs(handle, 2, byteArrayOf(3, 4)))
        assertNull(first.errorCode)
        assertNull(second.errorCode)
        assertArrayEquals(
            byteArrayOf(1, 2, 3, 4),
            staging(root, "owner_a").resolve("two_chunks.part").readBytes(),
        )
    }

    @Test fun rejectsChunkLargerThanContractLimit() {
        val handler = newHandler()
        val handle = handle(call(handler, "beginWrite",
            beginArgs("owner_a", bytes = MediaStorageChannelContract.MAX_CHUNK_BYTES.toLong() + 1)))
        val result = call(handler, "appendChunk", appendArgs(
            handle, 0, ByteArray(MediaStorageChannelContract.MAX_CHUNK_BYTES + 1)
        ))
        assertEquals("invalidMetadata", result.errorCode)
    }

    @Test fun rejectsEmptyChunk() {
        val handler = newHandler()
        val handle = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        val result = call(handler, "appendChunk", appendArgs(handle, 0, byteArrayOf()))
        assertEquals("invalidMetadata", result.errorCode)
    }

    @Test fun rejectsUnknownHandle() {
        val result = call(newHandler(), "appendChunk",
            appendArgs("unknown_handle", 0, byteArrayOf(1)))
        assertEquals("invalidState", result.errorCode)
    }

    @Test fun removeStagingThenAppendReturnsContractErrorAndRepeatedRemovalDoesNotCrash() {
        val root = temporaryFolder.newFolder("remove")
        val handler = newHandler(root, { "remove_session" }, { "remove_handle" })
        val handle = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        val removed = call(handler, "removeStaging",
            mapOf("protocolVersion" to 1, "writeHandle" to handle))
        assertNull(removed.errorCode)
        assertFalse(staging(root, "owner_a").resolve("remove_session.part").exists())

        val afterRemoval = call(handler, "appendChunk", appendArgs(handle, 0, byteArrayOf(1)))
        assertEquals("invalidState", afterRemoval.errorCode)
        val repeatedRemoval = call(handler, "removeStaging",
            mapOf("protocolVersion" to 1, "writeHandle" to handle))
        assertEquals("invalidState", repeatedRemoval.errorCode)
    }

    @Test fun twoOwnersHaveIsolatedSessionsAndStagingFiles() {
        val root = temporaryFolder.newFolder("owner-isolation")
        val handler = newHandler(root, { if (File(root, "marker").exists()) "owner_b_session" else {
            File(root, "marker").writeText("a")
            "owner_a_session"
        } }, { "handle_" + System.nanoTime() })
        val a = handle(call(handler, "beginWrite", beginArgs("owner_a", "asset_a")))
        val b = handle(call(handler, "beginWrite", beginArgs("owner_b", "asset_b")))
        call(handler, "appendChunk", appendArgs(a, 0, byteArrayOf(11)))
        call(handler, "appendChunk", appendArgs(b, 0, byteArrayOf(22)))
        assertArrayEquals(byteArrayOf(11),
            staging(root, "owner_a").resolve("owner_a_session.part").readBytes())
        assertArrayEquals(byteArrayOf(22),
            staging(root, "owner_b").resolve("owner_b_session.part").readBytes())
        assertNotEquals(a, b)
    }

    @Test fun verifyAndCommitRemainUnsupportedInThisPhase() {
        val handler = newHandler()
        val handle = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        val verify = call(handler, "verifyWrite",
            mapOf("protocolVersion" to 1, "writeHandle" to handle))
        val commit = call(handler, "commitAsset",
            mapOf("protocolVersion" to 1, "writeHandle" to handle, "asset" to emptyMap<String, Any>()))
        assertEquals("unsupportedOperation", verify.errorCode)
        assertEquals("unsupportedOperation", commit.errorCode)
    }
}
