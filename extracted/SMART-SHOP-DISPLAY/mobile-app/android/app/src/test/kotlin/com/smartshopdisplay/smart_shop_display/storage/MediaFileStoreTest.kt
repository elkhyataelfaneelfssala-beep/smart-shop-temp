package com.smartshopdisplay.smart_shop_display.storage

import java.io.File
import java.io.IOException
import android.system.ErrnoException
import android.system.OsConstants
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.junit.rules.TemporaryFolder

@RunWith(RobolectricTestRunner::class)
class MediaFileStoreTest {
    @get:Rule val temporaryFolder = TemporaryFolder()
    private fun staged(root: File, owner: String, id: String) =
        File(root, "media-cache/v1/owners/$owner/staging/$id.part")

    @Test fun appendsMultipleChunksInOrderAndFlushesWithFsync() {
        val root = temporaryFolder.newFolder("multi")
        val session = MediaFileStore(root, sessionIdGenerator = { "multi_session" })
            .beginWrite("owner_a", 6)
        session.append(0, byteArrayOf(1, 2))
        session.append(2, byteArrayOf(3, 4))
        session.append(4, byteArrayOf(5, 6))
        session.flushAndSync()
        assertEquals(6L, session.bytesWritten)
        assertArrayEquals(byteArrayOf(1, 2, 3, 4, 5, 6),
            staged(root, "owner_a", "multi_session").readBytes())
        session.cancel()
        assertFalse(staged(root, "owner_a", "multi_session").exists())
    }

    @Test fun rejectsGapDuplicateAndBackwardOffsetsAndCleansUp() {
        // Each invalid offset gets a fresh session so cleanup from one rejection
        // cannot hide whether the next rejection is independently enforced.
        run {
            val root = temporaryFolder.newFolder("gap-offset")
            val id = "gap_offset"
            val session = MediaFileStore(root, sessionIdGenerator = { id })
                .beginWrite("owner_a", 4)
            session.append(0, byteArrayOf(1, 2))
            expect(MediaStorageException.Reason.INVALID_WRITE_OFFSET) {
                session.append(3, byteArrayOf(3))
            }
            assertFalse(staged(root, "owner_a", id).exists())
        }
        run {
            val root = temporaryFolder.newFolder("duplicate-offset")
            val id = "duplicate_offset"
            val session = MediaFileStore(root, sessionIdGenerator = { id })
                .beginWrite("owner_a", 4)
            session.append(0, byteArrayOf(1, 2))
            expect(MediaStorageException.Reason.INVALID_WRITE_OFFSET) {
                session.append(0, byteArrayOf(3))
            }
            assertFalse(staged(root, "owner_a", id).exists())
        }
        run {
            val root = temporaryFolder.newFolder("backward-offset")
            val id = "backward_offset"
            val session = MediaFileStore(root, sessionIdGenerator = { id })
                .beginWrite("owner_a", 4)
            session.append(0, byteArrayOf(1, 2))
            expect(MediaStorageException.Reason.INVALID_WRITE_OFFSET) {
                session.append(1, byteArrayOf(3))
            }
            assertFalse(staged(root, "owner_a", id).exists())
        }
    }
    @Test fun rejectsExpectedSizeOverflowBeforeWritingChunk() {
        val root = temporaryFolder.newFolder("expected")
        val id = "expected_overflow"
        val session = MediaFileStore(root, sessionIdGenerator = { id }).beginWrite("owner_a", 3)
        session.append(0, byteArrayOf(1, 2))
        expect(MediaStorageException.Reason.WRITE_SIZE_EXCEEDED) {
            session.append(2, byteArrayOf(3, 4))
        }
        assertFalse(staged(root, "owner_a", id).exists())
    }

    @Test fun enforcesHardLimitDuringAppendAndAtCreation() {
        val root = temporaryFolder.newFolder("hard")
        val store = MediaFileStore(root, maxBytes = 4, sessionIdGenerator = { "hard_limit" })
        expect(MediaStorageException.Reason.INVALID_EXPECTED_METADATA) {
            store.beginWrite("owner_a", 5)
        }
        val session = store.beginWrite("owner_a", 4)
        expect(MediaStorageException.Reason.WRITE_SIZE_EXCEEDED) {
            session.append(0, ByteArray(5))
        }
        assertFalse(staged(root, "owner_a", "hard_limit").exists())
    }

