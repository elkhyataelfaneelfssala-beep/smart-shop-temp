package com.smartshopdisplay.smart_shop_display.storage

import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.time.Instant
import java.util.UUID

fun interface MediaStorageInfoProvider { fun resolve(): Map<String, Any?> }

class AndroidMediaStorageInfoProvider(private val appPrivateRoot: File) : MediaStorageInfoProvider {
    override fun resolve(): Map<String, Any?> {
        try {
            val rootAvailable = appPrivateRoot.isDirectory && appPrivateRoot.canWrite()
            val stats = StatFs(appPrivateRoot.absolutePath)
            val totalBytes = stats.totalBytes.coerceAtLeast(0L)
            val availableBytes = stats.availableBytes.coerceIn(0L, totalBytes)
            return mapOf("rootAvailable" to rootAvailable, "totalBytes" to totalBytes,
                "usedBytes" to (totalBytes - availableBytes), "availableBytes" to availableBytes)
        } catch (_: Exception) {
            throw MediaStorageException(MediaStorageException.Reason.MEDIA_READ_FAILED)
        }
    }
}

private data class ActiveMediaWrite(
    val handle: String,
    val ownerNamespace: String,
    val assetId: String,
    val expectedBytes: Long,
    val expectedSha256: String,
    val mimeType: String,
    val extension: String,
    val session: MediaWriteSession,
    var verified: Boolean = false,
    var verifiedDurationMs: Long? = null,
)

