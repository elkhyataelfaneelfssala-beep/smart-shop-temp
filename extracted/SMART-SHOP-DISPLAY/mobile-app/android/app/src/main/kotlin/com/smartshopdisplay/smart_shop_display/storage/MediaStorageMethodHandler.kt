package com.smartshopdisplay.smart_shop_display.storage

import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

/** Supplies capacity information without exposing the backing filesystem path. */
fun interface MediaStorageInfoProvider {
    fun resolve(): Map<String, Any?>
}

/** Production provider for the app-private files directory. */
class AndroidMediaStorageInfoProvider(
    private val appPrivateRoot: File,
) : MediaStorageInfoProvider {
    override fun resolve(): Map<String, Any?> {
        try {
            val rootAvailable = appPrivateRoot.isDirectory && appPrivateRoot.canWrite()
            val stats = StatFs(appPrivateRoot.absolutePath)
            val totalBytes = stats.totalBytes.coerceAtLeast(0L)
            val availableBytes = stats.availableBytes.coerceIn(0L, totalBytes)
            return mapOf(
                "rootAvailable" to rootAvailable,
                "totalBytes" to totalBytes,
                "usedBytes" to (totalBytes - availableBytes),
                "availableBytes" to availableBytes,
            )
        } catch (_: Exception) {
            throw MediaStorageException(MediaStorageException.Reason.MEDIA_READ_FAILED)
        }
    }
}

/** In-memory association between an opaque wire handle and its declared write metadata. */
private data class ActiveMediaWrite(
    val handle: String,
    val ownerNamespace: String,
    val assetId: String,
    val expectedBytes: Long,
    val expectedSha256: String,
    val mimeType: String,
    val extension: String,
    val session: MediaWriteSession,
)

/**
 * MethodChannel boundary for the v1 media-storage protocol.
 *
 * This phase implements beginWrite, appendChunk and removeStaging. Verification and
 * publication remain deliberately unsupported until the next phase.
 */