    @Test fun duplicateSessionNeverTruncatesOrReplacesExistingFile() {
        val root = temporaryFolder.newFolder("duplicate-session")
        val store = MediaFileStore(root, sessionIdGenerator = { "same_id" })
        val first = store.beginWrite("owner_a", 4)
        first.append(0, byteArrayOf(7, 8))
        expect(MediaStorageException.Reason.SESSION_ALREADY_EXISTS) {
            store.beginWrite("owner_a", 4)
        }
        assertArrayEquals(byteArrayOf(7, 8), staged(root, "owner_a", "same_id").readBytes())
        first.cancel()
    }

    @Test fun separatesOwnersEvenWhenSessionIdentifiersMatch() {
        val root = temporaryFolder.newFolder("owners")
        val store = MediaFileStore(root, sessionIdGenerator = { "same_owner_local_id" })
        val a = store.beginWrite("owner_a", 1)
        val b = store.beginWrite("owner_b", 1)
        a.append(0, byteArrayOf(11))
        b.append(0, byteArrayOf(22))
        assertArrayEquals(byteArrayOf(11), staged(root, "owner_a", "same_owner_local_id").readBytes())
        assertArrayEquals(byteArrayOf(22), staged(root, "owner_b", "same_owner_local_id").readBytes())
        a.cancel()
        b.cancel()
    }

    @Test fun cancelDeletesStagingAndClosesSession() {
        val root = temporaryFolder.newFolder("cancel")
        val id = "cancel_session"
        val session = MediaFileStore(root, sessionIdGenerator = { id }).beginWrite("owner_a", 3)
        session.append(0, byteArrayOf(1))
        session.cancel()
        session.cancel()
        assertFalse(staged(root, "owner_a", id).exists())
        expect(MediaStorageException.Reason.SESSION_CLOSED) {
            session.append(1, byteArrayOf(2))
        }
    }

    @Test fun invalidSessionIdCannotEscapeStagingDirectory() {
        val root = temporaryFolder.newFolder("bad-id")
        val store = MediaFileStore(root, sessionIdGenerator = { "../outside" })
        expect(MediaStorageException.Reason.INVALID_SESSION_ID) {
            store.beginWrite("owner_a", 1)
        }
        assertFalse(File(root, "media-cache/v1/owners/outside.part").exists())
    }

    @Test fun publicResultsAndErrorsNeverExposeAbsolutePaths() {
        val root = temporaryFolder.newFolder("no-path")
        val session = MediaFileStore(root, sessionIdGenerator = { "safe_id" })
            .beginWrite("owner_a", 2)
        assertFalse(session.toString().contains(root.absolutePath))
        val error = expect(MediaStorageException.Reason.INVALID_WRITE_OFFSET) {
            session.append(1, byteArrayOf(1))
        }
        assertFalse(error.message.orEmpty().contains(root.absolutePath))
        assertFalse(error.toString().contains(root.absolutePath))
    }
 
    private class JvmAtomicFileOperations : AtomicMediaFileOperations {
        override fun linkNoReplace(source: File, destination: File): Boolean {
            return try {
                java.nio.file.Files.createLink(destination.toPath(), source.toPath())
                true
            } catch (_: java.nio.file.FileAlreadyExistsException) {
                false
            } catch (error: java.io.IOException) {
                throw error
            }
        }

        override fun unlink(file: File) {
            java.nio.file.Files.delete(file.toPath())
        }

        override fun syncDirectory(directory: File): Boolean {
            // JVM tests explicitly model a filesystem where directory fsync is unsupported.
            return false
        }
    }

    @Test fun publishFailuresReportOnlyStageAndCauseClass() {
        val cases = listOf("link", "syncBlobsDir", "removeStaging", "syncStagingDir")
        cases.forEachIndexed { index, expectedStage ->
            val root = temporaryFolder.newFolder("publish-stage-$index")
            val store = MediaFileStore(
                root,
                sessionIdGenerator = { "stage_test_$index" },
                fileOperations = FailingAtomicFileOperations(expectedStage)
            )
            val payload = byteArrayOf(0x89.toByte(), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a)
            val session = store.beginWrite("owner_a", payload.size.toLong())
            session.append(0, payload)
            val error = try {
                store.publish(session, sha256(payload), "image/png", ".png")
                throw AssertionError("Expected injected failure")
            } catch (failure: MediaStorageException) {
                failure
            }
            assertEquals(MediaStorageException.Reason.PUBLISH_FAILED, error.reason)
            assertEquals(
                "Unable to publish verified media atomically (stage=$expectedStage, cause=IOException)",
                error.message
            )
            assertFalse(error.message.orEmpty().contains(root.absolutePath))
            assertFalse(error.message.orEmpty().contains("owner_a"))
        }
    }

