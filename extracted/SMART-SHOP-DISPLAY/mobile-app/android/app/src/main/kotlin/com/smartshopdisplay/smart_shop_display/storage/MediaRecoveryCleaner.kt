package com.smartshopdisplay.smart_shop_display.storage

import android.database.sqlite.SQLiteDatabase
import java.io.File

/**
 * Internal, isolated Recovery cleanup for staging remnants only.
 *
 * This class is not connected to a MethodChannel or application startup. It never
 * inspects, opens, lists, or deletes published blobs or registered media assets.
 */
internal class MediaRecoveryCleaner(
    private val database: MediaCacheDatabase,
    private val appPrivateRoot: File,
    private val deleteStagingFile: (File) -> Boolean = { it.delete() },
) {
    data class Failure(
        val ownerId: String,
        val writeSessionId: String,
        val relativePath: String,
        val reason: String,
    )

    data class Report(
        val incompleteStagingFilesDeleted: Int,
        val incompleteSessionRowsDeleted: Int,
        val committedStagingFilesDeleted: Int,
        val incompleteSessionRowsRetained: Int,
        val failures: List<Failure>,
    ) {
        val failedCount: Int get() = failures.size
        val isClean: Boolean get() = failures.isEmpty() && incompleteSessionRowsRetained == 0
    }

    private data class Session(
        val ownerId: String,
        val sessionId: String,
        val state: String,
        val stagingRelativePath: String,
    )

    /** Safe to repeat: absent staging files are treated as already cleaned. */
    fun clean(): Report {
        val sessions = readCleanupCandidates(database.readableDatabase)
        var incompleteFilesDeleted = 0
        var incompleteRowsDeleted = 0
        var committedFilesDeleted = 0
        var incompleteRowsRetained = 0
        val failures = mutableListOf<Failure>()

        sessions.forEach { session ->
            val file = try {
                resolveStagingFile(session)
            } catch (error: Exception) {
                failures += failure(session, error.message ?: "Invalid staging path")
                if (session.state in INCOMPLETE_STATES) incompleteRowsRetained++
                return@forEach
            }

            if (file.exists()) {
                if (!file.isFile) {
                    failures += failure(session, "Staging entry is not a regular file")
                    if (session.state in INCOMPLETE_STATES) incompleteRowsRetained++
                    return@forEach
                }
                val deleted = try {
                    deleteStagingFile(file)
                } catch (error: Exception) {
                    failures += failure(session, error.message ?: "Staging file deletion failed")
                    false
                }
                // Verify the postcondition, not just the callback's return value.
                // A failed deletion must retain the incomplete session row.
                if (file.exists()) {
                    if (failures.none {
                            it.ownerId == session.ownerId &&
                                it.writeSessionId == session.sessionId
                        }) {
                        val reason = if (deleted) {
                            "Staging file still exists after deletion"
                        } else {
                            "Staging file deletion returned false"
                        }
                        failures += failure(session, reason)
                    }
                    if (session.state in INCOMPLETE_STATES) incompleteRowsRetained++
                    return@forEach
                }
                if (session.state == COMMITTED) committedFilesDeleted++
                else incompleteFilesDeleted++
            }

            if (session.state in INCOMPLETE_STATES) {
                try {
                    val removed = deleteIncompleteSessionRow(
                        database.writableDatabase, session.ownerId, session.sessionId
                    )
                    if (removed == 1) incompleteRowsDeleted++
                } catch (error: Exception) {
                    failures += failure(
                        session,
                        error.message ?: "Incomplete session row deletion failed",
                    )
                    incompleteRowsRetained++
                }
            }
        }

        return Report(
            incompleteStagingFilesDeleted = incompleteFilesDeleted,
            incompleteSessionRowsDeleted = incompleteRowsDeleted,
            committedStagingFilesDeleted = committedFilesDeleted,
            incompleteSessionRowsRetained = incompleteRowsRetained,
            failures = failures.toList(),
        )
    }

    private fun readCleanupCandidates(db: SQLiteDatabase): List<Session> =
        db.rawQuery(
            """SELECT owner_id, write_session_id, state, staging_relative_path
               FROM media_write_sessions
               WHERE state IN ('OPEN','VERIFYING','ABORTED','FAILED','COMMITTED')
               ORDER BY owner_id, write_session_id""",
            null,
        ).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(
                        Session(
                            ownerId = cursor.getString(0),
                            sessionId = cursor.getString(1),
                            state = cursor.getString(2),
                            stagingRelativePath = cursor.getString(3),
                        )
                    )
                }
            }
        }

    private fun resolveStagingFile(session: Session): File {
        require(session.ownerId.matches(OWNER_PATTERN)) { "Invalid owner namespace" }
        require(session.sessionId.isNotBlank() &&
            session.sessionId.length <= 200 &&
            !session.sessionId.contains('/') &&
            !session.sessionId.contains('\\')) { "Invalid write-session identifier" }

        val expectedRelative =
            "media-cache/v1/owners/${session.ownerId}/staging/${session.sessionId}.part"
        require(session.stagingRelativePath == expectedRelative) {
            "Session path is not its owner-scoped staging file"
        }

        val root = appPrivateRoot.canonicalFile
        val stagingDirectory = File(
            root,
            "media-cache/v1/owners/${session.ownerId}/staging"
        ).canonicalFile
        val target = File(root, session.stagingRelativePath).canonicalFile
        require(stagingDirectory.path.startsWith(root.path.trimEnd(File.separatorChar) + File.separator)) {
            "Staging directory escapes the private root"
        }
        require(target.parentFile == stagingDirectory) {
            "Staging file escapes its owner staging directory"
        }
        return target
    }

    private fun deleteIncompleteSessionRow(
        db: SQLiteDatabase,
        ownerId: String,
        sessionId: String,
    ): Int {
        db.beginTransaction()
        return try {
            val removed = db.delete(
                "media_write_sessions",
                "owner_id = ? AND write_session_id = ? AND state IN ('OPEN','VERIFYING','ABORTED','FAILED')",
                arrayOf(ownerId, sessionId),
            )
            db.setTransactionSuccessful()
            removed
        } finally {
            db.endTransaction()
        }
    }

    private fun failure(session: Session, reason: String) = Failure(
        ownerId = session.ownerId,
        writeSessionId = session.sessionId,
        relativePath = session.stagingRelativePath,
        reason = reason,
    )

    private companion object {
        const val COMMITTED = "COMMITTED"
        val INCOMPLETE_STATES = setOf("OPEN", "VERIFYING", "ABORTED", "FAILED")
        val OWNER_PATTERN = Regex("^[A-Za-z0-9_-]{1,64}$")
    }
}
