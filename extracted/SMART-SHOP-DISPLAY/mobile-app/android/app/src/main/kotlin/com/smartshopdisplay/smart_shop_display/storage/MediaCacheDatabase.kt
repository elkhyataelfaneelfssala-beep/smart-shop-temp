package com.smartshopdisplay.smart_shop_display.storage

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.database.sqlite.SQLiteOpenHelper
import java.io.File

/**
 * Opens the versioned local media-cache metadata database. Repository and domain operations are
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
        // Android's native SQLiteConnection initializes every newly opened
        // connection with BUSY_TIMEOUT_MS=2500. Keep this helper's configured
        // connection aligned with that platform-wide default; SQLiteOpenHelper
        // exposes no public hook to change the pool's native connection default.
        db.rawQuery("PRAGMA busy_timeout=$BUSY_TIMEOUT_MS", null).use { cursor ->
            check(cursor.moveToFirst()) { "PRAGMA busy_timeout returned no value" }
            check(cursor.getInt(0) == BUSY_TIMEOUT_MS) {
                "SQLite busy_timeout was not applied"
            }
        }
    }

    override fun onCreate(db: SQLiteDatabase) {
        val script = appContext.assets.open(SCHEMA_ASSET)
            .bufferedReader(Charsets.UTF_8).use { it.readText() }
        check(script.isNotBlank()) { "Bundled SQLite schema asset is empty: $SCHEMA_ASSET" }
        executeSqlScript(db, script)
        db.execSQL("PRAGMA user_version=$SCHEMA_VERSION")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion == 1 && newVersion == 2) {
            db.execSQL("DROP TRIGGER IF EXISTS trg_media_asset_state_transition")
            db.execSQL(MIGRATE_ASSET_ERROR_TRANSITION_V2)
            db.execSQL(
                "UPDATE schema_meta SET schema_value = '2' WHERE schema_key = ?",
                arrayOf(SCHEMA_META_KEY)
            )
            return
        }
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
        const val SCHEMA_VERSION = 2
        const val BUSY_TIMEOUT_MS = 2500
        const val SCHEMA_META_KEY = "mobile_media_cache_schema_version"
        private const val SCHEMA_ASSET = "mobile-media-cache-v1.sql"
        private const val MIGRATE_ASSET_ERROR_TRANSITION_V2 = """
            CREATE TRIGGER trg_media_asset_state_transition
            BEFORE UPDATE OF state ON media_assets
            FOR EACH ROW
            WHEN NEW.state <> OLD.state AND NOT (
                (OLD.state = 'STAGED' AND NEW.state IN ('DOWNLOADING','ERROR')) OR
                (OLD.state = 'DOWNLOADING' AND NEW.state IN ('VERIFIED','ERROR')) OR
                (OLD.state = 'VERIFIED' AND NEW.state IN ('ACTIVE','EXPIRED','ERROR')) OR
                (OLD.state = 'ACTIVE' AND NEW.state IN ('VERIFIED','EXPIRED','ERROR')) OR
                (OLD.state = 'EXPIRED' AND NEW.state = 'ERROR') OR
                (OLD.state = 'ERROR' AND NEW.state = 'STAGED')
            )
            BEGIN
                SELECT RAISE(ABORT, 'invalid media asset state transition');
            END
        """

        /**
         * Split a SQLite schema script without splitting trigger programs at
         * semicolons inside BEGIN...END. CASE...END expressions are nested
         * separately from the trigger's BEGIN...END block.
         */
        internal fun executeSqlScript(db: SQLiteDatabase, source: String) {
            val statements = splitSqlStatements(source)
            statements.forEachIndexed { index, statement ->
                try {
                    db.execSQL(statement)
                } catch (error: SQLiteException) {
                    val preview = statement.replace(Regex("\\s+"), " ").take(180)
                    throw SQLiteException(
                        "Failed to execute schema statement #${index + 1}: $preview; SQLite: ${error.message}",
                        error
                    )
                }
            }
        }

        /** Visible to tests so trigger-boundary handling is independently checked. */
        internal fun splitSqlStatements(source: String): List<String> {
            val statements = ArrayList<String>()
            val current = StringBuilder()
            var quote: Char? = null
            var lineComment = false
            var blockComment = false
            var i = 0

            while (i < source.length) {
                val ch = source[i]
                val next = source.getOrNull(i + 1)

                if (lineComment) {
                    if (ch == '\n') {
                        lineComment = false
                        current.append(ch)
                    }
                    i++
                    continue
                }
                if (blockComment) {
                    if (ch == '*' && next == '/') {
                        blockComment = false
                        i += 2
                    } else {
                        if (ch == '\n') current.append(ch)
                        i++
                    }
                    continue
                }

                if (quote != null) {
                    current.append(ch)
                    if (ch == quote) {
                        if (next == quote) {
                            current.append(next)
                            i += 2
                            continue
                        }
                        quote = null
                    }
                    i++
                    continue
                }

                if (ch == '-' && next == '-') {
                    lineComment = true
                    i += 2
                    continue
                }
                if (ch == '/' && next == '*') {
                    blockComment = true
                    i += 2
                    continue
                }
                if (ch == '\'' || ch == '"' || ch == '`') {
                    quote = ch
                    current.append(ch)
                    i++
                    continue
                }

                current.append(ch)
                if (ch == ';') {
                    val candidate = current.toString().trim()
                    if (candidate.isNotEmpty()) {
                        val isTrigger = Regex("^CREATE\\s+TRIGGER\\b", RegexOption.IGNORE_CASE)
                            .containsMatchIn(candidate)
                        if (!isTrigger || isTriggerComplete(candidate)) {
                            val normalized = candidate.uppercase()
                            if (!normalized.startsWith("PRAGMA") &&
                                !normalized.matches(Regex("BEGIN\\s*;", RegexOption.IGNORE_CASE)) &&
                                !normalized.matches(Regex("COMMIT\\s*;", RegexOption.IGNORE_CASE))) {
                                statements.add(candidate)
                            }
                            current.setLength(0)
                        }
                    }
                }
                i++
            }

            check(!blockComment) { "Unterminated block comment in SQLite schema" }
            check(quote == null) { "Unterminated quoted value in SQLite schema" }
            check(current.toString().isBlank()) { "Incomplete SQL schema statement" }
            return statements
        }

        /**
         * A trigger is complete only when its outer BEGIN block has closed.
         * CASE...END expressions are pushed/popped independently, so an END
         * belonging to CASE cannot terminate the trigger.
         */
        private fun isTriggerComplete(statement: String): Boolean {
            val tokens = sqlWordsOutsideQuotes(statement)
            val stack = ArrayList<String>()
            var sawTriggerBegin = false
            for (token in tokens) {
                when (token) {
                    "BEGIN" -> {
                        stack.add("BEGIN")
                        sawTriggerBegin = true
                    }
                    "CASE" -> stack.add("CASE")
                    "END" -> {
                        if (stack.isEmpty()) return false
                        stack.removeAt(stack.lastIndex)
                    }
                }
            }
            return sawTriggerBegin && stack.isEmpty()
        }

        /** Extract SQL keywords while ignoring quoted strings and SQL comments. */
        private fun sqlWordsOutsideQuotes(sql: String): List<String> {
            val words = ArrayList<String>()
            var quote: Char? = null
            var lineComment = false
            var blockComment = false
            var i = 0
            while (i < sql.length) {
                val ch = sql[i]
                val next = sql.getOrNull(i + 1)
                if (lineComment) {
                    if (ch == '\n') lineComment = false
                    i++
                    continue
                }
                if (blockComment) {
                    if (ch == '*' && next == '/') {
                        blockComment = false
                        i += 2
                    } else i++
                    continue
                }
                if (quote != null) {
                    if (ch == quote) {
                        if (next == quote) {
                            i += 2
                            continue
                        }
                        quote = null
                    }
                    i++
                    continue
                }
                if (ch == '-' && next == '-') {
                    lineComment = true
                    i += 2
                    continue
                }
                if (ch == '/' && next == '*') {
                    blockComment = true
                    i += 2
                    continue
                }
                if (ch == '\'' || ch == '"' || ch == '`') {
                    quote = ch
                    i++
                    continue
                }
                if (ch.isLetter() || ch == '_') {
                    val start = i
                    i++
                    while (i < sql.length && (sql[i].isLetterOrDigit() || sql[i] == '_')) i++
                    words.add(sql.substring(start, i).uppercase())
                    continue
                }
                i++
            }
            return words
        }
    }
}
