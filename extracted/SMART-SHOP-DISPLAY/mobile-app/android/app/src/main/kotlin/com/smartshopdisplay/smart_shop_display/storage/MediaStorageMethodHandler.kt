package com.smartshopdisplay.smart_shop_display.storage

import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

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

/**
 * MethodChannel boundary for the v1 media-storage protocol.
 *
 * The handler validates the entire wire envelope before dispatch. Only
 * resolveStorageInfo is implemented in this phase; the five write methods are
 * deliberately reported as unsupported until Phase 6.2C.
 */
class MediaStorageMethodHandler(
    private val storageInfoProvider: MediaStorageInfoProvider,
) : MethodChannel.MethodCallHandler {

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
                MediaStorageChannelContract.METHOD_BEGIN_WRITE,
                MediaStorageChannelContract.METHOD_APPEND_CHUNK,
                MediaStorageChannelContract.METHOD_VERIFY_WRITE,
                MediaStorageChannelContract.METHOD_COMMIT_ASSET,
                MediaStorageChannelContract.METHOD_REMOVE_STAGING -> {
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
            // MediaStorageException messages are path-free by construction.
            result.error(code, error.message ?: "Media storage operation failed.", null)
        } catch (_: Exception) {
            result.error("platformFailure", "Media storage operation failed.", null)
        }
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
