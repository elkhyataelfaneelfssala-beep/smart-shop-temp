"""Executable tests for the mobile media-cache SQLite schema."""

from pathlib import Path
import sqlite3
import tempfile
import unittest


SCHEMA_PATH = (
    Path(__file__).resolve().parents[1]
    / "docs"
    / "contracts"
    / "mobile-media-cache-v1.sql"
)
EXPECTED_TABLES = {
    "schema_meta",
    "cache_owners",
    "media_blobs",
    "media_assets",
    "media_write_sessions",
    "playlists",
    "playlist_items",
}
VALID_SHA256 = "a" * 64
NOW = "2026-12-25T00:00:00Z"


class SQLiteMediaCacheSchemaTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        database_path = Path(self.temp_dir.name) / "schema-test.sqlite3"
        self.connection = sqlite3.connect(database_path)
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.executescript(SCHEMA_PATH.read_text(encoding="utf-8"))

    def tearDown(self):
        self.connection.close()
        self.temp_dir.cleanup()

    def insert_owner(self, owner_id="owner-1"):
        self.connection.execute(
            "INSERT INTO cache_owners(owner_id, created_at) VALUES (?, ?)",
            (owner_id, NOW),
        )

    def insert_playlist(self, playlist_id, revision, state="ACTIVE"):
        self.connection.execute(
            """
            INSERT INTO playlists(
                owner_id, screen_id, playlist_id, revision,
                manifest_sha256, state, generated_at, created_at, activated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                "owner-1",
                "screen-1",
                playlist_id,
                revision,
                VALID_SHA256,
                state,
                NOW,
                NOW,
                NOW if state == "ACTIVE" else None,
            ),
        )

    def test_schema_creates_all_seven_tables(self):
        rows = self.connection.execute(
            "SELECT name FROM sqlite_master "
            "WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
        ).fetchall()
        self.assertEqual({row[0] for row in rows}, EXPECTED_TABLES)

    def test_invalid_blob_path_is_rejected_by_check_constraint(self):
        self.insert_owner()
        with self.assertRaises(sqlite3.IntegrityError):
            self.connection.execute(
                """
                INSERT INTO media_blobs(
                    owner_id, sha256, relative_path, byte_size,
                    created_at, verified_at
                ) VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    "owner-1",
                    VALID_SHA256,
                    "../outside/payload.jpg",
                    10,
                    NOW,
                    NOW,
                ),
            )

    def test_missing_owner_is_rejected_by_foreign_key(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.connection.execute(
                """
                INSERT INTO media_blobs(
                    owner_id, sha256, relative_path, byte_size,
                    created_at, verified_at
                ) VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    "missing-owner",
                    VALID_SHA256,
                    "blobs/aa/payload.jpg",
                    10,
                    NOW,
                    NOW,
                ),
            )

    def test_second_active_playlist_for_same_screen_is_rejected(self):
        self.insert_owner()
        self.insert_playlist("playlist-1", 1)
        with self.assertRaises(sqlite3.IntegrityError):
            self.insert_playlist("playlist-2", 2)

        active_count = self.connection.execute(
            """
            SELECT COUNT(*) FROM playlists
            WHERE owner_id = ? AND screen_id = ? AND state = 'ACTIVE'
            """,
            ("owner-1", "screen-1"),
        ).fetchone()[0]
        self.assertEqual(active_count, 1)


if __name__ == "__main__":
    unittest.main()
