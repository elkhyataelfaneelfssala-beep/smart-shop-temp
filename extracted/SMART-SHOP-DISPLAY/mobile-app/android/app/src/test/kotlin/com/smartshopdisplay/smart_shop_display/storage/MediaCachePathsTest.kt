package com.smartshopdisplay.smart_shop_display.storage

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeNoException
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MediaCachePathsTest {
    @get:Rule val temporaryFolder = TemporaryFolder()

    @Test fun createsDocumentedDirectoryLayout() {
        val root = temporaryFolder.newFolder("private")
        MediaCachePaths(root).ensureOwnerLayout("owner_123")
        val owner = File(root, "media-cache/v1/owners/owner_123")
        listOf("blobs", "staging", "quarantine", "tmp").forEach {
            assertTrue(File(owner, it).isDirectory)
        }
    }

    @Test fun rejectsPathTraversalNamespace() {
        val root = temporaryFolder.newFolder("private")
        val error = expectStorageException { MediaCachePaths(root).ensureOwnerLayout("../outside") }
        assertEquals(MediaStorageException.Reason.PATH_TRAVERSAL, error.reason)
        assertFalse(File(temporaryFolder.root, "outside").exists())
    }

    @Test fun rejectsDotSegmentsAndSeparators() {
        val root = temporaryFolder.newFolder("private")
        listOf(".", "..", "a/b", "a\\b").forEach { value ->
            val error = expectStorageException { MediaCachePaths(root).ensureOwnerLayout(value) }
            assertTrue(error.reason == MediaStorageException.Reason.INVALID_OWNER_NAMESPACE ||
                error.reason == MediaStorageException.Reason.PATH_TRAVERSAL)
        }
    }

    @Test fun keepsOwnersInSeparateDirectories() {
        val root = temporaryFolder.newFolder("private")
        val paths = MediaCachePaths(root)
        paths.ensureOwnerLayout("owner_a")
        paths.ensureOwnerLayout("owner_b")
        val a = File(root, "media-cache/v1/owners/owner_a")
        val b = File(root, "media-cache/v1/owners/owner_b")
        assertTrue(a.isDirectory)
        assertTrue(b.isDirectory)
        assertNotEquals(a.canonicalPath, b.canonicalPath)
    }

    @Test fun rejectsSymlinkEscapeWhenSupported() {
        val root = temporaryFolder.newFolder("private")
        val owners = File(root, "media-cache/v1/owners")
        assertTrue(owners.mkdirs())
        val outside = temporaryFolder.newFolder("outside")
        val link = File(owners, "escaped")
        try {
            Files.createSymbolicLink(link.toPath(), outside.toPath())
        } catch (error: Exception) {
            assumeNoException("Symbolic links unavailable on this filesystem", error)
        }
        val error = expectStorageException { MediaCachePaths(root).ensureOwnerLayout("escaped") }
        assertEquals(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED, error.reason)
        assertFalse(File(outside, "blobs").exists())
    }

    @Test fun doesNotExposeAbsoluteRootInPublicOutputOrErrors() {
        val root = temporaryFolder.newFolder("private")
        val paths = MediaCachePaths(root)
        paths.ensureOwnerLayout("safe_owner")
        assertFalse(paths.toString().contains(root.absolutePath))
        val error = expectStorageException { paths.ensureOwnerLayout("../../private-data") }
        assertFalse(error.message.orEmpty().contains(root.absolutePath))
        assertFalse(error.toString().contains(root.absolutePath))
    }

    private fun expectStorageException(block: () -> Unit): MediaStorageException {
        try { block(); fail("Expected MediaStorageException") }
        catch (error: MediaStorageException) { return error }
        throw AssertionError("Unreachable")
    }
}
