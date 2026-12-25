package com.smartshopdisplay.smart_shop_display.storage

import android.content.Context
import android.database.sqlite.SQLiteConstraintException
import android.database.sqlite.SQLiteDatabase
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MediaCacheDatabaseTest {
    private fun cleanDatabase(context: Context): File {
        val file = File(context.filesDir, MediaCacheDatabase.DATABASE_NAME)
        file.delete()
        File(file.path + "-wal").delete()
        File(file.path + "-shm").delete()
        return file
    }

    @Test fun createsSevenTablesIndexesAndTriggersAndConfiguresConnection() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val file = cleanDatabase(context)
        val helper = MediaCacheDatabase(context)
        helper.writableDatabase.use { db ->
            val tables = db.rawQuery(
                "SELECT name FROM sqlite_master WHERE type='table' AND name != 'android_metadata' AND name NOT LIKE 'sqlite_%' ORDER BY name", null
            ).use { c -> buildSet { while (c.moveToNext()) add(c.getString(0)) } }
            assertEquals(setOf("schema_meta", "cache_owners", "media_blobs", "media_assets",
                "media_write_sessions", "playlists", "playlist_items"), tables)
            val indexes = db.rawQuery("SELECT name FROM sqlite_master WHERE type='index'", null)
                .use { c -> buildSet { while (c.moveToNext()) add(c.getString(0)) } }
            listOf("idx_media_assets_state_lru", "idx_media_assets_expiry", "idx_media_assets_sha",
                "idx_write_sessions_state", "idx_playlists_screen_state", "idx_playlist_items_asset",
                "uq_one_active_playlist_per_screen").forEach { assertTrue(it, indexes.contains(it)) }
            val triggers = db.rawQuery("SELECT name FROM sqlite_master WHERE type='trigger'", null)
                .use { c -> buildSet { while (c.moveToNext()) add(c.getString(0)) } }
            assertEquals(9, triggers.size)
            assertTrue(db.isWriteAheadLoggingEnabled)
            assertEquals("wal", db.rawQuery("PRAGMA journal_mode", null)
                .use { assertTrue(it.moveToFirst()); it.getString(0).lowercase() })
            assertEquals(1, db.rawQuery("PRAGMA foreign_keys", null)
                .use { assertTrue(it.moveToFirst()); it.getInt(0) })
            assertEquals(2500, db.rawQuery("PRAGMA busy_timeout", null)
                .use { assertTrue(it.moveToFirst()); it.getInt(0) })
            assertEquals(1, db.rawQuery("PRAGMA user_version", null).use { it.moveToFirst(); it.getInt(0) })
        }
        assertEquals("cache.sqlite3", file.name)
        helper.close()
    }

    @Test fun foreignKeysRejectOrphanBlob() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        cleanDatabase(context)
        val helper = MediaCacheDatabase(context)
        helper.writableDatabase.use { db ->
            assertThrows(SQLiteConstraintException::class.java) {
                db.execSQL(
                    "INSERT INTO media_blobs(owner_id,sha256,relative_path,byte_size,created_at,verified_at) VALUES(?,?,?,?,?,?)",
                    arrayOf<Any?>("missing-owner", "a".repeat(64), "blobs/a", 1,
                        "2026-01-01T00:00:00Z", "2026-01-01T00:00:00Z")
                )
            }
        }
        helper.close()
    }

    @Test fun legacyConstraintRejectsWebmAndV1ContractAcceptsItWithDotlessExtension() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        cleanDatabase(context)
        val helper = MediaCacheDatabase(context)
        helper.writableDatabase.use { db ->
            db.execSQL("""CREATE TEMP TABLE legacy_asset_check(
                mime_type TEXT CHECK(mime_type IN ('image/jpeg','image/png','image/webp','video/mp4','audio/mpeg','audio/mp4')),
                extension TEXT CHECK(extension IN ('.jpg','.jpeg','.png','.webp','.mp4','.mp3','.m4a')))""")
            assertThrows(SQLiteConstraintException::class.java) {
                db.execSQL("INSERT INTO legacy_asset_check VALUES('video/webm','.webm')")
            }
            db.execSQL("INSERT INTO cache_owners(owner_id,created_at) VALUES('owner-a','2026-01-01T00:00:00Z')")
            db.execSQL(
                "INSERT INTO media_blobs(owner_id,sha256,relative_path,byte_size,created_at,verified_at) VALUES(?,?,?,?,?,?)",
                arrayOf<Any?>("owner-a", "b".repeat(64), "blobs/b", 10,
                    "2026-01-01T00:00:00Z", "2026-01-01T00:00:00Z")
            )
            db.execSQL("""INSERT INTO media_assets(owner_id,asset_id,sha256,mime_type,extension,byte_size,duration_ms,state,created_at)
                VALUES('owner-a','webm-1','bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb','video/webm','webm',10,55000,'VERIFIED','2026-01-01T00:00:00Z')""")
            assertEquals(1, db.rawQuery(
                "SELECT count(*) FROM media_assets WHERE owner_id='owner-a' AND mime_type='video/webm' AND extension='webm'", null
            ).use { it.moveToFirst(); it.getInt(0) })
            assertThrows(SQLiteConstraintException::class.java) {
                db.execSQL("""INSERT INTO media_assets(owner_id,asset_id,sha256,mime_type,extension,byte_size,duration_ms,state,created_at)
                    VALUES('owner-a','webm-too-long','bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb','video/webm','webm',10,55001,'VERIFIED','2026-01-01T00:00:00Z')""")
            }
        }
        helper.close()
    }

    @Test fun reopenPreservesDataAndNewerSchemaIsRejectedWithoutRewrite() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val file = cleanDatabase(context)
        var helper = MediaCacheDatabase(context)
        helper.writableDatabase.use { db ->
            db.execSQL("INSERT INTO cache_owners(owner_id,created_at) VALUES('persisted','2026-01-01T00:00:00Z')")
        }
        helper.close()
        helper = MediaCacheDatabase(context)
        helper.readableDatabase.use { db ->
            assertEquals(1, db.rawQuery(
                "SELECT count(*) FROM cache_owners WHERE owner_id='persisted'", null
            ).use { it.moveToFirst(); it.getInt(0) })
        }
        helper.close()

        val future = SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READWRITE)
        future.execSQL("UPDATE schema_meta SET schema_value='2' WHERE schema_key='mobile_media_cache_schema_version'")
        future.close()
        helper = MediaCacheDatabase(context)
        try {
            assertThrows(IllegalStateException::class.java) { helper.writableDatabase }
        } finally {
            helper.close()
        }
        val verify = SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY)
        verify.rawQuery("SELECT schema_value FROM schema_meta WHERE schema_key='mobile_media_cache_schema_version'", null).use {
            assertTrue(it.moveToFirst())
            assertEquals("2", it.getString(0))
        }
        verify.close()
    }
}
