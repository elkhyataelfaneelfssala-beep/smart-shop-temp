package com.smartshopdisplay.smart_shop_display.storage

import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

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

    private fun expect(reason: MediaStorageException.Reason, block: () -> Unit): MediaStorageException {
        try { block(); throw AssertionError("Expected $reason") }
        catch (error: MediaStorageException) {
            assertEquals(reason, error.reason)
            return error
        }
    }
}
