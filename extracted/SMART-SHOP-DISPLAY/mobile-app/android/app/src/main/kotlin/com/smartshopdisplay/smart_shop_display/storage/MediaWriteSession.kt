package com.smartshopdisplay.smart_shop_display.storage

import java.io.File
import java.io.FileOutputStream
import java.io.IOException

/** Exclusive staging writer. Publishing into blobs is intentionally deferred to Phase 6.1D. */
class MediaWriteSession internal constructor(
    val sessionId: String,
    val expectedBytes: Long,
    private val stagingFile: File,
    private val output: FileOutputStream,
    private val maxBytes: Long,
) {
    var bytesWritten: Long = 0L
        private set
    private var active = true

    /** Appends only at the exact next offset; invalid input aborts and removes staging. */
    @Synchronized
    fun append(offset: Long, chunk: ByteArray) {
        ensureActive()
        if (offset != bytesWritten || chunk.isEmpty()) {
            fail(MediaStorageException.Reason.INVALID_WRITE_OFFSET)
        }
        val count = chunk.size.toLong()
        if (count > expectedBytes - bytesWritten || count > maxBytes - bytesWritten) {
            fail(MediaStorageException.Reason.WRITE_SIZE_EXCEEDED)
        }
        try {
            output.write(chunk)
            bytesWritten += count
        } catch (_: IOException) {
            fail(MediaStorageException.Reason.WRITE_FAILED)
        }
    }

    /** Flushes and forces staged bytes to storage. */
    @Synchronized
    fun flushAndSync() {
        ensureActive()
        try {
            output.flush()
            output.fd.sync()
        } catch (_: IOException) {
            fail(MediaStorageException.Reason.WRITE_FAILED)
        }
    }

    /** Cancels this session and removes its staging file. */
    @Synchronized
    fun cancel() {
        if (!active) return
        active = false
        try { output.close() } catch (_: IOException) { /* best effort */ }
        if (stagingFile.exists() && !stagingFile.delete()) {
            throw MediaStorageException(MediaStorageException.Reason.WRITE_FAILED)
        }
    }

    @Synchronized
    private fun ensureActive() {
        if (!active) throw MediaStorageException(MediaStorageException.Reason.SESSION_CLOSED)
    }

    private fun fail(reason: MediaStorageException.Reason): Nothing {
        cancel()
        throw MediaStorageException(reason)
    }

    override fun toString(): String =
        "MediaWriteSession(sessionId=$sessionId, expectedBytes=$expectedBytes, bytesWritten=$bytesWritten)"
}
