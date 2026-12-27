package com.smartshopdisplay.smart_shop_display.storage

import android.media.MediaMetadataRetriever
import java.io.File

/** Reads duration from the staged local media file; failures never expose its path. */
fun interface MediaDurationReader {
    fun readDuration(file: File): DurationReadResult
}

sealed class DurationReadResult {
    data class Success(val durationMs: Long) : DurationReadResult()
    data class Failure(val reason: FailureReason) : DurationReadResult()

    enum class FailureReason {
        OPEN_FAILED,
        DURATION_MISSING,
        DURATION_INVALID,
        METADATA_READ_FAILED,
        RESOURCE_RELEASE_FAILED,
    }
}

/** Small injectable seam around the Android retriever for deterministic JVM tests. */
interface MediaMetadataRetrieverHandle {
    fun setDataSource(path: String)
    fun extractDurationMetadata(): String?
    fun release()
}

fun interface MediaMetadataRetrieverFactory {
    fun create(): MediaMetadataRetrieverHandle
}

object AndroidMediaMetadataRetrieverFactory : MediaMetadataRetrieverFactory {
    override fun create(): MediaMetadataRetrieverHandle {
        val retriever = MediaMetadataRetriever()
        return object : MediaMetadataRetrieverHandle {
            override fun setDataSource(path: String) {
                retriever.setDataSource(path)
            }

            override fun extractDurationMetadata(): String? =
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)

            override fun release() {
                retriever.release()
            }
        }
    }
}

class AndroidMediaDurationReader(
    private val retrieverFactory: MediaMetadataRetrieverFactory =
        AndroidMediaMetadataRetrieverFactory,
) : MediaDurationReader {
    override fun readDuration(file: File): DurationReadResult {
        val retriever = try {
            retrieverFactory.create()
        } catch (_: Exception) {
            return DurationReadResult.Failure(DurationReadResult.FailureReason.OPEN_FAILED)
        }

        var result: DurationReadResult = DurationReadResult.Failure(
            DurationReadResult.FailureReason.METADATA_READ_FAILED
        )
        try {
            val opened = try {
                retriever.setDataSource(file.absolutePath)
                true
            } catch (_: Exception) {
                result = DurationReadResult.Failure(
                    DurationReadResult.FailureReason.OPEN_FAILED
                )
                false
            }
            if (opened) {
                try {
                    val rawDuration = retriever.extractDurationMetadata()
                    result = when {
                        rawDuration == null -> DurationReadResult.Failure(
                            DurationReadResult.FailureReason.DURATION_MISSING
                        )
                        else -> {
                            val duration = rawDuration.toLongOrNull()
                            if (duration != null && duration > 0L) {
                                DurationReadResult.Success(duration)
                            } else {
                                DurationReadResult.Failure(
                                    DurationReadResult.FailureReason.DURATION_INVALID
                                )
                            }
                        }
                    }
                } catch (_: Exception) {
                    result = DurationReadResult.Failure(
                        DurationReadResult.FailureReason.METADATA_READ_FAILED
                    )
                }
            }
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
                result = DurationReadResult.Failure(
                    DurationReadResult.FailureReason.RESOURCE_RELEASE_FAILED
                )
            }
        }
        return result
    }}