    private class FailingAtomicFileOperations(private val failurePoint: String) : AtomicMediaFileOperations {
        private var failed = false
        private fun failIf(point: String) {
            if (!failed && failurePoint == point) {
                failed = true
                throw IOException("injected filesystem failure")
            }
        }
        override fun linkNoReplace(source: File, destination: File): Boolean {
            failIf("link")
            return try {
                java.nio.file.Files.createLink(destination.toPath(), source.toPath())
                true
            } catch (_: java.nio.file.FileAlreadyExistsException) {
                false
            }
        }
        override fun unlink(file: File) {
            if (file.parentFile?.name == "staging") failIf("removeStaging")
            java.nio.file.Files.delete(file.toPath())
        }
        override fun syncDirectory(directory: File): Boolean {
            if (directory.name == "staging") failIf("syncStagingDir")
            else if (directory.name != "quarantine") failIf("syncBlobsDir")
            return false
        }
    }

    private val pngBytes = byteArrayOf(
        0x89.toByte(), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a
    )

    private fun sha256(bytes: ByteArray): String =
        java.security.MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") {
            "%02x".format(it.toInt() and 0xff)
        }

    private fun createStore(root: File, id: String) =
        MediaFileStore(
            root,
            sessionIdGenerator = { id },
            fileOperations = JvmAtomicFileOperations()
        )

    private fun blob(root: File, owner: String, sha: String) =
        File(root, "media-cache/v1/owners/$owner/blobs/${sha.take(2)}/$sha.png")

    @Test fun linkErrnosFallbackToNoReplaceRenameAndSyncBothDirectories() {
        val fallbackErrnos = listOf(
            OsConstants.EPERM,
            OsConstants.EACCES,
            OsConstants.EXDEV,
            OsConstants.EOPNOTSUPP,
            OsConstants.ENOSYS
        )
        fallbackErrnos.forEachIndexed { index, errno ->
            val root = temporaryFolder.newFolder("rename-fallback-$index")
            val operations = ErrnoLinkFailureOperations(errno)
            val store = MediaFileStore(
                root,
                sessionIdGenerator = { "rename_fallback_$index" },
                fileOperations = operations
            )
            val session = store.beginWrite("owner_a", pngBytes.size.toLong())
            session.append(0, pngBytes)

            val published = store.publish(session, sha256(pngBytes), "image/png", ".png")

            assertFalse(published.reusedExisting)
            assertArrayEquals(pngBytes, blob(root, "owner_a", sha256(pngBytes)).readBytes())
            assertFalse(staged(root, "owner_a", "rename_fallback_$index").exists())
            assertEquals(1, operations.renameCalls)
            assertEquals(0, operations.stagingUnlinkCalls)
            assertTrue(operations.syncedDirectories.contains("blobs"))
            assertTrue(operations.syncedDirectories.contains("staging"))
        }
    }

    @Test fun unsupportedLinkFallbackDoesNotApplyToOtherErrnos() {
        val root = temporaryFolder.newFolder("rename-fallback-other-errno")
        val operations = ErrnoLinkFailureOperations(12345)
        val store = MediaFileStore(
            root,
            sessionIdGenerator = { "other_errno" },
            fileOperations = operations
        )
        val session = store.beginWrite("owner_a", pngBytes.size.toLong())
        session.append(0, pngBytes)

        val error = try {
            store.publish(session, sha256(pngBytes), "image/png", ".png")
            throw AssertionError("Expected injected link failure")
        } catch (failure: MediaStorageException) {
            failure
        }

        assertEquals(MediaStorageException.Reason.PUBLISH_FAILED, error.reason)
        assertEquals(
            "Unable to publish verified media atomically (stage=link, cause=ErrnoException)",
            error.message
        )
        assertEquals(0, operations.renameCalls)
        assertFalse(blob(root, "owner_a", sha256(pngBytes)).exists())
    }

    @Test fun existingTargetIsVerifiedAndReusedWithoutRenameOrReplacement() {
        val root = temporaryFolder.newFolder("rename-fallback-existing")
        val sha = sha256(pngBytes)
        val first = createStore(root, "existing_first").beginWrite("owner_a", pngBytes.size.toLong())
        first.append(0, pngBytes)
        createStore(root, "existing_first").publish(first, sha, "image/png", ".png")
        val finalFile = blob(root, "owner_a", sha)
        val original = finalFile.readBytes()

        val operations = ErrnoLinkFailureOperations(OsConstants.EPERM)
        val second = MediaFileStore(
            root,
            sessionIdGenerator = { "existing_second" },
            fileOperations = operations
        ).beginWrite("owner_a", pngBytes.size.toLong())
        second.append(0, pngBytes)

        val reused = MediaFileStore(
            root,
            sessionIdGenerator = { "unused" },
            fileOperations = operations
        ).publish(second, sha, "image/png", ".png")

        assertTrue(reused.reusedExisting)
        assertArrayEquals(original, finalFile.readBytes())
        assertEquals(0, operations.renameCalls)
        assertFalse(staged(root, "owner_a", "existing_second").exists())
    }

    private class ErrnoLinkFailureOperations(private val errno: Int) : AtomicMediaFileOperations {
        var renameCalls = 0
        var stagingUnlinkCalls = 0
        val syncedDirectories = mutableListOf<String>()

        override fun linkNoReplace(source: File, destination: File): Boolean {
            if (destination.exists()) return false
            throw IOException("link failed", ErrnoException("link", errno))
        }

        override fun renameNoReplace(source: File, destination: File): Boolean {
            renameCalls++
            return try {
                java.nio.file.Files.move(source.toPath(), destination.toPath())
                true
            } catch (_: java.nio.file.FileAlreadyExistsException) {
                false
            }
        }

        override fun unlink(file: File) {
            if (file.parentFile?.name == "staging") stagingUnlinkCalls++
            java.nio.file.Files.delete(file.toPath())
        }

        override fun syncDirectory(directory: File): Boolean {
            syncedDirectories += if (directory.parentFile?.name == "blobs") {
                "blobs"
            } else {
                directory.name
            }
            return true
        }
    }

    @Test fun publishesVerifiedMediaToContentAddressedBlob() {
        val root = temporaryFolder.newFolder("publish-success")
        val store = createStore(root, "publish_success")
        val session = store.beginWrite("owner_a", pngBytes.size.toLong())
        session.append(0, pngBytes)

        val published = store.publish(session, sha256(pngBytes), "image/png", ".png")

        assertEquals(sha256(pngBytes), published.sha256)
        assertEquals(pngBytes.size.toLong(), published.byteSize)
        assertEquals("image/png", published.mimeType)
        assertEquals(".png", published.extension)
        assertFalse(published.reusedExisting)
        assertArrayEquals(pngBytes, blob(root, "owner_a", sha256(pngBytes)).readBytes())
        assertFalse(staged(root, "owner_a", "publish_success").exists())
        assertTrue(published.relativePath.startsWith("media-cache/v1/owners/owner_a/blobs/"))
    }

    @Test fun wrongDigestNeverPublishesAndStagingIsQuarantined() {
        val root = temporaryFolder.newFolder("publish-bad-hash")
        val store = createStore(root, "bad_hash")
        val session = store.beginWrite("owner_a", pngBytes.size.toLong())
        session.append(0, pngBytes)
        val wrongHash = "0".repeat(64)

        expect(MediaStorageException.Reason.HASH_MISMATCH) {
            store.publish(session, wrongHash, "image/png", ".png")
        }

        assertFalse(blob(root, "owner_a", wrongHash).exists())
        assertFalse(staged(root, "owner_a", "bad_hash").exists())
        assertTrue(File(root, "media-cache/v1/owners/owner_a/quarantine").listFiles()
            .orEmpty().any { it.name.startsWith("bad_hash.") })
    }

    @Test fun identicalExistingBlobIsVerifiedReusedAndNeverReplaced() {
        val root = temporaryFolder.newFolder("publish-reuse")
        val sha = sha256(pngBytes)
        val store = createStore(root, "first_write")
        val first = store.beginWrite("owner_a", pngBytes.size.toLong())
        first.append(0, pngBytes)
        store.publish(first, sha, "image/png", ".png")
        val finalFile = blob(root, "owner_a", sha)
        val originalBytes = finalFile.readBytes()

        val second = createStore(root, "second_write")
            .beginWrite("owner_a", pngBytes.size.toLong())
        second.append(0, pngBytes)
        val reused = createStore(root, "unused_id").publish(
            second, sha, "image/png", ".png"
        )

        assertTrue(reused.reusedExisting)
        assertArrayEquals(originalBytes, finalFile.readBytes())
        assertFalse(staged(root, "owner_a", "second_write").exists())
    }

    @Test fun corruptOrDifferentExistingBlobIsNeverReplacedOrAccepted() {
        val root = temporaryFolder.newFolder("publish-conflict")
        val sha = sha256(pngBytes)
        val finalFile = blob(root, "owner_a", sha)
        assertTrue(finalFile.parentFile!!.mkdirs())
        val corruptBytes = byteArrayOf(1, 2, 3, 4, 5, 6, 7, 8)
        finalFile.writeBytes(corruptBytes)

        val store = createStore(root, "conflict_write")
        val session = store.beginWrite("owner_a", pngBytes.size.toLong())
        session.append(0, pngBytes)

        expect(MediaStorageException.Reason.BLOB_CONFLICT) {
            store.publish(session, sha, "image/png", ".png")
        }

        assertArrayEquals(corruptBytes, finalFile.readBytes())
        assertFalse(staged(root, "owner_a", "conflict_write").exists())
        assertTrue(File(root, "media-cache/v1/owners/owner_a/quarantine").listFiles()
            .orEmpty().any { it.name.startsWith("conflict_write.") })
    }

    @Test fun publishingSameDigestKeepsOwnersStrictlyIsolated() {
        val root = temporaryFolder.newFolder("publish-owner-isolation")
        val sha = sha256(pngBytes)
        val ownerA = createStore(root, "owner_a_write").beginWrite("owner_a", pngBytes.size.toLong())
        val ownerB = createStore(root, "owner_b_write").beginWrite("owner_b", pngBytes.size.toLong())
        ownerA.append(0, pngBytes)
        ownerB.append(0, pngBytes)

        val resultA = createStore(root, "unused_a").publish(ownerA, sha, "image/png", ".png")
        val resultB = createStore(root, "unused_b").publish(ownerB, sha, "image/png", ".png")

        assertTrue(blob(root, "owner_a", sha).isFile)
        assertTrue(blob(root, "owner_b", sha).isFile)
        assertFalse(resultA.relativePath == resultB.relativePath)
        assertTrue(resultA.relativePath.contains("/owners/owner_a/"))
        assertTrue(resultB.relativePath.contains("/owners/owner_b/"))
    }

    @Test fun publicationResultsAndErrorsNeverExposeAbsolutePaths() {
        val root = temporaryFolder.newFolder("publish-no-path")
        val store = createStore(root, "no_path")
        val session = store.beginWrite("owner_a", pngBytes.size.toLong())
        session.append(0, pngBytes)
        val published = store.publish(session, sha256(pngBytes), "image/png", ".png")
        assertFalse(published.relativePath.contains(root.absolutePath))
        assertFalse(published.toString().contains(root.absolutePath))
    }

    @Test fun signatureMismatchNeverPublishesFinalBlob() {
        val root = temporaryFolder.newFolder("publish-bad-signature")
        val store = createStore(root, "bad_signature")
        // Keep the payload long enough to satisfy the MP4 minimum-header length,
        // while retaining a PNG signature so the verifier reaches SIGNATURE_MISMATCH
        // rather than correctly classifying an 8-byte input as truncated MP4.
        val signatureMismatchBytes = pngBytes + byteArrayOf(0x00, 0x00, 0x00, 0x00)
        val session = store.beginWrite("owner_a", signatureMismatchBytes.size.toLong())
        session.append(0, signatureMismatchBytes)
        val expectedHash = sha256(signatureMismatchBytes)

        expect(MediaStorageException.Reason.SIGNATURE_MISMATCH) {
            store.publish(session, expectedHash, "video/mp4", ".mp4")
        }

        assertFalse(File(
            root,
            "media-cache/v1/owners/owner_a/blobs/${expectedHash.take(2)}/$expectedHash.mp4"
        ).exists())
        assertFalse(staged(root, "owner_a", "bad_signature").exists())
        assertTrue(File(root, "media-cache/v1/owners/owner_a/quarantine").listFiles()
            .orEmpty().any { it.name.startsWith("bad_signature.") })
    }

    private fun expect(reason: MediaStorageException.Reason, block: () -> Unit): MediaStorageException {
        try { block(); throw AssertionError("Expected $reason") }
        catch (error: MediaStorageException) {
            assertEquals(reason, error.reason)
            return error
        }
    }
}
