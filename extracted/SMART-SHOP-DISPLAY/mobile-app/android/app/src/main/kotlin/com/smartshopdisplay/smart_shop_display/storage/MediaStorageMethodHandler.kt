package com.smartshopdisplay.smart_shop_display.storage

import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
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
)

class MediaStorageMethodHandler(
    private val storageInfoProvider: MediaStorageInfoProvider,
    private val mediaFileStore: MediaFileStore,
    private val verifier: MediaSha256Verifier = MediaSha256Verifier(),
    private val handleGenerator: () -> String = { UUID.randomUUID().toString() },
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
            }
        } catch (error: MediaStorageException) {
            val code = MediaStorageChannelContract.ERROR_MAPPING[error.reason] ?: "platformFailure"
            result.error(code, error.message ?: "Media storage operation failed.", null)
        } catch (_: Exception) {
            result.error("platformFailure", "Media storage operation failed.", null)
        }
    }

    private fun beginWrite(args: Map<*, *>): Map<String, Any> {
        validateMethodArguments(MediaStorageChannelContract.METHOD_BEGIN_WRITE, args)
        val owner = args[MediaStorageChannelContract.KEY_OWNER_NAMESPACE] as String
        val assetId = args[MediaStorageChannelContract.KEY_ASSET_ID] as String
        val expectedBytes = (args[MediaStorageChannelContract.KEY_EXPECTED_BYTES] as Number).toLong()
        val expectedSha256 = args[MediaStorageChannelContract.KEY_EXPECTED_SHA256] as String
        val mimeType = args[MediaStorageChannelContract.KEY_MIME_TYPE] as String
        val extension = args[MediaStorageChannelContract.KEY_EXTENSION] as String
        val session = mediaFileStore.beginWrite(owner, expectedBytes)
        val handle = handleGenerator()
        if (handle.isBlank() || sessions.containsKey(handle)) {
            session.cancel()
            throw MediaStorageException(MediaStorageException.Reason.INVALID_SESSION_ID)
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

    private fun verifyWrite(args: Map<*, *>): Map<String, Any> {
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
            active.verified = true
            return mapOf("sha256" to verified.sha256, "byteSize" to verified.byteSize,
                "mimeType" to verified.mimeType)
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
        validateAssetDescription(args[MediaStorageChannelContract.KEY_ASSET] as Map<*, *>, active)
        if (!active.verified) throw MediaStorageException(MediaStorageException.Reason.INVALID_EXPECTED_METADATA)
        try {
            // MediaFileStore.publish performs the authoritative full verification again
            // immediately before its atomic, no-replace content-addressed publication.
            val published = mediaFileStore.publish(active.session, active.expectedSha256,
                active.mimeType, active.extension)
            sessions.remove(handle)
            return mapOf(
                "assetId" to active.assetId,
                "ownerId" to active.ownerNamespace,
                "sha256" to published.sha256,
                "byteSize" to published.byteSize,
                "mimeType" to published.mimeType,
                "extension" to published.extension.removePrefix("."),
                "relativePath" to published.relativePath,
                "state" to "verified",
                "reusedExisting" to published.reusedExisting,
                "sqliteRegistered" to false,
            )
        } catch (error: MediaStorageException) {
            // MediaFileStore owns staging/quarantine rollback semantics. The opaque handle
            // is retired even when publication fails; recovery remains a later phase.
            sessions.remove(handle)
            throw error
        }
    }

    private fun validateAssetDescription(asset: Map<*, *>, active: ActiveMediaWrite) {
        fun string(key: String): String {
            val value = asset[key] as? String ?: invalidArguments()
            return value
        }
        val assetId = string("assetId")
        val ownerId = string("ownerId")
        val sha = string("sha256")
        val mime = string("mimeType")
        val extension = string("extension").removePrefix(".")
        val size = asset["byteSize"] as? Number ?: invalidArguments()
        val state = string("state")
        if (assetId != active.assetId || ownerId != active.ownerNamespace ||
            !sha.equals(active.expectedSha256, ignoreCase = true) ||
            mime != active.mimeType || !extension.equals(active.extension.removePrefix("."), true) ||
            size.toLong() != active.expectedBytes || size.toDouble() != size.toLong().toDouble() ||
            state != "verified"
        ) invalidArguments()
        // Client-supplied paths/timestamps/duration are descriptive only. They are never
        // used for publication; the returned path comes solely from MediaFileStore.
    }

    private fun requireSession(handle: String): ActiveMediaWrite =
        sessions[handle] ?: throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)

    private fun removeStaging(args: Map<*, *>) {
        validateMethodArguments(MediaStorageChannelContract.METHOD_REMOVE_STAGING, args)
        val handle = args[MediaStorageChannelContract.KEY_WRITE_HANDLE] as String
        val active = requireSession(handle)
        active.session.cancel()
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
            MediaStorageChannelContract.METHOD_BEGIN_WRITE -> {
                val owner = requiredString(MediaStorageChannelContract.KEY_OWNER_NAMESPACE)
                if (!OWNER_NAMESPACE.matches(owner)) invalidArguments()
                requiredString(MediaStorageChannelContract.KEY_ASSET_ID)
                val expectedBytes = requiredInteger(MediaStorageChannelContract.KEY_EXPECTED_BYTES)
                if (expectedBytes <= 0L || expectedBytes > MediaSha256Verifier.MAX_MEDIA_BYTES) invalidArguments()
                if (!SHA256_PATTERN.matches(requiredString(MediaStorageChannelContract.KEY_EXPECTED_SHA256))) invalidArguments()
                val mime = requiredString(MediaStorageChannelContract.KEY_MIME_TYPE)
                val extension = requiredString(MediaStorageChannelContract.KEY_EXTENSION)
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
            MediaStorageChannelContract.METHOD_COMMIT_ASSET -> {
                requiredString(MediaStorageChannelContract.KEY_WRITE_HANDLE)
                if (args[MediaStorageChannelContract.KEY_ASSET] !is Map<*, *>) invalidArguments()
            }
        }
    }

    private fun invalidArguments(): Nothing =
        throw MediaStorageException(MediaStorageException.Reason.INVALID_EXPECTED_METADATA)

    private companion object {
        val OWNER_NAMESPACE = Regex("^[A-Za-z0-9_-]{1,64}$")
        val SHA256_PATTERN = Regex("^[a-fA-F0-9]{64}$")
    }
}
