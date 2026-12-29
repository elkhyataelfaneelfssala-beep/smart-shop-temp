package com.smartshopdisplay.smart_shop_display.storage

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.file.Files
import java.nio.file.FileAlreadyExistsException
import java.time.Instant
import java.security.MessageDigest
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MediaStorageMethodHandlerTest {
    @get:Rule val temporaryFolder = TemporaryFolder()
    private lateinit var database: MediaCacheDatabase
    private lateinit var repository: MediaMetadataRepository

    @Before fun setUp() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        context.deleteDatabase(MediaCacheDatabase.DATABASE_NAME)
        database = MediaCacheDatabase(context)
        repository = MediaMetadataRepository(database)
    }

    @After fun tearDown() {
        database.close()
    }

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
        override fun linkNoReplace(source: File, destination: File): Boolean =
            try { Files.createLink(destination.toPath(), source.toPath()); true }
            catch (_: FileAlreadyExistsException) { false }
        override fun unlink(file: File) { Files.deleteIfExists(file.toPath()) }
        override fun syncDirectory(directory: File): Boolean = true
    }

    private val png = byteArrayOf(0x89.toByte(), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a)
    private fun sha(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { "%02x".format(it) }

    private fun newHandler(root: File = temporaryFolder.newFolder(),
        idGenerator: () -> String = { "session_" + System.nanoTime() },
        handleGenerator: () -> String = { "opaque_" + System.nanoTime() },
        fileOperations: AtomicMediaFileOperations = testFileOperations,
        recoveryRunner: (Long) -> Map<String, Any?> = { emptyMap() },
        readLeaseRegistry: MediaReadLeaseRegistry = MediaReadLeaseRegistry(),
        verifier: MediaSha256Verifier = MediaSha256Verifier()) =
        MediaStorageMethodHandler(
            storageInfoProvider = { mapOf("rootAvailable" to true, "totalBytes" to 1000L,
                "usedBytes" to 250L, "availableBytes" to 750L) },
            mediaFileStore = MediaFileStore(root, sessionIdGenerator = idGenerator,
                fileOperations = fileOperations, verifier = verifier),
            metadataRepository = repository,
            verifier = verifier,
            handleGenerator = handleGenerator,
            recoveryRunner = recoveryRunner,
            readLeaseRegistry = readLeaseRegistry,
        )

    private fun beginArgs(owner: String, assetId: String = "asset_1", bytes: ByteArray = png,
        digest: String = sha(bytes)) = mapOf<String, Any>(
        "protocolVersion" to 1, "ownerNamespace" to owner, "assetId" to assetId,
        "expectedBytes" to bytes.size.toLong(), "expectedSha256" to digest,
        "mimeType" to "image/png", "extension" to ".png")

    private val jpeg = byteArrayOf(0xff.toByte(), 0xd8.toByte(), 0xff.toByte(), 0xd9.toByte())
    private fun jpegBeginArgs(owner: String, extension: String) = mapOf<String, Any>(
        "protocolVersion" to 1, "ownerNamespace" to owner, "assetId" to "jpeg_asset",
        "expectedBytes" to jpeg.size.toLong(), "expectedSha256" to sha(jpeg),
        "mimeType" to "image/jpeg", "extension" to extension)

    private fun call(handler: MediaStorageMethodHandler, method: String, args: Map<String, Any?>): CapturingResult {
        val result = CapturingResult(); handler.onMethodCall(MethodCall(method, args), result); return result
    }
    private fun handle(result: CapturingResult): String {
        assertNull(result.errorCode); return (result.successValue as Map<*, *>)["writeHandle"] as String
    }
    private fun appendArgs(handle: String, offset: Long, bytes: ByteArray) =
        mapOf<String, Any>("protocolVersion" to 1, "writeHandle" to handle, "offset" to offset, "bytes" to bytes)
    private fun verifyArgs(handle: String) = mapOf("protocolVersion" to 1, "writeHandle" to handle)
    private fun commitArgs(handle: String, ownerId: String = "owner_a",
        extras: Map<String, Any> = emptyMap(), assetId: String = "asset_1") =
        mapOf<String, Any>("protocolVersion" to 1, "writeHandle" to handle, "asset" to
            (mapOf<String, Any>(
                "assetId" to assetId, "ownerId" to ownerId, "sha256" to sha(png),
                "mimeType" to "image/png", "extension" to "png", "byteSize" to png.size.toLong(),
            ) + extras))
    private fun staging(root: File, owner: String) = File(root, "media-cache/v1/owners/$owner/staging")
    private fun blobFiles(root: File, owner: String): List<File> {
        val dir = File(root, "media-cache/v1/owners/$owner/blobs")
        return dir.walkTopDown().filter { it.isFile }.toList()
    }
    private fun appendAndVerify(handler: MediaStorageMethodHandler, h: String) {
        call(handler, "appendChunk", appendArgs(h, 0, png))
        assertNull(call(handler, "verifyWrite", verifyArgs(h)).errorCode)
    }


    private fun videoHandler(root: File, measuredDurationMs: Long): MediaStorageMethodHandler {
        val videoBytes = byteArrayOf(0, 0, 0, 16) + "ftyp".toByteArray() + "isom".toByteArray()
        val digest = sha(videoBytes)
        val injectedVerifier = MediaSha256Verifier(
            durationReader = MediaDurationReader { DurationReadResult.Success(measuredDurationMs) }
        )
        return MediaStorageMethodHandler(
            storageInfoProvider = { mapOf("rootAvailable" to true, "totalBytes" to 1000L,
                "usedBytes" to 250L, "availableBytes" to 750L) },
            mediaFileStore = MediaFileStore(root, fileOperations = testFileOperations, verifier = injectedVerifier),
            metadataRepository = repository,
            verifier = injectedVerifier,
            handleGenerator = { "video_handle" },
        )
    }

    private fun videoBeginArgs(owner: String = "video_owner", assetId: String = "video_asset"): Map<String, Any> {
        val bytes = byteArrayOf(0, 0, 0, 16) + "ftyp".toByteArray() + "isom".toByteArray()
        return mapOf(
            "protocolVersion" to 1, "ownerNamespace" to owner, "assetId" to assetId,
            "expectedBytes" to bytes.size.toLong(), "expectedSha256" to sha(bytes),
            "mimeType" to "video/mp4", "extension" to ".mp4"
        )
    }

    private fun videoBytes() = byteArrayOf(0, 0, 0, 16) + "ftyp".toByteArray() + "isom".toByteArray()

    private fun videoCommitArgs(handle: String, declaredDurationMs: Long) =
        mapOf<String, Any>("protocolVersion" to 1, "writeHandle" to handle, "asset" to mapOf(
            "assetId" to "video_asset", "ownerId" to "video_owner",
            "sha256" to sha(videoBytes()), "mimeType" to "video/mp4",
            "extension" to "mp4", "byteSize" to videoBytes().size.toLong(),
            "durationMs" to declaredDurationMs
        ))

    @Test fun verifyWriteReturnsMeasuredDurationAndCommitPersistsMeasuredValue() {
        val root = temporaryFolder.newFolder("duration-persist")
        val handler = videoHandler(root, 20_000L)
        val handle = handle(call(handler, "beginWrite", videoBeginArgs()))
        call(handler, "appendChunk", appendArgs(handle, 0, videoBytes()))
        val verified = call(handler, "verifyWrite", verifyArgs(handle))
        assertNull(verified.errorCode)
        assertEquals(20_000L, (verified.successValue as Map<*, *>)["durationMs"])

        val committed = call(handler, "commitAsset", videoCommitArgs(handle, 20_500L))
        assertNull(committed.errorCode)
        assertEquals(20_000L, repository.getAsset("video_owner", "video_asset")?.durationMs)
    }

    @Test fun commitRejectsDeclaredVideoDurationOutsideOneSecondTolerance() {
        val root = temporaryFolder.newFolder("duration-outside-tolerance")
        val handler = videoHandler(root, 20_000L)
        val handle = handle(call(handler, "beginWrite", videoBeginArgs()))
        call(handler, "appendChunk", appendArgs(handle, 0, videoBytes()))
        assertNull(call(handler, "verifyWrite", verifyArgs(handle)).errorCode)
        assertEquals("integrityCheckFailed", call(handler, "commitAsset", videoCommitArgs(handle, 21_001L)).errorCode)
        assertNull(repository.getAsset("video_owner", "video_asset"))
    }

    @Test fun commitRejectsDeclaredVideoDurationAboveFiftyFiveSeconds() {
        val root = temporaryFolder.newFolder("duration-above-limit")
        val handler = videoHandler(root, 55_000L)
        val handle = handle(call(handler, "beginWrite", videoBeginArgs()))
        call(handler, "appendChunk", appendArgs(handle, 0, videoBytes()))
        assertNull(call(handler, "verifyWrite", verifyArgs(handle)).errorCode)
        assertEquals("invalidMetadata", call(handler, "commitAsset", videoCommitArgs(handle, 55_001L)).errorCode)
        assertNull(repository.getAsset("video_owner", "video_asset"))
    }

    @Test fun commitPersistsImageWithoutDuration() {
        val root = temporaryFolder.newFolder("image-no-duration")
        val handler = newHandler(root)
        val handle = handle(call(handler, "beginWrite", beginArgs("image_owner", "image_asset")))
        appendAndVerify(handler, handle)
        val committed = call(handler, "commitAsset", commitArgs(handle, ownerId = "image_owner", assetId = "image_asset"))
        assertNull(committed.errorCode)
        assertNull(repository.getAsset("image_owner", "image_asset")?.durationMs)
    }

    @Test fun runRecoveryReturnsCounterOnlyReportFromInjectedRunner() {
        var receivedAge = -1L
        val expected = mapOf<String, Any?>(
            "allStepsSucceeded" to true,
            "writeSessionCleanup" to mapOf(
                "succeeded" to true, "failure" to null,
                "report" to mapOf(
                    "incompleteStagingFilesDeleted" to 1,
                    "incompleteSessionRowsDeleted" to 2,
                    "committedStagingFilesDeleted" to 3,
                    "incompleteSessionRowsRetained" to 0,
                    "failedCount" to 0,
                    "isClean" to true,
                ),
            ),
            "orphanBlobCleanup" to mapOf(
                "succeeded" to true, "failure" to null,
                "report" to mapOf(
                    "deletedCount" to 4,
                    "retainedForAgeCount" to 5,
                    "registeredPreserved" to 6,
                    "failedCount" to 0,
                ),
            ),
            "missingAssetMarking" to mapOf(
                "succeeded" to true, "failure" to null,
                "report" to mapOf(
                    "newlyMarkedCount" to 7,
                    "alreadyMarkedCount" to 8,
                    "totalMissingCount" to 15,
                ),
            ),
            "finalAudit" to mapOf(
                "succeeded" to true, "failure" to null,
                "report" to mapOf(
                    "incompleteWritesWithStaging" to 9,
                    "publishedBlobsNotRegistered" to 10,
                    "registeredAssetsWithMissingFile" to 11,
                    "committedSessionsWithStaging" to 12,
                    "isClean" to false,
                ),
            ),
        )
        val handler = newHandler(recoveryRunner = { age ->
            receivedAge = age
            expected
        })
        val result = call(handler, "runRecovery", mapOf(
            "protocolVersion" to 1,
            "minimumOrphanBlobAgeMillis" to 86_400_000,
        ))
        assertNull(result.errorCode)
        assertEquals(86_400_000L, receivedAge)
        assertEquals(expected, result.successValue)
        assertFalse(result.successValue.toString().contains("relativePath"))
        assertFalse(result.successValue.toString().contains("ownerId"))
        assertFalse(result.successValue.toString().contains("assetId"))
    }

    @Test fun runRecoveryRejectsNegativeOrphanBlobAge() {
        var called = false
        val handler = newHandler(recoveryRunner = {
            called = true
            emptyMap()
        })
        val result = call(handler, "runRecovery", mapOf(
            "protocolVersion" to 1,
            "minimumOrphanBlobAgeMillis" to -1,
        ))
        assertEquals("invalidMetadata", result.errorCode)
        assertFalse(called)
    }

    @Test fun runRecoveryStepFailureUsesGenericFailureWithoutPaths() {
        val root = temporaryFolder.newFolder("recovery-failure")
        val coordinator = MediaRecoveryCoordinator(
            cleanWriteSessions = { throw IllegalStateException("private /data/user/0/app/cache/path") },
            cleanOrphanBlobs = { MediaOrphanBlobCleaner(database, root).clean(it) },
            markMissingAssets = { MediaAssetMissingBlobMarker(database, root).markMissingBlobAssets() },
            runFinalAudit = { MediaRecoveryAuditor(database, root).audit() },
        )
        val handler = newHandler(root, recoveryRunner = { age ->
            MediaRecoveryCoordinator.toWireMap(coordinator.run(age))
        })
        val result = call(handler, "runRecovery", mapOf(
            "protocolVersion" to 1,
            "minimumOrphanBlobAgeMillis" to 86_400_000,
        ))
        assertNull(result.errorCode)
        val report = result.successValue as Map<*, *>
        assertEquals(false, report["allStepsSucceeded"])
        val step = report["writeSessionCleanup"] as Map<*, *>
        assertEquals(false, step["succeeded"])
        assertEquals("stepFailed", step["failure"])
        assertNull(step["report"])
        assertFalse(result.successValue.toString().contains("/data/user/0"))
        assertFalse(result.successValue.toString().contains("private"))
        assertFalse(result.successValue.toString().contains("relativePath"))
        assertFalse(result.successValue.toString().contains("ownerId"))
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
        val handler = MediaStorageMethodHandler(
            storageInfoProvider = { throw MediaStorageException(MediaStorageException.Reason.MEDIA_READ_FAILED) },
            mediaFileStore = MediaFileStore(temporaryFolder.newFolder()),
            metadataRepository = repository,
        )
        val result = call(handler, "resolveStorageInfo", mapOf("protocolVersion" to 1))
        assertEquals("platformFailure", result.errorCode); assertFalse(result.errorMessage.orEmpty().contains("/")); assertNull(result.errorDetails)
    }
    @Test fun successfulBeginReturnsOpaqueHandleAndDurablyRegistersOwnerAndSession() {
        val root = temporaryFolder.newFolder("opaque")
        val result = call(newHandler(root, { "internal_session_id" }, { "opaque_handle_value" }), "beginWrite", beginArgs("owner_a"))
        val value = result.successValue as Map<*, *>; assertEquals("opaque_handle_value", value["writeHandle"])
        assertFalse(value.toString().contains(root.absolutePath))
        assertTrue(staging(root, "owner_a").resolve("internal_session_id.part").isFile)
        val session = repository.getWriteSession("owner_a", "internal_session_id")
        assertEquals("OPEN", session?.state)
        assertEquals("asset_1", session?.assetId)
        assertEquals(8L, session?.expectedByteSize)
        assertNotNull(repository.getWriteSession("owner_a", "internal_session_id"))
    }
    @Test fun beginWriteNormalizesBareJpgExtensionAndVerifierAcceptsStoredDotJpg() {
        val root = temporaryFolder.newFolder("jpg-bare-extension")
        val handler = newHandler(root, { "jpg_bare_session" }, { "jpg_bare_handle" })
        val begun = call(handler, "beginWrite", jpegBeginArgs("owner_jpg_bare", "jpg"))
        val handle = handle(begun)
        assertNull(call(handler, "appendChunk", appendArgs(handle, 0, jpeg)).errorCode)

        val verified = call(handler, "verifyWrite", verifyArgs(handle))
        assertNull(verified.errorCode)
        val metadata = verified.successValue as Map<*, *>
        assertEquals(sha(jpeg), metadata["sha256"])
        assertEquals(jpeg.size.toLong(), metadata["byteSize"])
        assertEquals("image/jpeg", metadata["mimeType"])
        assertEquals("VERIFYING", repository.getWriteSession("owner_jpg_bare", "jpg_bare_session")?.state)
    }

    @Test fun beginWriteKeepsAlreadyDottedJpgExtensionWithoutDoubleDot() {
        val root = temporaryFolder.newFolder("jpg-dotted-extension")
        val handler = newHandler(root, { "jpg_dotted_session" }, { "jpg_dotted_handle" })
        val begun = call(handler, "beginWrite", jpegBeginArgs("owner_jpg_dotted", ".jpg"))
        val handle = handle(begun)
        assertNull(call(handler, "appendChunk", appendArgs(handle, 0, jpeg)).errorCode)

        val verified = call(handler, "verifyWrite", verifyArgs(handle))
        assertNull(verified.errorCode)
        val metadata = verified.successValue as Map<*, *>
        assertEquals(sha(jpeg), metadata["sha256"])
        assertEquals(jpeg.size.toLong(), metadata["byteSize"])
        assertEquals("image/jpeg", metadata["mimeType"])
        assertEquals("VERIFYING", repository.getWriteSession("owner_jpg_dotted", "jpg_dotted_session")?.state)
    }

    @Test fun beginWriteStillRejectsUnsupportedMediaExtensionAsInvalidMetadata() {
        val root = temporaryFolder.newFolder("unsupported-extension")
        val handler = newHandler(root, { "unsupported_session" }, { "unsupported_handle" })
        val result = call(handler, "beginWrite", jpegBeginArgs("owner_unsupported", ".gif"))

        assertEquals("invalidMetadata", result.errorCode)
        assertNull(repository.getWriteSession("owner_unsupported", "unsupported_session"))
        assertTrue(staging(root, "owner_unsupported").listFiles().orEmpty().isEmpty())
    }

    @Test fun appendsTwoChunksInCorrectOrderThroughHandler() {
        val root = temporaryFolder.newFolder("chunks"); val handler = newHandler(root, { "two_chunks" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        assertNull(call(handler, "appendChunk", appendArgs(h, 0, png.copyOfRange(0, 4))).errorCode)
        assertNull(call(handler, "appendChunk", appendArgs(h, 4, png.copyOfRange(4, 8))).errorCode)
        assertArrayEquals(png, staging(root, "owner_a").resolve("two_chunks.part").readBytes())
    }
    @Test fun rejectsChunkLargerThanContractLimit() {
        val handler = newHandler(); val data = ByteArray(MediaStorageChannelContract.MAX_CHUNK_BYTES + 1)
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a", bytes = data)))
        assertEquals("invalidMetadata", call(handler, "appendChunk", appendArgs(h, 0, data)).errorCode)
    }
    @Test fun rejectsEmptyChunk() {
        val handler = newHandler(); val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        assertEquals("invalidMetadata", call(handler, "appendChunk", appendArgs(h, 0, byteArrayOf())).errorCode)
    }
    @Test fun rejectsUnknownHandle() {
        assertEquals("invalidState", call(newHandler(), "appendChunk", appendArgs("unknown_handle", 0, byteArrayOf(1))).errorCode)
    }
    @Test fun removeStagingThenAppendReturnsContractError() {
        val root = temporaryFolder.newFolder("remove"); val handler = newHandler(root, { "remove_session" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        assertNull(call(handler, "removeStaging", verifyArgs(h)).errorCode)
        assertFalse(staging(root, "owner_a").resolve("remove_session.part").exists())
        assertEquals("invalidState", call(handler, "appendChunk", appendArgs(h, 0, byteArrayOf(1))).errorCode)
        assertEquals("ABORTED", repository.getWriteSession("owner_a", "remove_session")?.state)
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
        assertEquals("owner_a", repository.getWriteSession("owner_a", "owner_session_1")?.ownerId)
        assertNull(repository.getWriteSession("owner_a", "owner_session_2"))
        assertNull(repository.getWriteSession("owner_b", "owner_session_1"))
    }

    @Test fun fullBeginAppendVerifyCommitRegistersAssetAndCommitsOwnerScopedSession() {
        val root = temporaryFolder.newFolder("full-cycle")
        val handler = newHandler(root, { "full_cycle" }, { "full_handle" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        appendAndVerify(handler, h)
        assertEquals("VERIFYING", repository.getWriteSession("owner_a", "full_cycle")?.state)
        val committed = call(handler, "commitAsset", commitArgs(h, extras = mapOf(
            "widthPx" to 640, "heightPx" to 480,
            "expiresAt" to "2027-01-01T00:00:00Z",
        )))
        assertNull(committed.errorCode)
        val result = committed.successValue as Map<*, *>
        assertEquals(true, result["sqliteRegistered"])
        assertEquals("VERIFIED", result["state"])
        assertEquals("2027-01-01T00:00:00Z", repository.getAsset("owner_a", "asset_1")?.expiresAt)
        assertEquals(640, repository.getAsset("owner_a", "asset_1")?.widthPx)
        assertEquals(480, repository.getAsset("owner_a", "asset_1")?.heightPx)
        assertNotNull(repository.getAsset("owner_a", "asset_1")?.createdAt)
        assertNotNull(repository.getAsset("owner_a", "asset_1")?.verifiedAt)
        assertEquals("COMMITTED", repository.getWriteSession("owner_a", "full_cycle")?.state)
        assertEquals(1, blobFiles(root, "owner_a").size)
        assertTrue(staging(root, "owner_a").listFiles().orEmpty().isEmpty())
        assertEquals("invalidState", call(handler, "commitAsset", commitArgs(h)).errorCode)
    }

    private fun commitTestAsset(handler: MediaStorageMethodHandler, owner: String, assetId: String = "asset_1"): Map<*, *> {
        val h = handle(call(handler, "beginWrite", beginArgs(owner, assetId)))
        appendAndVerify(handler, h)
        val result = call(handler, "commitAsset", commitArgs(h, ownerId = owner, assetId = assetId))
        assertNull(result.errorCode)
        return result.successValue as Map<*, *>
    }

    @Test fun deactivateActivePlaylistRetiresTheOwnerScreenPlaylist() {
        val handler = newHandler(temporaryFolder.newFolder("deactivate-playlist"))
        commitTestAsset(handler, "owner_playlist", "asset_playlist")
        val activated = call(handler, "createAndActivatePlaylist", mapOf(
            "protocolVersion" to 1,
            "ownerId" to "owner_playlist",
            "screenId" to "screen_playlist",
            "playlistId" to "playlist_to_retire",
            "revision" to 1L,
            "manifestSha256" to sha(png),
            "generatedAt" to "2026-12-28T00:00:00Z",
            "expiresAt" to null,
            "items" to listOf(mapOf(
                "assetId" to "asset_playlist",
                "position" to 0,
                "isRequired" to true,
                "durationOverrideMs" to null,
            )),
        ))
        assertNull(activated.errorCode)

        val retired = call(handler, "deactivateActivePlaylist", mapOf(
            "protocolVersion" to 1,
            "ownerId" to "owner_playlist",
            "screenId" to "screen_playlist",
        ))
        assertNull(retired.errorCode)
        val active = call(handler, "getActivePlaylist", mapOf(
            "protocolVersion" to 1,
            "ownerId" to "owner_playlist",
            "screenId" to "screen_playlist",
        ))
        assertNull(active.errorCode)
        assertNull(active.successValue)
    }

    @Test fun createAndActivatePlaylistReturnsExactlyAllowedItemResultKeys() {
        val handler = newHandler(temporaryFolder.newFolder("playlist-item-result-keys"))
        commitTestAsset(handler, "owner_playlist", "asset_playlist")

        val result = call(handler, "createAndActivatePlaylist", mapOf(
            "protocolVersion" to 1,
            "ownerId" to "owner_playlist",
            "screenId" to "screen_playlist",
            "playlistId" to "playlist_result_keys",
            "revision" to 1L,
            "manifestSha256" to sha(png),
            "generatedAt" to "2026-12-28T00:00:00Z",
            "expiresAt" to null,
            "items" to listOf(mapOf(
                "assetId" to "asset_playlist",
                "position" to 0,
                "isRequired" to true,
                "durationOverrideMs" to null,
            )),
        ))

        assertNull(result.errorCode)
        val response = result.successValue as Map<*, *>
        val items = response["items"] as List<*>
        assertEquals(1, items.size)
        val item = items.single() as Map<*, *>
        assertEquals(
            setOf("assetId", "position", "isRequired", "durationOverrideMs"),
            item.keys,
        )
        assertFalse(item.containsKey("ownerId"))
        assertFalse(item.containsKey("screenId"))
        assertFalse(item.containsKey("playlistId"))
    }

    @Test fun listAssetsReturnsOnlyRequestedOwnerRecords() {
        val root = temporaryFolder.newFolder("list-owner-isolation")
        val handler = newHandler(root)
        commitTestAsset(handler, "owner_a", "asset_a")
        commitTestAsset(handler, "owner_b", "asset_b")

        val listedA = call(handler, "listAssets", mapOf("protocolVersion" to 1, "ownerId" to "owner_a"))
        assertNull(listedA.errorCode)
        val assetsA = listedA.successValue as List<*>
        assertEquals(1, assetsA.size)
        assertEquals("owner_a", (assetsA.single() as Map<*, *>)["ownerId"])
        assertEquals("asset_a", (assetsA.single() as Map<*, *>)["assetId"])

        val listedUnknown = call(handler, "listAssets", mapOf("protocolVersion" to 1, "ownerId" to "owner_unknown"))
        assertNull(listedUnknown.errorCode)
        assertTrue((listedUnknown.successValue as List<*>).isEmpty())
    }

    @Test fun resolveAssetReturnsVerifiedPathAndMetadataForMatchingOwner() {
        val root = temporaryFolder.newFolder("resolve-success")
        val handler = newHandler(root)
        val committed = commitTestAsset(handler, "owner_a")
        val result = call(handler, "resolveAsset", mapOf(
            "protocolVersion" to 1, "ownerId" to "owner_a", "assetId" to "asset_1"))
        assertNull(result.errorCode)
        val resolved = result.successValue as Map<*, *>
        assertEquals("owner_a", resolved["ownerId"])
        assertEquals("asset_1", resolved["assetId"])
        assertEquals(8L, resolved["byteSize"])
        val path = resolved["filePath"] as String
        assertTrue(File(path).isFile)
        assertEquals(committed["state"], resolved["state"])
    }

    @Test fun resolveAssetDistinguishesMissingForeignMissingFileAndErrorState() {
        val root = temporaryFolder.newFolder("resolve-errors")
        val handler = newHandler(root)
        commitTestAsset(handler, "owner_a", "owned_asset")
        commitTestAsset(handler, "owner_b", "foreign_asset")

        assertEquals("assetNotFound", call(handler, "resolveAsset", mapOf(
            "protocolVersion" to 1, "ownerId" to "owner_a", "assetId" to "absent")).errorCode)
        assertEquals("assetOwnerMismatch", call(handler, "resolveAsset", mapOf(
            "protocolVersion" to 1, "ownerId" to "owner_a", "assetId" to "foreign_asset")).errorCode)

        val owned = repository.getAsset("owner_a", "owned_asset")!!
        File(root, owned.blobRelativePath).delete()
        assertEquals("assetFileMissing", call(handler, "resolveAsset", mapOf(
            "protocolVersion" to 1, "ownerId" to "owner_a", "assetId" to "owned_asset")).errorCode)

        database.writableDatabase.execSQL(
            "UPDATE media_assets SET state = 'ERROR' WHERE owner_id = ? AND asset_id = ?",
            arrayOf("owner_a", "owned_asset"),
        )
        assertEquals("assetInErrorState", call(handler, "resolveAsset", mapOf(
            "protocolVersion" to 1, "ownerId" to "owner_a", "assetId" to "owned_asset")).errorCode)
    }

    @Test fun readMethodsRejectInvalidOwnerAndAssetArguments() {
        val handler = newHandler()
        assertEquals("invalidMetadata", call(handler, "listAssets", mapOf(
            "protocolVersion" to 1, "ownerId" to "")).errorCode)
        assertEquals("invalidMetadata", call(handler, "resolveAsset", mapOf(
            "protocolVersion" to 1, "ownerId" to "owner_a", "assetId" to "../escape")).errorCode)
    }

    @Test fun databaseRegistrationFailureAfterPublicationLeavesBlobAndDoesNotClaimSuccess() {
        val root = temporaryFolder.newFolder("registration-failure")
        val handler = newHandler(root, { "registration_failure" }, { "failure_handle" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        appendAndVerify(handler, h)
        database.writableDatabase.execSQL(
            """CREATE TRIGGER fail_asset_insert_for_test BEFORE INSERT ON media_assets
               BEGIN SELECT RAISE(ABORT, 'injected metadata failure'); END"""
        )
        val result = call(handler, "commitAsset", commitArgs(h))
        assertEquals("platformFailure", result.errorCode)
        assertNull(result.successValue)
        assertEquals(1, blobFiles(root, "owner_a").size)
        assertNull(repository.getAsset("owner_a", "asset_1"))
        assertEquals("VERIFYING", repository.getWriteSession("owner_a", "registration_failure")?.state)
    }

    @Test fun ownerMismatchIsRejectedBeforePublishingAndCannotCommitAnotherOwnersSession() {
        val root = temporaryFolder.newFolder("owner-mismatch")
        val handler = newHandler(root, { "owner_session" }, { "owner_handle" })
        val h = handle(call(handler, "beginWrite", beginArgs("owner_b")))
        appendAndVerify(handler, h)
        assertEquals("invalidMetadata", call(handler, "commitAsset", commitArgs(h, ownerId = "owner_a")).errorCode)
        assertTrue(blobFiles(root, "owner_b").isEmpty())
        assertTrue(blobFiles(root, "owner_a").isEmpty())
        assertEquals("VERIFYING", repository.getWriteSession("owner_b", "owner_session")?.state)
        assertNull(repository.getWriteSession("owner_a", "owner_session"))
    }


    private fun deleteArgs(owner: String, assetId: String) =
        mapOf("protocolVersion" to 1, "ownerId" to owner, "assetId" to assetId)

    @Test fun deleteAssetRejectsReadyPlaylistProtectionAndPreservesAssetAndFile() {
        val root = temporaryFolder.newFolder("delete-ready-protected")
        val handler = newHandler(root)
        commitTestAsset(handler, "owner_ready", "ready_asset")
        val blob = blobFiles(root, "owner_ready").single()
        val manifest = sha(png)
        repository.createDraftPlaylist(
            ownerId = "owner_ready", screenId = "screen_ready", playlistId = "playlist_ready",
            revision = 1, manifestSha256 = manifest, generatedAt = "2026-12-26T00:00:00Z",
            createdAt = "2026-12-26T00:00:00Z",
        )
        repository.addPlaylistItem(
            ownerId = "owner_ready", screenId = "screen_ready", playlistId = "playlist_ready",
            item = PlaylistItemMetadata(assetId = "ready_asset", position = 0),
        )
        database.writableDatabase.execSQL(
            "UPDATE playlists SET state = 'READY' WHERE owner_id = ? AND screen_id = ? AND playlist_id = ?",
            arrayOf("owner_ready", "screen_ready", "playlist_ready"),
        )

        val rejected = call(handler, "deleteAsset", deleteArgs("owner_ready", "ready_asset"))
        assertEquals("assetInUse", rejected.errorCode)
        assertNull(rejected.successValue)
        assertNotNull(repository.getAsset("owner_ready", "ready_asset"))
        assertTrue(blob.isFile)

        // READY playlist rows retain their item FK even after protection changes; deletion
        // after playlist retirement is not a valid success fixture under the current schema.

    }

    @Test fun deleteAssetRejectsActivePlaylistProtectionAndPreservesAssetAndFile() {
        val root = temporaryFolder.newFolder("delete-active-protected")
        val handler = newHandler(root)
        commitTestAsset(handler, "owner_active", "active_asset")
        val blob = blobFiles(root, "owner_active").single()
        repository.createDraftPlaylist(
            ownerId = "owner_active", screenId = "screen_active", playlistId = "playlist_active",
            revision = 1, manifestSha256 = sha(png), generatedAt = "2026-12-26T00:00:00Z",
            createdAt = "2026-12-26T00:00:00Z",
        )
        repository.addPlaylistItem(
            ownerId = "owner_active", screenId = "screen_active", playlistId = "playlist_active",
            item = PlaylistItemMetadata(assetId = "active_asset", position = 0),
        )
        repository.activatePlaylist(
            ownerId = "owner_active", screenId = "screen_active", playlistId = "playlist_active",
            activatedAt = "2026-12-26T00:00:01Z",
        )

        val rejected = call(handler, "deleteAsset", deleteArgs("owner_active", "active_asset"))
        assertEquals("assetInUse", rejected.errorCode)
        assertNull(rejected.successValue)
        assertNotNull(repository.getAsset("owner_active", "active_asset"))
        assertTrue(blob.isFile)

        // ACTIVE playlist rows retain their item FK; this test verifies refusal and preservation.

    }

    @Test fun deleteAssetRemovesUnsharedBlobFileAndReturnsCompleteOutcome() {
        val root = temporaryFolder.newFolder("delete-file")
        val handler = newHandler(root)
        commitTestAsset(handler, "owner_a", "delete_me")
        val blob = blobFiles(root, "owner_a").single()
        val result = call(handler, "deleteAsset", deleteArgs("owner_a", "delete_me"))
        assertNull(result.errorCode)
        val outcome = result.successValue as Map<*, *>
        assertEquals(true, outcome["assetDeleted"])
        assertEquals(true, outcome["blobDeleted"])
        assertEquals(false, outcome["blobStillReferenced"])
        assertEquals(true, outcome["fileDeleted"])
        assertEquals(false, outcome["filePendingRecovery"])
        assertFalse(blob.exists())
    }

    @Test fun deleteAssetKeepsSharedBlobFile() {
        val root = temporaryFolder.newFolder("delete-shared")
        val handler = newHandler(root)
        commitTestAsset(handler, "owner_a", "shared_one")
        commitTestAsset(handler, "owner_a", "shared_two")
        val blob = blobFiles(root, "owner_a").single()
        val result = call(handler, "deleteAsset", deleteArgs("owner_a", "shared_one"))
        assertNull(result.errorCode)
        val outcome = result.successValue as Map<*, *>
        assertEquals(true, outcome["assetDeleted"])
        assertEquals(false, outcome["blobDeleted"])
        assertEquals(true, outcome["blobStillReferenced"])
        assertEquals(false, outcome["fileDeleted"])
        assertEquals(false, outcome["filePendingRecovery"])
        assertTrue(blob.isFile)
        assertNotNull(repository.getAsset("owner_a", "shared_two"))
    }

    @Test fun deleteAssetTreatsAlreadyMissingBlobFileAsDeleted() {
        val root = temporaryFolder.newFolder("delete-missing")
        val handler = newHandler(root)
        commitTestAsset(handler, "owner_a", "missing_file")
        val blob = blobFiles(root, "owner_a").single()
        assertTrue(blob.delete())
        val result = call(handler, "deleteAsset", deleteArgs("owner_a", "missing_file"))
        assertNull(result.errorCode)
        val outcome = result.successValue as Map<*, *>
        assertEquals(true, outcome["assetDeleted"])
        assertEquals(true, outcome["blobDeleted"])
        assertEquals(true, outcome["fileDeleted"])
        assertEquals(false, outcome["filePendingRecovery"])
    }

    @Test fun deleteAssetReportsFileCleanupFailureForRecoveryWithoutFailingDeletion() {
        val root = temporaryFolder.newFolder("delete-failure")
        var failUnlink = false
        val operations = object : AtomicMediaFileOperations {
            override fun linkNoReplace(source: File, destination: File): Boolean =
                testFileOperations.linkNoReplace(source, destination)
            override fun unlink(file: File) {
                if (failUnlink && file.parentFile?.path?.contains(File.separator + "blobs" + File.separator) == true) {
                    throw java.io.IOException("injected unlink failure")
                }
                testFileOperations.unlink(file)
            }
            override fun syncDirectory(directory: File): Boolean = testFileOperations.syncDirectory(directory)
        }
        val handler = newHandler(root, fileOperations = operations)
        commitTestAsset(handler, "owner_a", "cleanup_pending")
        val blob = blobFiles(root, "owner_a").single()
        failUnlink = true
        val result = call(handler, "deleteAsset", deleteArgs("owner_a", "cleanup_pending"))
        assertNull(result.errorCode)
        val outcome = result.successValue as Map<*, *>
        assertEquals(true, outcome["assetDeleted"])
        assertEquals(true, outcome["blobDeleted"])
        assertEquals(false, outcome["blobStillReferenced"])
        assertEquals(false, outcome["fileDeleted"])
        assertEquals(true, outcome["filePendingRecovery"])
        assertTrue(blob.isFile)
        assertNull(repository.getAsset("owner_a", "cleanup_pending"))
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
        appendAndVerify(handler, h)
        assertEquals("invalidState", call(handler, "appendChunk", appendArgs(h, 8, byteArrayOf(1))).errorCode)
    }

    private fun openArgs(owner: String, assetId: String) =
        mapOf("protocolVersion" to 1, "ownerId" to owner, "assetId" to assetId)

    private fun closeArgs(readHandle: String) =
        mapOf("protocolVersion" to 1, "readHandle" to readHandle)

    private fun openHandle(result: CapturingResult): String {
        assertNull(result.errorCode)
        val value = result.successValue as Map<*, *>
        return value["readHandle"] as String
    }

    @Test fun openAssetReturnsOnlyOpaqueHandleAndSafeMediaMetadata() {
        val root = temporaryFolder.newFolder("read-open-success")
        val handler = newHandler(root)
        commitTestAsset(handler, "read_owner", "read_asset")
        val result = call(handler, "openAsset", openArgs("read_owner", "read_asset"))

        assertNull(result.errorCode)
        val response = result.successValue as Map<*, *>
        assertEquals(setOf("readHandle", "byteSize", "mimeType"), response.keys)
        assertEquals(8L, response["byteSize"])
        assertEquals("image/png", response["mimeType"])
        val handle = response["readHandle"] as String
        assertTrue(handle.matches(Regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$")))
        assertFalse(response.toString().contains("read_owner"))
        assertFalse(response.toString().contains("read_asset"))
        assertFalse(response.toString().contains(root.absolutePath))
    }

    @Test fun openAssetRejectsStatesOtherThanVerifiedOrActive() {
        val root = temporaryFolder.newFolder("read-open-state")
        val handler = newHandler(root)
        commitTestAsset(handler, "state_owner", "state_asset")
        fun transitionTo(state: String) {
            database.writableDatabase.execSQL(
                "UPDATE media_assets SET state = ? WHERE owner_id = ? AND asset_id = ?",
                arrayOf(state, "state_owner", "state_asset"),
            )
        }

        // Follow only transitions admitted by trg_media_asset_state_transition.
        // VERIFIED -> STAGED is intentionally not legal; reach STAGED through ERROR.
        transitionTo("ERROR")
        transitionTo("STAGED")
        assertEquals("invalidState", call(handler, "openAsset", openArgs("state_owner", "state_asset")).errorCode)

        transitionTo("DOWNLOADING")
        assertEquals("invalidState", call(handler, "openAsset", openArgs("state_owner", "state_asset")).errorCode)

        transitionTo("VERIFIED")
        transitionTo("EXPIRED")
        assertEquals("invalidState", call(handler, "openAsset", openArgs("state_owner", "state_asset")).errorCode)

        transitionTo("ERROR")
        assertEquals("assetInErrorState", call(handler, "openAsset", openArgs("state_owner", "state_asset")).errorCode)

        transitionTo("STAGED")
        transitionTo("DOWNLOADING")
        transitionTo("VERIFIED")
        transitionTo("ACTIVE")
        assertNull(call(handler, "openAsset", openArgs("state_owner", "state_asset")).errorCode)
    }

    @Test fun openAssetRejectsExpiredAsset() {
        val root = temporaryFolder.newFolder("read-open-expired")
        val handler = newHandler(root)
        val h = handle(call(handler, "beginWrite", beginArgs("expiry_owner", "expiry_asset")))
        appendAndVerify(handler, h)
        val expiredAt = Instant.now().minusSeconds(60).toString()
        val committed = call(handler, "commitAsset", commitArgs(
            h, ownerId = "expiry_owner", assetId = "expiry_asset",
            extras = mapOf("expiresAt" to expiredAt),
        ))
        assertNull(committed.errorCode)
        assertEquals("invalidState", call(handler, "openAsset", openArgs("expiry_owner", "expiry_asset")).errorCode)
    }

    @Test fun openAssetRejectsForeignOwnerAndMissingFile() {
        val root = temporaryFolder.newFolder("read-open-errors")
        val handler = newHandler(root)
        commitTestAsset(handler, "actual_owner", "foreign_asset")
        assertEquals("assetOwnerMismatch", call(handler, "openAsset", openArgs("other_owner", "foreign_asset")).errorCode)

        val record = repository.getAsset("actual_owner", "foreign_asset")!!
        File(root, record.blobRelativePath).delete()
        assertEquals("assetFileMissing", call(handler, "openAsset", openArgs("actual_owner", "foreign_asset")).errorCode)
    }

    @Test fun openAssetAtLeaseCapacityReturnsBusy() {
        val root = temporaryFolder.newFolder("read-open-capacity")
        val registry = MediaReadLeaseRegistry(monotonicNowMillis = { 0L })
        val handler = newHandler(root, readLeaseRegistry = registry)
        commitTestAsset(handler, "capacity_owner", "capacity_asset")

        repeat(MediaReadLeaseRegistry.MAX_OPEN_LEASES) {
            assertNull(call(handler, "openAsset", openArgs("capacity_owner", "capacity_asset")).errorCode)
        }
        assertEquals("busy", call(handler, "openAsset", openArgs("capacity_owner", "capacity_asset")).errorCode)
    }

    @Test fun deleteAssetIsBlockedByReadLeaseAndPreservesAssetAndBlob() {
        val root = temporaryFolder.newFolder("read-delete-protected")
        val handler = newHandler(root)
        commitTestAsset(handler, "lease_owner", "leased_asset")
        val blob = blobFiles(root, "lease_owner").single()
        val handle = openHandle(call(handler, "openAsset", openArgs("lease_owner", "leased_asset")))

        assertEquals("assetInUse", call(handler, "deleteAsset", deleteArgs("lease_owner", "leased_asset")).errorCode)
        assertNotNull(repository.getAsset("lease_owner", "leased_asset"))
        assertTrue(blob.isFile)

        assertNull(call(handler, "closeAsset", closeArgs(handle)).errorCode)
        val deleted = call(handler, "deleteAsset", deleteArgs("lease_owner", "leased_asset"))
        assertNull(deleted.errorCode)
        assertNull(repository.getAsset("lease_owner", "leased_asset"))
        assertFalse(blob.exists())
    }

    @Test fun deleteAssetSucceedsAfterReadLeaseExpiresLazily() {
        val root = temporaryFolder.newFolder("read-delete-expired")
        val clock = object { var now = 100L }
        val registry = MediaReadLeaseRegistry(monotonicNowMillis = { clock.now })
        val handler = newHandler(root, readLeaseRegistry = registry)
        commitTestAsset(handler, "expiry_lease_owner", "expiry_lease_asset")
        val blob = blobFiles(root, "expiry_lease_owner").single()
        val handle = openHandle(call(handler, "openAsset", openArgs("expiry_lease_owner", "expiry_lease_asset")))

        clock.now += MediaReadLeaseRegistry.LEASE_DURATION_MILLIS
        val deleted = call(handler, "deleteAsset", deleteArgs("expiry_lease_owner", "expiry_lease_asset"))
        assertNull(deleted.errorCode)
        assertNull(repository.getAsset("expiry_lease_owner", "expiry_lease_asset"))
        assertFalse(blob.exists())
        assertNull(call(handler, "closeAsset", closeArgs(handle)).errorCode)
    }

    @Test fun closeAssetIsIdempotentForRepeatedAndUnknownHandles() {
        val root = temporaryFolder.newFolder("read-close-idempotent")
        val handler = newHandler(root)
        commitTestAsset(handler, "close_owner", "close_asset")
        val handle = openHandle(call(handler, "openAsset", openArgs("close_owner", "close_asset")))

        assertNull(call(handler, "closeAsset", closeArgs(handle)).errorCode)
        assertNull(call(handler, "closeAsset", closeArgs(handle)).errorCode)
        assertNull(call(handler, "closeAsset", closeArgs("unknown-random-handle")).errorCode)
    }

    @Test fun clientAssetDescriptionContradictingSavedSessionIsRejectedBeforePublication() {
        val root = temporaryFolder.newFolder("mismatch"); val handler = newHandler(root)
        val h = handle(call(handler, "beginWrite", beginArgs("owner_a")))
        appendAndVerify(handler, h)
        val bad = mapOf<String, Any>("protocolVersion" to 1, "writeHandle" to h, "asset" to
            mapOf("assetId" to "other_asset", "ownerId" to "owner_a", "sha256" to sha(png),
                "mimeType" to "image/png", "extension" to "png", "byteSize" to 8L))
        assertEquals("invalidMetadata", call(handler, "commitAsset", bad).errorCode)
        assertTrue(blobFiles(root, "owner_a").isEmpty())
    }
}