class MediaStorageMethodHandler(
    private val storageInfoProvider: MediaStorageInfoProvider,
    private val mediaFileStore: MediaFileStore,
    private val metadataRepository: MediaMetadataRepository,
    private val verifier: MediaSha256Verifier = MediaSha256Verifier(),
    private val handleGenerator: () -> String = { UUID.randomUUID().toString() },
    private val recoveryRunner: (Long) -> Map<String, Any?> = {
        throw UnsupportedOperationException("Recovery runner is not configured")
    },
    private val readLeaseRegistry: MediaReadLeaseRegistry = MediaReadLeaseRegistry(),
) : MethodChannel.MethodCallHandler {
    private val sessions = mutableMapOf<String, ActiveMediaWrite>()


    @Synchronized
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val requiredArguments = MediaStorageChannelContract.METHOD_ARGUMENTS[call.method]
        if (requiredArguments == null) { result.notImplemented(); return }
        try {
            val arguments = validateEnvelope(call.arguments, requiredArguments)
            when (call.method) {
                MediaStorageChannelContract.METHOD_RESOLVE_STORAGE_INFO ->
                    result.success(storageInfoProvider.resolve())
                MediaStorageChannelContract.METHOD_BEGIN_WRITE -> result.success(beginWrite(arguments))
                MediaStorageChannelContract.METHOD_APPEND_CHUNK -> {
                    appendChunk(arguments); result.success(null)
                }
                MediaStorageChannelContract.METHOD_VERIFY_WRITE ->
                    result.success(verifyWrite(arguments))
                MediaStorageChannelContract.METHOD_COMMIT_ASSET ->
                    result.success(commitAsset(arguments))
                MediaStorageChannelContract.METHOD_REMOVE_STAGING -> {
                    removeStaging(arguments); result.success(null)
                }
                MediaStorageChannelContract.METHOD_LIST_ASSETS -> result.success(listAssets(arguments))
                MediaStorageChannelContract.METHOD_RESOLVE_ASSET -> result.success(resolveAsset(arguments))
                MediaStorageChannelContract.METHOD_DELETE_ASSET -> result.success(deleteAsset(arguments))
                MediaStorageChannelContract.METHOD_OPEN_ASSET -> result.success(openAsset(arguments))
                MediaStorageChannelContract.METHOD_CLOSE_ASSET -> {
                    closeAsset(arguments); result.success(null)
                }
                MediaStorageChannelContract.METHOD_RUN_RECOVERY -> result.success(runRecovery(arguments))
                MediaStorageChannelContract.METHOD_CREATE_AND_ACTIVATE_PLAYLIST ->
                    result.success(createAndActivatePlaylist(arguments))
                MediaStorageChannelContract.METHOD_GET_ACTIVE_PLAYLIST ->
                    result.success(getActivePlaylist(arguments))
                MediaStorageChannelContract.METHOD_DEACTIVATE_ACTIVE_PLAYLIST -> {
                    deactivateActivePlaylist(arguments); result.success(null)
                }
            }
        } catch (error: MediaStorageException) {
            val code = MediaStorageChannelContract.ERROR_MAPPING[error.reason] ?: "platformFailure"
            result.error(code, error.message ?: "Media storage operation failed.", null)
        } catch (_: Exception) {
            result.error("platformFailure", "Media storage operation failed.", null)
        }
    }


    private fun deactivateActivePlaylist(args: Map<*, *>) {
        validateMethodArguments(MediaStorageChannelContract.METHOD_DEACTIVATE_ACTIVE_PLAYLIST, args)
        val ownerId = args[MediaStorageChannelContract.KEY_OWNER_ID] as String
        val screenId = args[MediaStorageChannelContract.KEY_SCREEN_ID] as String
        if (ownerId.isBlank() || screenId.isBlank()) invalidArguments()
        metadataRepository.deactivateActivePlaylist(ownerId, screenId)
    }

    private fun getActivePlaylist(args: Map<*, *>): Map<String, Any?>? {
        validateMethodArguments(MediaStorageChannelContract.METHOD_GET_ACTIVE_PLAYLIST, args)
        val ownerId = args[MediaStorageChannelContract.KEY_OWNER_ID] as String
        val screenId = args[MediaStorageChannelContract.KEY_SCREEN_ID] as String
        if (ownerId.isBlank() || screenId.isBlank()) invalidArguments()

        val playlist = metadataRepository.getActivePlaylist(ownerId, screenId) ?: return null
        val resolvedItems = playlist.items.map { item ->
            val asset = metadataRepository.getAsset(ownerId, item.assetId)
                ?: throw MediaStorageException(MediaStorageException.Reason.ASSET_NOT_FOUND)
            if (asset.state == "ERROR") {
                throw MediaStorageException(MediaStorageException.Reason.ASSET_ERROR_STATE)
            }
            if (asset.state != "VERIFIED" && asset.state != "ACTIVE") {
                throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)
            }
            val file = mediaFileStore.resolveExistingAssetFile(ownerId, asset.blobRelativePath)
            mapOf(
                MediaStorageChannelContract.KEY_ASSET_ID to item.assetId,
                MediaStorageChannelContract.KEY_POSITION to item.position,
                MediaStorageChannelContract.KEY_IS_REQUIRED to item.isRequired,
                MediaStorageChannelContract.KEY_DURATION_OVERRIDE_MS to item.durationOverrideMs,
                MediaStorageChannelContract.KEY_MIME_TYPE to asset.mimeType,
                "filePath" to file.absolutePath,
                MediaStorageChannelContract.KEY_PLAYLIST_STATE to asset.state,
            )
        }
        return mapOf(
            MediaStorageChannelContract.KEY_OWNER_ID to playlist.ownerId,
            MediaStorageChannelContract.KEY_SCREEN_ID to playlist.screenId,
            MediaStorageChannelContract.KEY_PLAYLIST_ID to playlist.playlistId,
            MediaStorageChannelContract.KEY_REVISION to playlist.revision,
            MediaStorageChannelContract.KEY_MANIFEST_SHA256 to playlist.manifestSha256,
            MediaStorageChannelContract.KEY_PLAYLIST_STATE to playlist.state,
            MediaStorageChannelContract.KEY_GENERATED_AT to playlist.generatedAt,
            MediaStorageChannelContract.KEY_EXPIRES_AT to playlist.expiresAt,
            "createdAt" to playlist.createdAt,
            MediaStorageChannelContract.KEY_ACTIVATED_AT to playlist.activatedAt,
            MediaStorageChannelContract.KEY_PLAYLIST_ITEMS to resolvedItems,
        )
    }

    private fun createAndActivatePlaylist(args: Map<*, *>): Map<String, Any?> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_CREATE_AND_ACTIVATE_PLAYLIST, args)
        val ownerId = args[MediaStorageChannelContract.KEY_OWNER_ID] as String
        val screenId = args[MediaStorageChannelContract.KEY_SCREEN_ID] as String
        val playlistId = args[MediaStorageChannelContract.KEY_PLAYLIST_ID] as String
        val revision = strictInteger(args[MediaStorageChannelContract.KEY_REVISION])
        val manifestSha256 = args[MediaStorageChannelContract.KEY_MANIFEST_SHA256] as String
        val generatedAt = args[MediaStorageChannelContract.KEY_GENERATED_AT] as String
        val expiresAt = args[MediaStorageChannelContract.KEY_EXPIRES_AT] as String?
        val rawItems = args[MediaStorageChannelContract.KEY_PLAYLIST_ITEMS] as List<*>
        val items = rawItems.map { raw ->
            val item = raw as Map<*, *>
            PlaylistItemMetadata(
                assetId = item[MediaStorageChannelContract.KEY_ASSET_ID] as String,
                position = strictInteger(item[MediaStorageChannelContract.KEY_POSITION]).toInt(),
                isRequired = item[MediaStorageChannelContract.KEY_IS_REQUIRED] as Boolean,
                durationOverrideMs = item[MediaStorageChannelContract.KEY_DURATION_OVERRIDE_MS]?.let {
                    strictInteger(it)
                },
            )
        }
        val createdAt = Instant.now().toString()
        val activatedAt = Instant.now().toString()
        val playlist = metadataRepository.createAndActivatePlaylistAtomically(
            ownerId = ownerId,
            screenId = screenId,
            playlistId = playlistId,
            revision = revision,
            manifestSha256 = manifestSha256,
            generatedAt = generatedAt,
            expiresAt = expiresAt,
            createdAt = createdAt,
            activatedAt = activatedAt,
            items = items,
        )
        return mapOf(
            MediaStorageChannelContract.KEY_OWNER_ID to playlist.ownerId,
            MediaStorageChannelContract.KEY_SCREEN_ID to playlist.screenId,
            MediaStorageChannelContract.KEY_PLAYLIST_ID to playlist.playlistId,
            MediaStorageChannelContract.KEY_REVISION to playlist.revision,
            MediaStorageChannelContract.KEY_MANIFEST_SHA256 to playlist.manifestSha256,
            MediaStorageChannelContract.KEY_PLAYLIST_STATE to playlist.state,
            MediaStorageChannelContract.KEY_GENERATED_AT to playlist.generatedAt,
            MediaStorageChannelContract.KEY_EXPIRES_AT to playlist.expiresAt,
            "createdAt" to playlist.createdAt,
            MediaStorageChannelContract.KEY_ACTIVATED_AT to playlist.activatedAt,
            MediaStorageChannelContract.KEY_PLAYLIST_ITEMS to playlist.items.map { item ->
                mapOf(
                    MediaStorageChannelContract.KEY_ASSET_ID to item.assetId,
                    MediaStorageChannelContract.KEY_POSITION to item.position,
                    MediaStorageChannelContract.KEY_IS_REQUIRED to item.isRequired,
                    MediaStorageChannelContract.KEY_DURATION_OVERRIDE_MS to item.durationOverrideMs,
                )
            },
        )
    }

    private fun strictInteger(value: Any?): Long {
        if (value !is Int && value !is Long) invalidArguments()
        return value.toLong()
    }

    private fun runRecovery(args: Map<*, *>): Map<String, Any?> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_RUN_RECOVERY, args)
        val ageValue = args[MediaStorageChannelContract.KEY_MINIMUM_ORPHAN_BLOB_AGE_MILLIS]
        val age = ageValue as? Number ?: invalidArguments()
        val ageMillis = age.toLong()
        if (ageMillis < 0L || age.toDouble() != ageMillis.toDouble()) invalidArguments()
        return recoveryRunner(ageMillis)
    }

    private fun listAssets(args: Map<*, *>): List<Map<String, Any?>> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_LIST_ASSETS, args)
        val ownerId = args[MediaStorageChannelContract.KEY_OWNER_ID] as String
        return metadataRepository.listAssets(ownerId).map { asset -> asset.toWireMap() }
    }

    private fun resolveAsset(args: Map<*, *>): Map<String, Any?> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_RESOLVE_ASSET, args)
        val ownerId = args[MediaStorageChannelContract.KEY_OWNER_ID] as String
        val assetId = args[MediaStorageChannelContract.KEY_ASSET_ID] as String
        val asset = metadataRepository.getAsset(ownerId, assetId)
            ?: if (metadataRepository.assetExistsForAnotherOwner(ownerId, assetId)) {
                throw MediaStorageException(MediaStorageException.Reason.ASSET_OWNER_MISMATCH)
            } else {
                throw MediaStorageException(MediaStorageException.Reason.ASSET_NOT_FOUND)
            }
        if (asset.state == "ERROR") {
            throw MediaStorageException(MediaStorageException.Reason.ASSET_ERROR_STATE)
        }
        val file = mediaFileStore.resolveExistingAssetFile(ownerId, asset.blobRelativePath)
        return asset.toWireMap() + ("filePath" to file.absolutePath)
    }

    private fun openAsset(args: Map<*, *>): Map<String, Any?> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_OPEN_ASSET, args)
        val ownerId = args[MediaStorageChannelContract.KEY_OWNER_ID] as String
        val assetId = args[MediaStorageChannelContract.KEY_ASSET_ID] as String
        val asset = metadataRepository.getAsset(ownerId, assetId)
            ?: if (metadataRepository.assetExistsForAnotherOwner(ownerId, assetId)) {
                throw MediaStorageException(MediaStorageException.Reason.ASSET_OWNER_MISMATCH)
            } else {
                throw MediaStorageException(MediaStorageException.Reason.ASSET_NOT_FOUND)
            }

        if (asset.state == "ERROR") {
            throw MediaStorageException(MediaStorageException.Reason.ASSET_ERROR_STATE)
        }
        if (asset.state != "VERIFIED" && asset.state != "ACTIVE") {
            throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)
        }
        val expiresAt = asset.expiresAt
        if (expiresAt != null) {
            val isUnexpired = try {
                Instant.parse(expiresAt).isAfter(Instant.now())
            } catch (_: Exception) {
                false
            }
            if (!isUnexpired) {
                throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)
            }
        }

        // Resolve and validate the file before acquiring a lease so failed opens
        // never consume a slot.
        mediaFileStore.resolveExistingAssetFile(ownerId, asset.blobRelativePath)
        return when (val lease = readLeaseRegistry.open(ownerId, assetId)) {
            is MediaReadLeaseRegistry.OpenResult.Opened -> mapOf(
                MediaStorageChannelContract.KEY_READ_HANDLE to lease.readHandle,
                MediaStorageChannelContract.KEY_BYTE_SIZE to asset.byteSize,
                MediaStorageChannelContract.KEY_MIME_TYPE to asset.mimeType,
            )
            MediaReadLeaseRegistry.OpenResult.AtCapacity ->
                throw MediaStorageException(MediaStorageException.Reason.READ_LEASE_LIMIT)
        }
    }

    private fun closeAsset(args: Map<*, *>) {
        validateMethodArguments(MediaStorageChannelContract.METHOD_CLOSE_ASSET, args)
        val readHandle = args[MediaStorageChannelContract.KEY_READ_HANDLE] as String
        readLeaseRegistry.close(readHandle)
    }

    private fun deleteAsset(args: Map<*, *>): Map<String, Any?> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_DELETE_ASSET, args)
        val ownerId = args[MediaStorageChannelContract.KEY_OWNER_ID] as String
        val assetId = args[MediaStorageChannelContract.KEY_ASSET_ID] as String
        if (readLeaseRegistry.hasActiveLease(ownerId, assetId)) {
            throw MediaStorageException(MediaStorageException.Reason.ASSET_IN_USE)
        }
        val deletion = metadataRepository.deleteAsset(ownerId, assetId)
        val fileDeleted = when {
            deletion.blobStillReferenced -> false
            deletion.blobRelativePath == null -> false
            else -> mediaFileStore.deleteBlobFile(ownerId, deletion.blobRelativePath)
        }
        val filePendingRecovery = deletion.blobDeleted && !fileDeleted
        return mapOf(
            "assetDeleted" to deletion.assetDeleted,
            "blobDeleted" to deletion.blobDeleted,
            "blobStillReferenced" to deletion.blobStillReferenced,
            "fileDeleted" to fileDeleted,
            "filePendingRecovery" to filePendingRecovery,
        )
    }

    private fun MediaAssetRecord.toWireMap(): Map<String, Any?> = mapOf(
        "assetId" to assetId,
        "ownerId" to ownerId,
        "sha256" to sha256,
        "mimeType" to mimeType,
        "extension" to extension,
        "byteSize" to byteSize,
        "durationMs" to durationMs,
        "widthPx" to widthPx,
        "heightPx" to heightPx,
        "state" to state,
        "expiresAt" to expiresAt,
        "createdAt" to createdAt,
        "verifiedAt" to verifiedAt,
        "lastAccessedAt" to lastAccessedAt,
        "relativePath" to blobRelativePath,
    )

    private fun beginWrite(args: Map<*, *>): Map<String, Any> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_BEGIN_WRITE, args)
        val owner = args[MediaStorageChannelContract.KEY_OWNER_NAMESPACE] as String
        val assetId = args[MediaStorageChannelContract.KEY_ASSET_ID] as String
        val expectedBytes = (args[MediaStorageChannelContract.KEY_EXPECTED_BYTES] as Number).toLong()
        val expectedSha256 = args[MediaStorageChannelContract.KEY_EXPECTED_SHA256] as String
        val mimeType = args[MediaStorageChannelContract.KEY_MIME_TYPE] as String
        // Dart stores extensions without a dot; normalize for native verifier contracts.
        val extension = (args[MediaStorageChannelContract.KEY_EXTENSION] as String)
            .let { if (it.startsWith(".")) it else ".$it" }
        val session = mediaFileStore.beginWrite(owner, expectedBytes)
        val handle = handleGenerator()
        if (handle.isBlank() || sessions.containsKey(handle)) {
            session.cancel()
            throw MediaStorageException(MediaStorageException.Reason.INVALID_SESSION_ID)
        }

        val createdAt = Instant.now().toString()
        try {
            metadataRepository.registerOwner(owner, createdAt)
            metadataRepository.createWriteSession(
                ownerId = owner,
                writeSessionId = session.sessionId,
                assetId = assetId,
                stagingRelativePath = stagingRelativePath(owner, session.sessionId),
                createdAt = createdAt,
                expectedSha256 = expectedSha256,
                expectedByteSize = expectedBytes,
            )
        } catch (error: Exception) {
            // A failed durable registration must not leave an untracked open staging file.
            try { session.cancel() } catch (_: Exception) { /* best-effort pre-publication cleanup */ }
            throw error
        }

        sessions[handle] = ActiveMediaWrite(handle, owner, assetId, expectedBytes,
            expectedSha256, mimeType, extension, session)
        return mapOf("writeHandle" to handle, "assetId" to assetId, "expectedBytes" to expectedBytes)
    }

    private fun appendChunk(args: Map<*, *>) {
        validateMethodArguments(MediaStorageChannelContract.METHOD_APPEND_CHUNK, args)
        val active = requireSession(args[MediaStorageChannelContract.KEY_WRITE_HANDLE] as String)
        if (active.verified) throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)
        val offset = (args[MediaStorageChannelContract.KEY_OFFSET] as Number).toLong()
        val bytes = args[MediaStorageChannelContract.KEY_BYTES] as ByteArray
        active.session.append(offset, bytes)
    }

    private fun verifyWrite(args: Map<*, *>): Map<String, Any?> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_VERIFY_WRITE, args)
        val handle = args[MediaStorageChannelContract.KEY_WRITE_HANDLE] as String
        val active = requireSession(handle)
        if (active.verified) throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)
        if (active.session.bytesWritten != active.expectedBytes) {
            throw MediaStorageException(MediaStorageException.Reason.SIZE_MISMATCH)
        }
        try {
            active.session.flushAndSync()
            val verified = verifier.verify(active.session.stagingFile, active.expectedBytes,
                active.expectedSha256, active.mimeType, active.extension)
            metadataRepository.updateWriteSession(
                ownerId = active.ownerNamespace,
                writeSessionId = active.session.sessionId,
                state = "VERIFYING",
                actualByteSize = verified.byteSize,
                updatedAt = Instant.now().toString(),
            )
            active.verifiedDurationMs = verified.durationMs
            active.verified = true
            return mapOf("sha256" to verified.sha256, "byteSize" to verified.byteSize,
                "mimeType" to verified.mimeType, "durationMs" to verified.durationMs)
        } catch (error: MediaStorageException) {
            sessions.remove(handle)
            try { active.session.cancel() } catch (_: MediaStorageException) { /* best-effort cleanup */ }
            throw error
        }
    }

    private fun commitAsset(args: Map<*, *>): Map<String, Any> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_COMMIT_ASSET, args)
        val handle = args[MediaStorageChannelContract.KEY_WRITE_HANDLE] as String
        val active = requireSession(handle)
        val description = args[MediaStorageChannelContract.KEY_ASSET] as Map<*, *>
        val metadata = validateAssetDescription(description, active)
        if (!active.verified) throw MediaStorageException(MediaStorageException.Reason.INVALID_EXPECTED_METADATA)
        val persistedDurationMs = validateAndResolveDuration(
            mimeType = active.mimeType,
            declaredDurationMs = metadata.durationMs,
            verifiedDurationMs = active.verifiedDurationMs,
        )

        // Publication deliberately precedes SQLite registration. Once this returns, a
        // metadata failure leaves the immutable blob in place for a later Recovery phase.
        val published = try {
            mediaFileStore.publish(active.session, active.expectedSha256,
                active.mimeType, active.extension)
        } catch (error: Exception) {
            sessions.remove(handle)
            throw error
        }

        val createdAt = Instant.now().toString()
        val verifiedAt = Instant.now().toString()
        val record = try {
            metadataRepository.commitAsset(
                ownerId = active.ownerNamespace,
                writeSessionId = active.session.sessionId,
                blob = BlobMetadata(
                    sha256 = published.sha256,
                    byteSize = published.byteSize,
                    relativePath = published.relativePath,
                    createdAt = createdAt,
                    verifiedAt = verifiedAt,
                ),
                asset = AssetMetadata(
                    assetId = active.assetId,
                    sha256 = published.sha256,
                    mimeType = published.mimeType,
                    extension = published.extension.removePrefix("."),
                    byteSize = published.byteSize,
                    durationMs = persistedDurationMs,
                    widthPx = metadata.widthPx,
                    heightPx = metadata.heightPx,
                    expiresAt = metadata.expiresAt,
                    createdAt = createdAt,
                    verifiedAt = verifiedAt,
                ),
            )
        } catch (error: Exception) {
            // Do not unlink or quarantine the published blob. The VERIFYING write-session
            // row and unregistered content-addressed blob are intentionally left for Recovery.
            sessions.remove(handle)
            throw error
        }

        sessions.remove(handle)
        return mapOf(
            "assetId" to record.assetId,
            "ownerId" to record.ownerId,
            "sha256" to record.sha256,
            "byteSize" to record.byteSize,
            "mimeType" to record.mimeType,
            "extension" to record.extension,
            "relativePath" to record.blobRelativePath,
            "state" to record.state,
            "reusedExisting" to published.reusedExisting,
            "sqliteRegistered" to true,
            "createdAt" to record.createdAt,
            "verifiedAt" to (record.verifiedAt ?: verifiedAt),
        )
    }

    private fun validateAndResolveDuration(
        mimeType: String,
        declaredDurationMs: Long?,
        verifiedDurationMs: Long?,
    ): Long? {
        if (mimeType in VIDEO_MIME_TYPES) {
            val actual = verifiedDurationMs
                ?: throw MediaStorageException(MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA)
            val declared = declaredDurationMs
                ?: throw MediaStorageException(MediaStorageException.Reason.INVALID_EXPECTED_METADATA)
            if (actual !in 1L..MediaSha256Verifier.MAX_VIDEO_DURATION_MS ||
                declared !in 1L..MediaSha256Verifier.MAX_VIDEO_DURATION_MS ||
                kotlin.math.abs(actual - declared) > MAX_DECLARED_DURATION_DELTA_MS
            ) {
                throw MediaStorageException(MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA)
            }
            return actual
        }
        if (mimeType in IMAGE_MIME_TYPES && declaredDurationMs != null) {
            throw MediaStorageException(MediaStorageException.Reason.INVALID_EXPECTED_METADATA)
        }
        return null
    }

    private data class CommitMetadata(
        val durationMs: Long?,
        val widthPx: Int?,
        val heightPx: Int?,
        val expiresAt: String?,
    )

    private fun validateAssetDescription(
        asset: Map<*, *>,
        active: ActiveMediaWrite,
    ): CommitMetadata {
        val required = setOf("assetId", "ownerId", "sha256", "mimeType", "extension", "byteSize")
        val allowed = required + MediaStorageChannelContract.OPTIONAL_ASSET_METADATA_KEYS
        val keys = asset.keys.filterIsInstance<String>().toSet()
        if (asset.keys.size != keys.size || !keys.containsAll(required) || !allowed.containsAll(keys)) {
            invalidArguments()
        }

        fun string(key: String): String = asset[key] as? String ?: invalidArguments()
        fun optionalInteger(key: String): Long? {
            val value = asset[key] ?: return null
            val number = value as? Number ?: invalidArguments()
            val longValue = number.toLong()
            if (number.toDouble() != longValue.toDouble()) invalidArguments()
            return longValue
        }

        val assetId = string("assetId")
        val ownerId = string("ownerId")
        val sha = string("sha256")
        val mime = string("mimeType")
        val extension = string("extension").removePrefix(".")
        val size = asset["byteSize"] as? Number ?: invalidArguments()
        val sizeLong = size.toLong()
        if (assetId != active.assetId || ownerId != active.ownerNamespace ||
            !sha.equals(active.expectedSha256, ignoreCase = true) ||
            mime != active.mimeType || !extension.equals(active.extension.removePrefix("."), true) ||
            sizeLong != active.expectedBytes || size.toDouble() != sizeLong.toDouble()
        ) invalidArguments()

        val duration = optionalInteger(MediaStorageChannelContract.KEY_DURATION_MS)
        val widthLong = optionalInteger(MediaStorageChannelContract.KEY_WIDTH_PX)
        val heightLong = optionalInteger(MediaStorageChannelContract.KEY_HEIGHT_PX)
        if (widthLong != null && widthLong !in 1L..Int.MAX_VALUE.toLong()) invalidArguments()
        if (heightLong != null && heightLong !in 1L..Int.MAX_VALUE.toLong()) invalidArguments()
        val width = widthLong?.toInt()
        val height = heightLong?.toInt()
        val expiry = asset[MediaStorageChannelContract.KEY_EXPIRES_AT]?.let { it as? String ?: invalidArguments() }

        try {
            MediaStorageChannelContract.validateCommitAssetMetadata(
                mimeType = mime,
                durationMs = duration,
                widthPx = width,
                heightPx = height,
                expiresAt = expiry,
            )
        } catch (_: IllegalArgumentException) {
            invalidArguments()
        }
        return CommitMetadata(duration, width, height, expiry)
    }

    private fun stagingRelativePath(owner: String, sessionId: String) =
        "media-cache/v1/owners/$owner/staging/$sessionId.part"

    private fun requireSession(handle: String): ActiveMediaWrite =
        sessions[handle] ?: throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)

    private fun removeStaging(args: Map<*, *>) {
        validateMethodArguments(MediaStorageChannelContract.METHOD_REMOVE_STAGING, args)
        val handle = args[MediaStorageChannelContract.KEY_WRITE_HANDLE] as String
        val active = requireSession(handle)
        active.session.cancel()
        metadataRepository.updateWriteSession(
            ownerId = active.ownerNamespace,
            writeSessionId = active.session.sessionId,
            state = "ABORTED",
            actualByteSize = active.session.bytesWritten,
            updatedAt = Instant.now().toString(),
        )
        sessions.remove(handle)
    }

    private fun validateEnvelope(rawArguments: Any?, requiredKeys: Set<String>): Map<*, *> {
        val arguments = rawArguments as? Map<*, *> ?: invalidArguments()
        if (arguments.keys.any { it !is String } ||
            arguments.keys.filterIsInstance<String>().toSet() != requiredKeys) invalidArguments()
        val version = arguments[MediaStorageChannelContract.KEY_PROTOCOL_VERSION]
        if (version !is Int || version != MediaStorageChannelContract.PROTOCOL_VERSION) invalidArguments()
        return arguments
    }

    private fun validateMethodArguments(method: String, args: Map<*, *>) {
        fun requiredString(key: String): String {
            val value = args[key] as? String
            if (value.isNullOrBlank()) invalidArguments()
            return value
        }
        fun requiredInteger(key: String): Long {
            val value = args[key] as? Number ?: invalidArguments()
            val longValue = value.toLong()
            if (longValue < 0L || value.toDouble() != longValue.toDouble()) invalidArguments()
            return longValue
        }
        when (method) {
            MediaStorageMethodHandlerMethodNames.BEGIN_WRITE -> {
                val owner = requiredString(MediaStorageChannelContract.KEY_OWNER_NAMESPACE)
                if (!OWNER_NAMESPACE.matches(owner)) invalidArguments()
                requiredString(MediaStorageChannelContract.KEY_ASSET_ID)
                val expectedBytes = requiredInteger(MediaStorageChannelContract.KEY_EXPECTED_BYTES)
                if (expectedBytes <= 0L || expectedBytes > MediaSha256Verifier.MAX_MEDIA_BYTES) invalidArguments()
                if (!SHA256_PATTERN.matches(requiredString(MediaStorageChannelContract.KEY_EXPECTED_SHA256))) invalidArguments()
                val mime = requiredString(MediaStorageChannelContract.KEY_MIME_TYPE)
                val extension = requiredString(MediaStorageChannelContract.KEY_EXTENSION)
                    .let { if (it.startsWith(".")) it else ".$it" }
                if (MediaStorageChannelContract.SUPPORTED_FORMATS[mime]?.contains(extension.lowercase()) != true) invalidArguments()
            }
            MediaStorageChannelContract.METHOD_APPEND_CHUNK -> {
                requiredString(MediaStorageChannelContract.KEY_WRITE_HANDLE)
                requiredInteger(MediaStorageChannelContract.KEY_OFFSET)
                val bytes = args[MediaStorageChannelContract.KEY_BYTES] as? ByteArray ?: invalidArguments()
                if (bytes.isEmpty() || bytes.size > MediaStorageChannelContract.MAX_CHUNK_BYTES) invalidArguments()
            }
            MediaStorageChannelContract.METHOD_VERIFY_WRITE,
            MediaStorageChannelContract.METHOD_REMOVE_STAGING -> requiredString(MediaStorageChannelContract.KEY_WRITE_HANDLE)
            MediaStorageChannelContract.METHOD_LIST_ASSETS -> {
                val owner = requiredString(MediaStorageChannelContract.KEY_OWNER_ID)
                if (owner.length > 160) invalidArguments()
            }
            MediaStorageChannelContract.METHOD_RESOLVE_ASSET -> {
                val owner = requiredString(MediaStorageChannelContract.KEY_OWNER_ID)
                val assetId = requiredString(MediaStorageChannelContract.KEY_ASSET_ID)
                if (owner.length > 160 || assetId.length > 160 || !IDENTIFIER.matches(assetId)) invalidArguments()
            }
            MediaStorageChannelContract.METHOD_DELETE_ASSET -> {
                val owner = requiredString(MediaStorageChannelContract.KEY_OWNER_ID)
                val assetId = requiredString(MediaStorageChannelContract.KEY_ASSET_ID)
                if (owner.length > 160 || assetId.length > 160 || !IDENTIFIER.matches(assetId)) invalidArguments()
            }
            MediaStorageChannelContract.METHOD_RUN_RECOVERY -> {
                val value = args[MediaStorageChannelContract.KEY_MINIMUM_ORPHAN_BLOB_AGE_MILLIS] as? Number
                    ?: invalidArguments()
                val age = value.toLong()
                if (age < 0L || value.toDouble() != age.toDouble()) invalidArguments()
            }

            MediaStorageChannelContract.METHOD_CREATE_AND_ACTIVATE_PLAYLIST -> {
                val owner = requiredString(MediaStorageChannelContract.KEY_OWNER_ID)
                val screen = requiredString(MediaStorageChannelContract.KEY_SCREEN_ID)
                val playlist = requiredString(MediaStorageChannelContract.KEY_PLAYLIST_ID)
                if (owner.length > 160 || !IDENTIFIER.matches(screen) || !IDENTIFIER.matches(playlist)) invalidArguments()
                val revision = strictInteger(args[MediaStorageChannelContract.KEY_REVISION])
                if (revision <= 0L) invalidArguments()
                val manifest = requiredString(MediaStorageChannelContract.KEY_MANIFEST_SHA256)
                if (!LOWERCASE_SHA256_PATTERN.matches(manifest)) invalidArguments()
                val generatedAt = requiredString(MediaStorageChannelContract.KEY_GENERATED_AT)
                try { Instant.parse(generatedAt) } catch (_: Exception) { invalidArguments() }
                val expiryValue = args[MediaStorageChannelContract.KEY_EXPIRES_AT]
                if (expiryValue != null) {
                    val expiry = expiryValue as? String ?: invalidArguments()
                    try { Instant.parse(expiry) } catch (_: Exception) { invalidArguments() }
                }
                val rawItems = args[MediaStorageChannelContract.KEY_PLAYLIST_ITEMS] as? List<*> ?: invalidArguments()
                if (rawItems.isEmpty() || rawItems.size > 100) invalidArguments()
                val assetIds = mutableSetOf<String>()
                val positions = mutableSetOf<Int>()
                rawItems.forEach { raw ->
                    val item = raw as? Map<*, *> ?: invalidArguments()
                    val keys = item.keys.filterIsInstance<String>().toSet()
                    if (item.keys.size != keys.size ||
                        !keys.containsAll(setOf(
                            MediaStorageChannelContract.KEY_ASSET_ID,
                            MediaStorageChannelContract.KEY_POSITION,
                            MediaStorageChannelContract.KEY_IS_REQUIRED,
                        )) ||
                        !MediaStorageChannelContract.PLAYLIST_ITEM_ARGUMENT_KEYS.containsAll(keys)
                    ) invalidArguments()
                    val assetId = item[MediaStorageChannelContract.KEY_ASSET_ID] as? String
                        ?: invalidArguments()
                    if (!IDENTIFIER.matches(assetId) || !assetIds.add(assetId)) invalidArguments()
                    val positionLong = strictInteger(item[MediaStorageChannelContract.KEY_POSITION])
                    if (positionLong !in 0L..Int.MAX_VALUE.toLong() || !positions.add(positionLong.toInt())) invalidArguments()
                    if (item[MediaStorageChannelContract.KEY_IS_REQUIRED] !is Boolean) invalidArguments()
                    val duration = item[MediaStorageChannelContract.KEY_DURATION_OVERRIDE_MS]
                    if (duration != null && strictInteger(duration) <= 0L) invalidArguments()
                }
            }
            MediaStorageChannelContract.METHOD_COMMIT_ASSET -> {
                requiredString(MediaStorageChannelContract.KEY_WRITE_HANDLE)
                if (args[MediaStorageChannelContract.KEY_ASSET] !is Map<*, *>) invalidArguments()
            }
        }
    }

    private fun invalidArguments(): Nothing =
        throw MediaStorageException(MediaStorageException.Reason.INVALID_EXPECTED_METADATA)

    private object MediaStorageMethodHandlerMethodNames {
        const val BEGIN_WRITE = "beginWrite"
    }

    private companion object {
        const val MAX_DECLARED_DURATION_DELTA_MS = 1_000L
        val LOWERCASE_SHA256_PATTERN = Regex("^[a-f0-9]{64}$")
        val VIDEO_MIME_TYPES = setOf("video/mp4", "video/webm")
        val IMAGE_MIME_TYPES = setOf("image/jpeg", "image/png", "image/webp")
        val OWNER_NAMESPACE = Regex("^[A-Za-z0-9_-]{1,64}$")
        val SHA256_PATTERN = Regex("^[a-fA-F0-9]{64}$")
        val IDENTIFIER = Regex("^[A-Za-z0-9_-]{1,160}$")
    }
}
