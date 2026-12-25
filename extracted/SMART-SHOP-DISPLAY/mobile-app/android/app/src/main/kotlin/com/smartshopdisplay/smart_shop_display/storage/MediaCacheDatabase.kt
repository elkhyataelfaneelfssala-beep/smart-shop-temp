package com.smartshopdisplay.smart_shop_display.storage

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import java.io.File

/**
 * Opens only the v1 metadata database. Repository and domain operations are
 * intentionally deferred to later Phase 6.3 work.
 */
class MediaCacheDatabase(context: Context) : SQLiteOpenHelper(
    context.applicationContext,
    File(context.applicationContext.filesDir, DATABASE_NAME).absolutePath,
    null,
    SCHEMA_VERSION
) {
    private val appContext = context.applicationContext

    init {
        setWriteAheadLoggingEnabled(true)
    }

    override fun onConfigure(db: SQLiteDatabase) {
        super.onConfigure(db)
        db.setForeignKeyConstraintsEnabled(true)
        db.execSQL("PRAGMA busy_timeout=$BUSY_TIMEOUT_MS")
    }

    override fun onCreate(db: SQLiteDatabase) {
        val script = appContext.assets.open(SCHEMA_ASSET)
            .bufferedReader(Charsets.UTF_8).use { it.readText() }
        executeSqlScript(db, script)
        db.execSQL("PRAGMA user_version=$SCHEMA_VERSION")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        // No database has been published. Future schema changes require explicit
        // numbered migrations; never replay edited v1 DDL over existing data.
        throw IllegalStateException("No migration path from schema $oldVersion to $newVersion")
    }

    override fun onOpen(db: SQLiteDatabase) {
        super.onOpen(db)
        val pragmaVersion = db.rawQuery("PRAGMA user_version", null).use { c ->
            check(c.moveToFirst())
            c.getInt(0)
        }
        check(pragmaVersion == SCHEMA_VERSION) {
            "Unsupported or inconsistent SQLite user_version: $pragmaVersion"
        }
        val metaVersion = db.rawQuery(
            "SELECT schema_value FROM schema_meta WHERE schema_key = ?",
            arrayOf(SCHEMA_META_KEY)
        ).use { c ->
            check(c.moveToFirst()) { "Missing schema version metadata" }
            c.getString(0).toIntOrNull() ?: error("Invalid schema version metadata")
        }
        check(metaVersion == SCHEMA_VERSION) {
            "Unsupported or inconsistent schema metadata version: $metaVersion"
        }
    }

    companion object {
        const val DATABASE_NAME = "cache.sqlite3"
        const val SCHEMA_VERSION = 1
        const val BUSY_TIMEOUT_MS = 5000
        const val SCHEMA_META_KEY = "mobile_media_cache_schema_version"
        private const val SCHEMA_ASSET = "mobile-media-cache-v1.sql"

        /**
         * Executes the SQL contract while preserving trigger bodies containing
         * internal semicolons. Comments and transaction wrappers are omitted.
         */
        internal fun executeSqlScript(db: SQLiteDatabase, source: String) {
            val clean = source.replace(Regex("(?m)^\\s*--.*$"), "")
            val statements = ArrayList<String>()
            val current = StringBuilder()
            var quote: Char? = null
            var trigger = false
            var i = 0
            while (i < clean.length) {
                val ch = clean[i]
                if (quote != null) {
                    current.append(ch)
                    if (ch == quote) {
                        if (i + 1 < clean.length && clean[i + 1] == quote) {
                            current.append(clean[++i])
                        } else quote = null
                    }
                } else {
                    if (ch == '\'' || ch == '"') {
                        quote = ch
                        current.append(ch)
                    } else if (ch == ';') {
                        current.append(ch)
                        val statement = current.toString().trim()
                        if (statement.isNotEmpty()) {
                            if (statement.startsWith("CREATE TRIGGER", ignoreCase = true)) {
                                trigger = true
                            }
                            val completeTrigger = if (trigger) {
                                val tokens = Regex("\\bBEGIN\\b|\\bCASE\\b|\\bEND\\b", RegexOption.IGNORE_CASE)
                                    .findAll(statement).map { it.value.uppercase() }.toList()
                                tokens.count { it == "BEGIN" || it == "CASE" } ==
                                    tokens.count { it == "END" }
                            } else true
                            if (completeTrigger) {
                                val upper = statement.uppercase()
                                if (!upper.startsWith("PRAGMA") &&
                                    !upper.matches(Regex("BEGIN\\s*;", RegexOption.IGNORE_CASE)) &&
                                    !upper.matches(Regex("COMMIT\\s*;", RegexOption.IGNORE_CASE))) {
                                    statements.add(statement)
                                }
                                current.setLength(0)
                                trigger = false
                            }
                        }
                    } else current.append(ch)
                }
                i++
            }
            check(current.toString().isBlank()) { "Incomplete SQL schema statement" }
            statements.forEach { db.execSQL(it) }
        }
    }
}
