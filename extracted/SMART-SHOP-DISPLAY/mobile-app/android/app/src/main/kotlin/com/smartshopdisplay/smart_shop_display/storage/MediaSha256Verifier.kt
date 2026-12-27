package com.smartshopdisplay.smart_shop_display.storage

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.security.MessageDigest
import java.util.Locale

/**
 * Streams a media file once to compute SHA-256 and actual length, retaining only a
 * bounded header and a two-byte tail for signature checks. The payload is never loaded
 * into memory as a whole.
 *
 * This validates basic file signatures, not full container/codec integrity or malware.
 */
class MediaSha256Verifier(
    private val maxBytes: Long = MAX_MEDIA_BYTES,
    private val bufferSize: Int = DEFAULT_BUFFER_SIZE,
    private val durationReader: MediaDurationReader = AndroidMediaDurationReader(),
) {
    data class VerificationResult(
        val sha256: String,
        val byteSize: Long,
        val mimeType: String,
        val extension: String,
        val durationMs: Long?,
    )

    init {
        require(maxBytes > 0) { "maxBytes must be positive" }
        require(bufferSize > 0) { "bufferSize must be positive" }
    }

    @Throws(MediaStorageException::class)
    fun verify(
        file: File,
        expectedBytes: Long,
        expectedSha256: String,
        mimeType: String,
        extension: String,
    ): VerificationResult {
        if (expectedBytes <= 0 || expectedBytes > maxBytes ||
            !SHA256_PATTERN.matches(expectedSha256)
        ) {
            throw MediaStorageException(
                MediaStorageException.Reason.INVALID_EXPECTED_METADATA
            )
        }

        val normalizedExtension = extension.lowercase(Locale.ROOT)
        if (SUPPORTED_TYPES[mimeType]?.contains(normalizedExtension) != true) {
            throw MediaStorageException(MediaStorageException.Reason.UNSUPPORTED_FORMAT)
        }

        if (!file.isFile || !file.exists()) {
            throw MediaStorageException(MediaStorageException.Reason.MEDIA_READ_FAILED)
        }
        if (file.length() == 0L) {
            throw MediaStorageException(MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA)
        }
        if (file.length() > maxBytes) {
            throw MediaStorageException(MediaStorageException.Reason.MEDIA_TOO_LARGE)
        }
        if (file.length() != expectedBytes) {
            throw MediaStorageException(MediaStorageException.Reason.SIZE_MISMATCH)
        }

        val digest = MessageDigest.getInstance("SHA-256")
        val header = ByteArrayOutputStream(HEADER_LIMIT)
        var tailFirst = -1
        var tailLast = -1
        var totalBytes = 0L
        val buffer = ByteArray(bufferSize)

        try {
            FileInputStream(file).use { input ->
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    if (read == 0) continue

                    totalBytes += read.toLong()
                    if (totalBytes > maxBytes) {
                        throw MediaStorageException(
                            MediaStorageException.Reason.MEDIA_TOO_LARGE
                        )
                    }
                    digest.update(buffer, 0, read)

                    val headerRemaining = HEADER_LIMIT - header.size()
                    if (headerRemaining > 0) {
                        header.write(buffer, 0, minOf(read, headerRemaining))
                    }
                    for (index in 0 until read) {
                        val value = buffer[index].toInt() and 0xff
                        tailFirst = tailLast
                        tailLast = value
                    }
                }
            }
        } catch (error: MediaStorageException) {
            throw error
        } catch (error: IOException) {
            throw MediaStorageException(
                MediaStorageException.Reason.MEDIA_READ_FAILED,
                error
            )
        }

        if (totalBytes == 0L || totalBytes < minimumHeaderBytes(mimeType)) {
            throw MediaStorageException(
                MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA
            )
        }
        if (totalBytes != expectedBytes) {
            throw MediaStorageException(MediaStorageException.Reason.SIZE_MISMATCH)
        }

        val actualSha256 = digest.digest().toHex()
        if (!actualSha256.equals(expectedSha256, ignoreCase = true)) {
            throw MediaStorageException(MediaStorageException.Reason.HASH_MISMATCH)
        }

        if (!hasMatchingSignature(
                mimeType,
                header.toByteArray(),
                tailFirst,
                tailLast
            )
        ) {
            throw MediaStorageException(MediaStorageException.Reason.SIGNATURE_MISMATCH)
        }

        val durationMs = if (mimeType in VIDEO_MIME_TYPES) {
            when (val duration = durationReader.readDuration(file)) {
                is DurationReadResult.Success -> {
                    if (duration.durationMs !in 1L..MAX_VIDEO_DURATION_MS) {
                        throw MediaStorageException(
                            MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA
                        )
                    }
                    duration.durationMs
                }
                is DurationReadResult.Failure -> throw MediaStorageException(
                    MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA
                )
            }
        } else {
            null
        }

        return VerificationResult(
            sha256 = actualSha256,
            byteSize = totalBytes,
            mimeType = mimeType,
            extension = normalizedExtension,
            durationMs = durationMs
        )
    }

    private fun minimumHeaderBytes(mimeType: String): Int = when (mimeType) {
        "image/jpeg" -> 3
        "image/png" -> PNG_SIGNATURE.size
        "image/webp" -> 12
        "video/mp4", "audio/mp4" -> 12
        "audio/mpeg" -> 2
        "video/webm" -> 8
        else -> Int.MAX_VALUE
    }

    private fun hasMatchingSignature(
        mimeType: String,
        header: ByteArray,
        tailFirst: Int,
        tailLast: Int,
    ): Boolean = when (mimeType) {
        "image/jpeg" ->
            header.startsWithBytes(JPEG_PREFIX) &&
                tailFirst == 0xff && tailLast == 0xd9
        "image/png" -> header.startsWithBytes(PNG_SIGNATURE)
        "image/webp" ->
            header.size >= 12 &&
                header.startsWithAscii("RIFF", 0) &&
                header.startsWithAscii("WEBP", 8)
        "video/mp4" -> {
            val brand = header.asciiAt(8, 4)
            header.size >= 12 && header.startsWithAscii("ftyp", 4) &&
                brand in MP4_VIDEO_BRANDS
        }
        "audio/mp4" ->
            header.size >= 12 && header.startsWithAscii("ftyp", 4) &&
                header.asciiAt(8, 4) in M4A_AUDIO_BRANDS
        "audio/mpeg" ->
            header.startsWithAscii("ID3", 0) ||
                (header.size >= 2 &&
                    (header[0].toInt() and 0xff) == 0xff &&
                    ((header[1].toInt() and 0xe0) == 0xe0))
        "video/webm" -> hasWebmDocType(header)
        else -> false
    }

    /** EBML magic alone also identifies Matroska; require the EBML DocType "webm". */
    private fun hasWebmDocType(header: ByteArray): Boolean {
        if (!header.startsWithBytes(EBML_MAGIC)) return false
        val docTypeId = byteArrayOf(0x42, 0x82.toByte())
        val index = header.indexOfSequence(docTypeId, EBML_MAGIC.size)
        if (index < 0 || index + 3 >= header.size) return false
        val lengthByte = header[index + 2].toInt() and 0xff
        val length = vintValueLength(lengthByte) ?: return false
        val valueStart = index + 2 + length
        return valueStart + 4 <= header.size &&
            header.copyOfRange(valueStart, valueStart + 4)
                .contentEquals(WEBM_DOCTYPE)
    }

    private fun vintValueLength(firstByte: Int): Int? {
        if (firstByte == 0) return null
        for (length in 1..4) {
            if ((firstByte and (0x80 shr (length - 1))) != 0) return length
        }
        return null
    }

    private fun ByteArray.startsWithBytes(prefix: ByteArray): Boolean {
        if (size < prefix.size) return false
        return prefix.indices.all { this[it] == prefix[it] }
    }

    private fun ByteArray.startsWithAscii(value: String, offset: Int): Boolean {
        if (offset < 0 || offset + value.length > size) return false
        return value.indices.all { this[offset + it].toInt().toChar() == value[it] }
    }

    private fun ByteArray.asciiAt(offset: Int, length: Int): String {
        if (offset < 0 || length < 0 || offset + length > size) return ""
        return String(this, offset, length, Charsets.US_ASCII)
    }

    private fun ByteArray.indexOfSequence(sequence: ByteArray, start: Int): Int {
        if (sequence.isEmpty()) return -1
        for (index in start..(size - sequence.size)) {
            if (sequence.indices.all { this[index + it] == sequence[it] }) return index
        }
        return -1
    }

    private fun ByteArray.toHex(): String = joinToString("") {
        "%02x".format(it.toInt() and 0xff)
    }

    companion object {
        const val MAX_MEDIA_BYTES = 100L * 1024L * 1024L
        const val MAX_VIDEO_DURATION_MS = 55_000L
        const val DEFAULT_BUFFER_SIZE = 8 * 1024
        private val VIDEO_MIME_TYPES = setOf("video/mp4", "video/webm")
        private const val HEADER_LIMIT = 4096

        private val SHA256_PATTERN = Regex("^[a-fA-F0-9]{64}$")
        private val JPEG_PREFIX = byteArrayOf(0xff.toByte(), 0xd8.toByte(), 0xff.toByte())
        private val PNG_SIGNATURE = byteArrayOf(
            0x89.toByte(), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a
        )
        private val EBML_MAGIC = byteArrayOf(0x1a, 0x45, 0xdf.toByte(), 0xa3.toByte())
        private val WEBM_DOCTYPE = "webm".toByteArray(Charsets.US_ASCII)
        private val MP4_VIDEO_BRANDS = setOf(
            "isom", "iso2", "iso3", "iso4", "iso5", "iso6",
            "mp41", "mp42", "avc1", "dash", "MSNV",
            "3gp4", "3gp5", "3gp6"
        )
        private val M4A_AUDIO_BRANDS = setOf("M4A ", "M4B ", "M4P ")

        /** Unified union: original manifest/Python contract plus the Dart WebM entry. */
        val SUPPORTED_TYPES: Map<String, Set<String>> = mapOf(
            "image/jpeg" to setOf(".jpg", ".jpeg"),
            "image/png" to setOf(".png"),
            "image/webp" to setOf(".webp"),
            "video/mp4" to setOf(".mp4"),
            "audio/mpeg" to setOf(".mp3"),
            "audio/mp4" to setOf(".m4a"),
            "video/webm" to setOf(".webm")
        )
    }
}
