package com.smartshopdisplay.smart_shop_display.storage

import java.io.File
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MediaSha256VerifierTest {
    private data class Sample(val mime: String, val extension: String, val bytes: ByteArray)

    @get:Rule val temporaryFolder = TemporaryFolder()

    private fun verifier(durationMs: Long? = 12_000L) = MediaSha256Verifier(
        durationReader = MediaDurationReader {
            if (durationMs == null) {
                DurationReadResult.Failure(DurationReadResult.FailureReason.DURATION_MISSING)
            } else {
                DurationReadResult.Success(durationMs)
            }
        }
    )

    @Test fun verifiesEveryFormatInTheUnifiedAllowlist() {
        val samples = listOf(
            Sample("image/jpeg", ".jpg", jpeg()),
            Sample("image/jpeg", ".jpeg", jpeg()),
            Sample("image/png", ".png", png()),
            Sample("image/webp", ".webp", webp()),
            Sample("video/mp4", ".mp4", mp4()),
            Sample("audio/mpeg", ".mp3", mp3()),
            Sample("audio/mp4", ".m4a", m4a()),
            Sample("video/webm", ".webm", webm())
        )

        samples.forEachIndexed { index, sample ->
            val file = writeSample("valid-$index", sample.bytes)
            val result = verifier().verify(
                file,
                sample.bytes.size.toLong(),
                sha256(sample.bytes),
                sample.mime,
                sample.extension
            )
            assertEquals(sample.bytes.size.toLong(), result.byteSize)
            assertEquals(sha256(sample.bytes), result.sha256)
            assertEquals(sample.mime, result.mimeType)
            assertEquals(sample.extension, result.extension)
        }
        assertEquals(7, MediaSha256Verifier.SUPPORTED_TYPES.size)
    }

    @Test fun hashesLargePayloadIncrementally() {
        val payload = png() + ByteArray(256 * 1024) { (it % 251).toByte() }
        val file = writeSample("chunked.png", payload)
        val smallBufferVerifier = MediaSha256Verifier(bufferSize = 1024)
        val result = smallBufferVerifier.verify(
            file, payload.size.toLong(), sha256(payload), "image/png", ".png"
        )
        assertEquals(sha256(payload), result.sha256)
    }

    @Test fun rejectsDifferentExpectedDigest() {
        val bytes = png()
        val file = writeSample("digest.png", bytes)
        expectReason(MediaStorageException.Reason.HASH_MISMATCH) {
            verifier().verify(file, bytes.size.toLong(), "0".repeat(64), "image/png", ".png")
        }
    }

    @Test fun rejectsDifferentExpectedSize() {
        val bytes = png()
        val file = writeSample("size.png", bytes)
        expectReason(MediaStorageException.Reason.SIZE_MISMATCH) {
            verifier().verify(file, bytes.size.toLong() + 1, sha256(bytes), "image/png", ".png")
        }
    }

    @Test fun rejectsExtensionWhoseSignatureDoesNotMatch() {
        val bytes = png()
        val file = writeSample("renamed.jpg", bytes)
        expectReason(MediaStorageException.Reason.SIGNATURE_MISMATCH) {
            verifier().verify(file, bytes.size.toLong(), sha256(bytes), "image/jpeg", ".jpg")
        }
    }

    @Test fun rejectsUnsupportedFormat() {
        val bytes = byteArrayOf(0x42, 0x4d, 0x00, 0x00)
        val file = writeSample("unsupported.bmp", bytes)
        expectReason(MediaStorageException.Reason.UNSUPPORTED_FORMAT) {
            verifier().verify(file, bytes.size.toLong(), sha256(bytes), "image/bmp", ".bmp")
        }
    }

    @Test fun rejectsEmptyFile() {
        val file = writeSample("empty.png", byteArrayOf())
        expectReason(MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA) {
            verifier().verify(file, 1, "0".repeat(64), "image/png", ".png")
        }
    }

    @Test fun rejectsTruncatedHeader() {
        val bytes = byteArrayOf(0x89.toByte(), 0x50)
        val file = writeSample("truncated.png", bytes)
        expectReason(MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA) {
            verifier().verify(file, bytes.size.toLong(), sha256(bytes), "image/png", ".png")
        }
    }

    @Test fun rejectsVideoWithoutExtractableDuration() {
        val bytes = mp4()
        val file = writeSample("missing-duration.mp4", bytes)
        expectReason(MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA) {
            verifier(durationMs = null).verify(
                file, bytes.size.toLong(), sha256(bytes), "video/mp4", ".mp4"
            )
        }
    }

    @Test fun rejectsVideoDurationAboveFiftyFiveSeconds() {
        val bytes = mp4()
        val file = writeSample("long-duration.mp4", bytes)
        expectReason(MediaStorageException.Reason.EMPTY_OR_TRUNCATED_MEDIA) {
            verifier(durationMs = 55_001L).verify(
                file, bytes.size.toLong(), sha256(bytes), "video/mp4", ".mp4"
            )
        }
    }

    @Test fun imagesAlwaysHaveNullDuration() {
        val bytes = png()
        val file = writeSample("image-duration.png", bytes)
        val result = verifier(durationMs = 12_000L).verify(
            file, bytes.size.toLong(), sha256(bytes), "image/png", ".png"
        )
        assertEquals(null, result.durationMs)
    }

    @Test fun rejectsMimeExtensionPairNotInAllowlist() {
        val bytes = mp3()
        val file = writeSample("wrong-pair.mp3", bytes)
        expectReason(MediaStorageException.Reason.UNSUPPORTED_FORMAT) {
            verifier().verify(file, bytes.size.toLong(), sha256(bytes), "audio/mp4", ".mp3")
        }
    }

    private fun writeSample(name: String, bytes: ByteArray): File =
        File(temporaryFolder.root, name).also { it.writeBytes(bytes) }

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") {
            "%02x".format(it.toInt() and 0xff)
        }

    private fun expectReason(
        reason: MediaStorageException.Reason,
        block: () -> Unit
    ) {
        try {
            block()
            throw AssertionError("Expected $reason")
        } catch (error: MediaStorageException) {
            assertEquals(reason, error.reason)
        }
    }

    private fun jpeg(): ByteArray =
        byteArrayOf(0xff.toByte(), 0xd8.toByte(), 0xff.toByte(), 0x00, 0xff.toByte(), 0xd9.toByte())

    private fun png(): ByteArray =
        byteArrayOf(0x89.toByte(), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00)

    private fun webp(): ByteArray =
        "RIFF".toByteArray() + byteArrayOf(0, 0, 0, 0) + "WEBP".toByteArray()

    private fun mp4(): ByteArray =
        byteArrayOf(0, 0, 0, 16) + "ftyp".toByteArray() + "isom".toByteArray()

    private fun m4a(): ByteArray =
        byteArrayOf(0, 0, 0, 16) + "ftyp".toByteArray() + "M4A ".toByteArray()

    private fun mp3(): ByteArray =
        "ID3".toByteArray() + byteArrayOf(4, 0, 0, 0, 0, 0, 0)

    private fun webm(): ByteArray =
        byteArrayOf(0x1a, 0x45, 0xdf.toByte(), 0xa3.toByte(), 0x8b.toByte(),
            0x42, 0x82.toByte(), 0x84.toByte()) + "webm".toByteArray()
}
