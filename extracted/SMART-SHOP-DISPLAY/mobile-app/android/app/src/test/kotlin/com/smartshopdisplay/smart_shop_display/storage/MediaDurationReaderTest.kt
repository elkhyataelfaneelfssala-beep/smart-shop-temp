package com.smartshopdisplay.smart_shop_display.storage

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MediaDurationReaderTest {
    @get:Rule val temporaryFolder = TemporaryFolder()

    private class FakeRetriever(
        private val duration: String? = "12500",
        private val openFailure: Boolean = false,
        private val readFailure: Boolean = false,
        private val releaseFailure: Boolean = false,
    ) : MediaMetadataRetrieverHandle {
        var openedPath: String? = null
        var released = false

        override fun setDataSource(path: String) {
            openedPath = path
            if (openFailure) throw IllegalStateException("private open failure")
        }

        override fun extractDurationMetadata(): String? {
            if (readFailure) throw IllegalStateException("private metadata failure")
            return duration
        }

        override fun release() {
            released = true
            if (releaseFailure) throw IllegalStateException("private release failure")
        }
    }

    private fun reader(fake: FakeRetriever) = AndroidMediaDurationReader(
        MediaMetadataRetrieverFactory { fake }
    )

    @Test fun returnsPositiveDurationAndReleasesRetriever() {
        val fake = FakeRetriever(duration = "12500")
        val result = reader(fake).readDuration(File(temporaryFolder.root, "staged.mp4"))

        assertEquals(DurationReadResult.Success(12500L), result)
        assertTrue(fake.released)
    }

    @Test fun reportsMissingDurationAndReleasesRetriever() {
        val fake = FakeRetriever(duration = null)
        val result = reader(fake).readDuration(File(temporaryFolder.root, "staged.mp4"))

        assertEquals(
            DurationReadResult.Failure(DurationReadResult.FailureReason.DURATION_MISSING),
            result
        )
        assertTrue(fake.released)
    }

    @Test fun reportsNonNumericAndNonPositiveDurationsAsInvalid() {
        listOf("unknown", "0", "-1").forEach { raw ->
            val fake = FakeRetriever(duration = raw)
            val result = reader(fake).readDuration(File(temporaryFolder.root, "staged.mp4"))
            assertEquals(
                DurationReadResult.Failure(DurationReadResult.FailureReason.DURATION_INVALID),
                result
            )
            assertTrue(fake.released)
        }
    }

    @Test fun reportsOpenFailureWithoutLeakingPathAndStillReleases() {
        val fake = FakeRetriever(openFailure = true)
        val privatePath = File(temporaryFolder.root, "secret-staging-name.mp4")
        val result = reader(fake).readDuration(privatePath)

        assertEquals(
            DurationReadResult.Failure(DurationReadResult.FailureReason.OPEN_FAILED),
            result
        )
        assertTrue(fake.released)
        assertTrue(result.toString().contains(privatePath.absolutePath).not())
    }

    @Test fun reportsMetadataReadFailureAndStillReleases() {
        val fake = FakeRetriever(readFailure = true)
        val result = reader(fake).readDuration(File(temporaryFolder.root, "staged.mp4"))

        assertEquals(
            DurationReadResult.Failure(DurationReadResult.FailureReason.METADATA_READ_FAILED),
            result
        )
        assertTrue(fake.released)
    }

    @Test fun reportsReleaseFailureWithoutReturningUnverifiedDuration() {
        val fake = FakeRetriever(duration = "12500", releaseFailure = true)
        val result = reader(fake).readDuration(File(temporaryFolder.root, "staged.mp4"))

        assertEquals(
            DurationReadResult.Failure(DurationReadResult.FailureReason.RESOURCE_RELEASE_FAILED),
            result
        )
        assertTrue(fake.released)
    }
}