class MediaStorageMethodHandler(
    private val storageInfoProvider: MediaStorageInfoProvider,
    private val mediaFileStore: MediaFileStore,
    private val handleGenerator: () -> String = { UUID.randomUUID().toString() },
) : MethodChannel.MethodCallHandler {

    private val sessions = mutableMapOf<String, ActiveMediaWrite>()

    @Synchronized
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val requiredArguments = MediaStorageChannelContract.METHOD_ARGUMENTS[call.method]
        if (requiredArguments == null) {
            result.notImplemented()
            return
        }

        try {
            val arguments = validateEnvelope(call.arguments, requiredArguments)
            when (call.method) {
                MediaStorageChannelContract.METHOD_RESOLVE_STORAGE_INFO -> {
                    result.success(storageInfoProvider.resolve())
                }
                MediaStorageChannelContract.METHOD_BEGIN_WRITE -> {
                    result.success(beginWrite(arguments))
                }
                MediaStorageChannelContract.METHOD_APPEND_CHUNK -> {
                    appendChunk(arguments)
                    result.success(null)
                }
                MediaStorageChannelContract.METHOD_REMOVE_STAGING -> {
                    removeStaging(arguments)
                    result.success(null)
                }
                MediaStorageChannelContract.METHOD_VERIFY_WRITE,
                MediaStorageChannelContract.METHOD_COMMIT_ASSET -> {
                    validateMethodArguments(call.method, arguments)
                    result.error(
                        "unsupportedOperation",
                        "This media storage operation is not available yet.",
                        null,
                    )
                }
            }
        } catch (error: MediaStorageException) {
            val code = MediaStorageChannelContract.ERROR_MAPPING[error.reason]
                ?: "platformFailure"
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
        sessions[handle] = ActiveMediaWrite(
            handle = handle,
            ownerNamespace = owner,
            assetId = assetId,
            expectedBytes = expectedBytes,
            expectedSha256 = expectedSha256,
            mimeType = mimeType,
            extension = extension,
            session = session,
        )
        // Return only the opaque handle and declared metadata; never a path or session ID.
        return mapOf(
            "writeHandle" to handle,
            "assetId" to assetId,
            "expectedBytes" to expectedBytes,
        )
    }

    private fun appendChunk(args: Map<*, *>) {
        validateMethodArguments(MediaStorageChannelContract.METHOD_APPEND_CHUNK, args)
        val handle = args[MediaStorageChannelContract.KEY_WRITE_HANDLE] as String
        val active = sessions[handle]
            ?: throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)
        val offset = (args[MediaStorageChannelContract.KEY_OFFSET] as Number).toLong()
        val bytes = args[MediaStorageChannelContract.KEY_BYTES] as ByteArray
        active.session.append(offset, bytes)
    }

    private fun removeStaging(args: Map<*, *>) {
        validateMethodArguments(MediaStorageChannelContract.METHOD_REMOVE_STAGING, args)
        val handle = args[MediaStorageChannelContract.KEY_WRITE_HANDLE] as String
        val active = sessions[handle]
            ?: throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)
        active.session.cancel()
        sessions.remove(handle)
    }

    private fun validateEnvelope(
        rawArguments: Any?,
        requiredKeys: Set<String>,
    ): Map<*, *> {
        val arguments = rawArguments as? Map<*, *>
            ?: invalidArguments()
        if (arguments.keys.any { it !is String } ||
            arguments.keys.filterIsInstance<String>().toSet() != requiredKeys
        ) {
            invalidArguments()
        }
        val version = arguments[MediaStorageChannelContract.KEY_PROTOCOL_VERSION]
        if (version !is Int || version != MediaStorageChannelContract.PROTOCOL_VERSION) {
            invalidArguments()
        }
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
            if (longValue < 0L || value.toDouble() != longValue.toDouble()) {
                invalidArguments()
            }
            return longValue
        }

        when (method) {
            MediaStorageChannelContract.METHOD_BEGIN_WRITE -> {
                val owner = requiredString(MediaStorageChannelContract.KEY_OWNER_NAMESPACE)
                if (!OWNER_NAMESPACE.matches(owner)) invalidArguments()
                requiredString(MediaStorageChannelContract.KEY_ASSET_ID)
                val expectedBytes = requiredInteger(MediaStorageChannelContract.KEY_EXPECTED_BYTES)
                if (expectedBytes <= 0L ||
                    expectedBytes > MediaSha256Verifier.MAX_MEDIA_BYTES
                ) invalidArguments()
                val sha = requiredString(MediaStorageChannelContract.KEY_EXPECTED_SHA256)
                if (!SHA256_PATTERN.matches(sha)) invalidArguments()
                val mime = requiredString(MediaStorageChannelContract.KEY_MIME_TYPE)
                val extension = requiredString(MediaStorageChannelContract.KEY_EXTENSION)
                if (MediaStorageChannelContract.SUPPORTED_FORMATS[mime]
                        ?.contains(extension.lowercase()) != true
                ) invalidArguments()
            }
            MediaStorageChannelContract.METHOD_APPEND_CHUNK -> {
                requiredString(MediaStorageChannelContract.KEY_WRITE_HANDLE)
                requiredInteger(MediaStorageChannelContract.KEY_OFFSET)
                val bytes = args[MediaStorageChannelContract.KEY_BYTES] as? ByteArray
                    ?: invalidArguments()
                if (bytes.isEmpty() ||
                    bytes.size > MediaStorageChannelContract.MAX_CHUNK_BYTES
                ) invalidArguments()
            }
            MediaStorageChannelContract.METHOD_VERIFY_WRITE,
            MediaStorageChannelContract.METHOD_REMOVE_STAGING -> {
                requiredString(MediaStorageChannelContract.KEY_WRITE_HANDLE)
            }
            MediaStorageChannelContract.METHOD_COMMIT_ASSET -> {
                requiredString(MediaStorageChannelContract.KEY_WRITE_HANDLE)
                if (args[MediaStorageChannelContract.KEY_ASSET] !is Map<*, *>) {
                    invalidArguments()
                }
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
