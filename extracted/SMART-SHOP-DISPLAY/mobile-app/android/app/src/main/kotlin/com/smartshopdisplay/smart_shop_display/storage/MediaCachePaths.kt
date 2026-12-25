package com.smartshopdisplay.smart_shop_display.storage

import java.io.File
import java.nio.file.Files

/**
 * Creates the documented app-private cache layout. The root is normally Context.filesDir.
 * No absolute path or File handle is returned to callers.
 */
class MediaCachePaths(private val appPrivateRoot: File) {
    fun ensureOwnerLayout(ownerNamespace: String) {
        validateOwnerNamespace(ownerNamespace)
        val root = appPrivateRoot.absoluteFile
        ensureDirectory(root, root)
        val mediaCache = child(root, "media-cache", root)
        val version = child(mediaCache, "v1", root)
        val owners = child(version, "owners", root)
        val owner = child(owners, ownerNamespace, root)
        listOf("blobs", "staging", "quarantine", "tmp").forEach {
            child(owner, it, root)
        }
    }

    private fun validateOwnerNamespace(value: String) {
        if (value.isBlank() || value == "." || value == "..") {
            throw MediaStorageException(MediaStorageException.Reason.INVALID_OWNER_NAMESPACE)
        }
        if (!OWNER_NAMESPACE.matches(value)) {
            throw MediaStorageException(MediaStorageException.Reason.PATH_TRAVERSAL)
        }
    }

    private fun child(parent: File, name: String, root: File): File {
        if (name.isEmpty() || name == "." || name == ".." ||
            name.contains('/') || name.contains('\\')
        ) {
            throw MediaStorageException(MediaStorageException.Reason.PATH_TRAVERSAL)
        }
        return File(parent, name).also { ensureDirectory(it, root) }
    }

    private fun ensureDirectory(directory: File, root: File) {
        if (directory.exists() && Files.isSymbolicLink(directory.toPath())) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }
        if (!directory.exists() && !directory.mkdir() && !directory.isDirectory) {
            throw MediaStorageException(MediaStorageException.Reason.DIRECTORY_CREATION_FAILED)
        }
        if (!directory.isDirectory || Files.isSymbolicLink(directory.toPath())) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }
        val canonicalRoot = root.canonicalFile
        val canonicalDirectory = directory.canonicalFile
        val rootPrefix = canonicalRoot.path.trimEnd(File.separatorChar) + File.separator
        if (canonicalDirectory != canonicalRoot &&
            !canonicalDirectory.path.startsWith(rootPrefix)
        ) {
            throw MediaStorageException(MediaStorageException.Reason.SYMLINK_NOT_ALLOWED)
        }
    }

    private companion object {
        val OWNER_NAMESPACE = Regex("[A-Za-z0-9_-]{1,64}")
    }
}
