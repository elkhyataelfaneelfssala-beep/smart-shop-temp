package com.smartshopdisplay.smart_shop_display.storage

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.nio.file.Files
import java.nio.file.FileAlreadyExistsException
import org.junit.Assert.*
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
            errorCode = code; errorMessage = message; errorDetails = details
        }
        override fun notImplemented() { notImplemented = true }
    }

    private val testFileOperations = object : AtomicMediaFileOperations {
        override fun linkNoReplace(source: File, destination: File): Boolean {
            return try {
                Files.createLink(destination.toPath(), source.toPath())
                true
            } catch (_: FileAlreadyExistsException) {
                false
            }
        }
        override fun unlink(file: File) { Files.deleteIfExists(file.toPath()) }
        override fun syncDirectory(directory: File): Boolean = true
    }

    private val png = byteArrayOf(0x89.toByte(), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a)
    private fun sha(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { "%02x".format(it) }
    private fun newHandler(root: File = temporaryFolder.newFolder(),
        idGenerator: () -> String = { "session_" + System.nanoTime() },
        handleGenerator: () -> String = { "opaque_" + System.nanoTime() }) =
        MediaStorageMethodHandler(
            storageInfoProvider = { mapOf("rootAvailable" to true, "totalBytes" to 1000L,
                "usedBytes" to 250L, "availableBytes" to 750L) },
            mediaFileStore = MediaFileStore(root, sessionIdGenerator = idGenerator, fileOperations = testFileOperations),
            handleGenerator = handleGenerator,
        )
    private fun beginArgs(owner: String, assetId: String = "asset_1", bytes: ByteArray = png,
        digest: String = sha(bytes)) = mapOf<String, Any>(
        "protocolVersion" to 1, "ownerNamespace" to owner, "assetId" to assetId,
        "expectedBytes" to bytes.size.toLong(), "expectedSha256" to digest,
        "mimeType" to "image/png", "extension" to ".png")
    private fun call(handler: MediaStorageMethodHandler, method: String, args: Map<String, Any>): CapturingResult {
        val result = CapturingResult(); handler.onMethodCall(MethodCall(method, args), result); return result
    }
    private fun handle(result: CapturingResult): String {
        assertNull(result.errorCode); return (result.successValue as Map<*, *>)["writeHandle"] as String
    }
    private fun appendArgs(handle: String, offset: Long, bytes: ByteArray) =
        mapOf<String, Any>("protocolVersion" to 1, "writeHandle" to handle, "offset" to offset, "bytes" to bytes)
    private fun verifyArgs(handle: String) = mapOf("protocolVersion" to 1, "writeHandle" to handle)
    private fun commitArgs(handle: String, digest: String = sha(png), size: Long = png.size.toLong(),
        assetId: String = "asset_1", ownerId: String = "owner_a") =
        mapOf<String, Any>("protocolVersion" to 1, "writeHandle" to handle, "asset" to mapOf(
            "assetId" to assetId, "ownerId" to ownerId, "sha256" to digest,
            "mimeType" to "image/png", "extension" to "png", "byteSize" to size,
            "state" to "verified"))
    private fun staging(root: File, owner: String) = File(root, "media-cache/v1/owners/$owner/staging")
    private fun blobFiles(root: File, owner: String): List<File> {
        val dir = File(root, "media-cache/v1/owners/$owner/blobs")
        return dir.walkTopDown().filter { it.isFile }.toList()
    }

    @Test fun rejectsWrongProtocolVersionWithContractError() {
        assertEquals("invalidMetadata", call(newHandler(), "resolveStorageInfo", mapOf("protocolVersion" to 2)).errorCode)
    }
    @Test fun rejectsMissingMethodArgumentsWithContractError() {
        assertEquals("invalidMetadata", call(newHandler(), "beginWrite", mapOf("protocolVersion" to 1)).errorCode)
    }
    @Test fun unknownMethodReturnsNotImplemented() {
        val result = call(newHandler(), "notAStorageMethod", emptyMap()); assertTrue(result.notImplemented); assertNull(result.errorCode)
    }
    @Test fun resolveStorageInfoReturnsProviderSnapshot() {
        assertEquals(1000L, (call(newHandler(), "resolveStorageInfo", mapOf("protocolVersion" to 1)).successValue as Map<*, *>)["totalBytes"])
    }
    @Test fun convertsStorageExceptionToApprovedWireCodeWithoutPathDetails() {
        val handler = MediaStorageMethodHandler(storageInfoProvider = { throw MediaStorageException(MediaStorageException.Reason.MEDIA_READ_FAILED) },
            mediaFileStore = MediaFileStore(temporaryFolder.newFolder()))
        val result = call(handler, "resolveStorageInfo", mapOf("protocolVersion" to 1))
        assertEquals("platformFailure", result.errorCode); assertFalse(result.errorMessage.orEmpty().contains("/")); assertNull(result.errorDetails)
    }
    @Test fun successfulBeginReturnsOpaqueHandleWithoutFilesystemPath() {
        val root = temporaryFolder.newFolder("opaque")
        val result = call(newHandler(root, { "internal_session_id" }, { "opaque_handle_value" }), "beginWrite", beginArgs("owner_a"))
        val value = result.successValue as Map<*, *>; assertEquals("opaque_handle_value", value["writeHandle"])
        assertFalse(value.toString().contains(root.absolutePath))
        assertTrue(staging(root, "owner_a").resolve("internal_session_id.part").isFile)
    }
    @Test fun appendsTwoChunksInCorrectOrderThroughHandler() {
        val root = temporaryFolder.newFolder("chunks"); val handler = newHandler(root, { "two_chunks" })
        val handle = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        assertNull(call(handler, "appendChunk", appendArgs(handle, 0, png.copyOfRange(0, 4))).errorCode)
        assertNull(call(handler, "appendChunk", appendArgs(handle, 4, png.copyOfRange(4, 8))).errorCode)
        assertArrayEquals(png, staging(root, "owner_a").resolve("two_chunks.part").readBytes())
    }
    @Test fun rejectsChunkLargerThanContractLimit() {
        val handler = newHandler(); val data = ByteArray(MediaStorageChannelContract.MAX_CHUNK_BYTES + 1)
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a", bytes = data)))
        assertEquals("invalidMetadata", call(handler, "appendChunk", appendArgs(h, 0, data)).errorCode)
    }
    @Test fun rejectsEmptyChunk() {
        val h = handle(call(newHandler(), "beginWrite", beginArgs("owner_a")))
        assertEquals("invalidMetadata", call(newHandler(), "appendChunk", appendArgs(h, 0, byteArrayOf())).errorCode)
    }
    @Test fun rejectsUnknownHandle() {
        assertEquals("invalidState", call(newHandler(), "appendChunk", appendArgs("unknown_handle", 0, byteArrayOf(1))).errorCode)
    }
    @Test fun removeStagingThenAppendReturnsContractErrorAndRepeatedRemovalDoesNotCrash() {
        val root = temporaryFolder.newFolder("remove"); val handler = newHandler(root, { "remove_session" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        assertNull(call(handler, "removeStaging", verifyArgs(h)).errorCode)
        assertFalse(staging(root, "owner_a").resolve("remove_session.part").exists())
        assertEquals("invalidState", call(handler, "appendChunk", appendArgs(h, 0, byteArrayOf(1))).errorCode)
        assertEquals("invalidState", call(handler, "removeStaging", verifyArgs(h)).errorCode)
    }
    @Test fun twoOwnersHaveIsolatedSessionsAndStagingFiles() {
        val root = temporaryFolder.newFolder("owner-isolation"); var count = 0
        val handler = newHandler(root, { "owner_session_${++count}" })
        val a = handle(call(handler, "beginWrite", beginArgs("owner_a", "asset_a")))
        val b = handle(call(handler, "beginWrite", beginArgs("owner_b", "asset_b")))
        call(handler, "appendChunk", appendArgs(a, 0, byteArrayOf(11)))
        call(handler, "appendChunk", appendArgs(b, 0, byteArrayOf(22)))
        assertArrayEquals(byteArrayOf(11), staging(root, "owner_a").resolve("owner_session_1.part").readBytes())
        assertArrayEquals(byteArrayOf(22), staging(root, "owner_b").resolve("owner_session_2.part").readBytes())
        assertNotEquals(a, b)
    }

    @Test fun fullBeginAppendVerifyCommitPublishesVerifiedBlobWithoutAbsolutePathOrSqliteClaim() {
        val root = temporaryFolder.newFolder("full-cycle"); val handler = newHandler(root, { "full_cycle" }, { "full_handle" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        call(handler, "appendChunk", appendArgs(h, 0, png.copyOfRange(0, 3)))
        call(handler, "appendChunk", appendArgs(h, 3, png.copyOfRange(3, 8)))
        val verified = call(handler, "verifyWrite", verifyArgs(h))
        assertNull(verified.errorCode); assertEquals(sha(png), (verified.successValue as Map<*, *>)["sha256"])
        val committed = call(handler, "commitAsset", commitArgs(h))
        assertNull(committed.errorCode)
        val description = committed.successValue as Map<*, *>
        assertEquals("verified", description["state"]); assertEquals(false, description["sqliteRegistered"])
        assertFalse(description.toString().contains(root.absolutePath))
        assertEquals(1, blobFiles(root, "owner_a").size)
        assertTrue(staging(root, "owner_a").listFiles().orEmpty().isEmpty())
        assertEquals("invalidState", call(handler, "commitAsset", commitArgs(h)).errorCode)
    }
    @Test fun verifyBeforeExpectedSizeIsRejectedWithoutPublishing() {
        val root = temporaryFolder.newFolder("short-verify"); val handler = newHandler(root, { "short_verify" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        call(handler, "appendChunk", appendArgs(h, 0, png.copyOfRange(0, 4)))
        assertEquals("integrityCheckFailed", call(handler, "verifyWrite", verifyArgs(h)).errorCode)
        assertTrue(blobFiles(root, "owner_a").isEmpty())
    }
    @Test fun wrongDigestFailsVerificationAndNeverPublishesBlob() {
        val root = temporaryFolder.newFolder("wrong-digest"); val handler = newHandler(root, { "wrong_digest" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a", digest = "0".repeat(64))))
        call(handler, "appendChunk", appendArgs(h, 0, png))
        assertEquals("integrityCheckFailed", call(handler, "verifyWrite", verifyArgs(h)).errorCode)
        assertTrue(blobFiles(root, "owner_a").isEmpty())
        assertTrue(staging(root, "owner_a").listFiles().orEmpty().isEmpty())
        assertEquals("invalidState", call(handler, "appendChunk", appendArgs(h, 0, png)).errorCode)
    }
    @Test fun appendAfterSuccessfulVerificationIsRejected() {
        val handler = newHandler(); val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        call(handler, "appendChunk", appendArgs(h, 0, png))
        assertNull(call(handler, "verifyWrite", verifyArgs(h)).errorCode)
        assertEquals("invalidState", call(handler, "appendChunk", appendArgs(h, 8, byteArrayOf(1))).errorCode)
    }
    @Test fun secondCommitWithSameHandleIsRejected() {
        val root = temporaryFolder.newFolder("double-commit"); val handler = newHandler(root, { "double_commit" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        call(handler, "appendChunk", appendArgs(h, 0, png)); call(handler, "verifyWrite", verifyArgs(h))
        assertNull(call(handler, "commitAsset", commitArgs(h)).errorCode)
        assertEquals("invalidState", call(handler, "commitAsset", commitArgs(h)).errorCode)
        assertEquals(1, blobFiles(root, "owner_a").size)
    }
    @Test fun clientAssetDescriptionContradictingSavedSessionIsRejected() {
        val root = temporaryFolder.newFolder("mismatch"); val handler = newHandler(root)
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        call(handler, "appendChunk", appendArgs(h, 0, png)); call(handler, "verifyWrite", verifyArgs(h))
        assertEquals("invalidMetadata", call(handler, "commitAsset", commitArgs(h, assetId = "other_asset")).errorCode)
        assertTrue(blobFiles(root, "owner_a").isEmpty())
    }
}
