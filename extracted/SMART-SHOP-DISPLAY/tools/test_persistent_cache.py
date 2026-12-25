#!/usr/bin/env python3
"""Unit tests for the persistent SQLite/filesystem cache reference adapter."""
import hashlib
from datetime import datetime, timezone
from pathlib import Path
import tempfile
import unittest

from media_cache import CacheManifest, MediaAsset, MediaError, MediaState
from persistent_cache import PersistentCache

NOW = datetime(2026, 12, 25, 12, tzinfo=timezone.utc)
DATA = b"\xff\xd8\xffpersistent-demo\xff\xd9"

def make_asset(asset_id="photo", owner="shop-1", data=DATA):
    return MediaAsset(asset_id, owner, "image/jpeg", ".jpg", len(data),
                      hashlib.sha256(data).hexdigest(), 640, 480)

def make_manifest(revision, ids, shop="shop-1", screen="screen-1"):
    return CacheManifest(shop, screen, "playlist-" + str(revision), revision, NOW, tuple(ids))

class PersistentCacheTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.cache = PersistentCache(self.root, quota_bytes=1024)

    def tearDown(self):
        self.cache.close()
        self.tmp.cleanup()

    def test_put_get_round_trip(self):
        self.cache.put(make_asset(), DATA)
        self.assertEqual(self.cache.get("shop-1", "photo"), DATA)

    def test_database_and_payload_survive_restart(self):
        self.cache.put(make_asset(), DATA)
        self.cache.close()
        reopened = PersistentCache(self.root, quota_bytes=1024)
        try:
            self.assertEqual(reopened.get("shop-1", "photo"), DATA)
        finally:
            reopened.close()
        self.cache = PersistentCache(self.root, quota_bytes=1024)

    def test_tenant_scoping_prevents_cross_owner_read(self):
        self.cache.put(make_asset(owner="shop-1"), DATA)
        with self.assertRaises(MediaError):
            self.cache.get("shop-2", "photo")

    def test_invalid_owner_rejected_for_path_safety(self):
        bad = make_asset(owner="../escape")
        with self.assertRaises(MediaError):
            self.cache.put(bad, DATA)

    def test_corrupt_payload_marked_error_during_recovery(self):
        self.cache.put(make_asset(), DATA)
        row = self.cache.db.execute("SELECT blob_path FROM assets").fetchone()
        Path(row["blob_path"]).write_bytes(b"corrupt")
        self.assertEqual(self.cache.recover(), ["photo"])
        row = self.cache.db.execute("SELECT state FROM assets WHERE asset_id='photo'").fetchone()
        self.assertEqual(row["state"], MediaState.ERROR.value)

    def test_missing_payload_marked_error(self):
        self.cache.put(make_asset(), DATA)
        row = self.cache.db.execute("SELECT blob_path FROM assets").fetchone()
        Path(row["blob_path"]).unlink()
        self.assertEqual(self.cache.recover(), ["photo"])

    def test_orphan_blobs_and_stale_temp_files_removed(self):
        orphan = self.root / "blobs" / "shop-1" / "ff" / "orphan.jpg"
        orphan.parent.mkdir(parents=True); orphan.write_bytes(b"orphan")
        stale = self.root / "tmp" / "stale.tmp"; stale.write_bytes(b"stale")
        self.cache.recover()
        self.assertFalse(orphan.exists())
        self.assertFalse(stale.exists())

    def test_active_asset_cannot_be_deleted_or_replaced(self):
        self.cache.put(make_asset(), DATA)
        self.cache.activate_playlist(make_manifest(1, ["photo"]), now=NOW)
        with self.assertRaises(MediaError):
            self.cache.delete("shop-1", "photo")
        changed = b"\xff\xd8\xffdifferent-payload\xff\xd9"
        with self.assertRaises(MediaError):
            self.cache.put(make_asset(data=changed), changed)

    def test_playlist_persists_across_restart(self):
        self.cache.put(make_asset(), DATA)
        self.cache.activate_playlist(make_manifest(1, ["photo"]), now=NOW)
        self.cache.close()
        reopened = PersistentCache(self.root)
        try:
            row = reopened.db.execute("SELECT * FROM playlists WHERE owner_id='shop-1'").fetchone()
            self.assertEqual(row["revision"], 1)
            self.assertEqual(row["asset_ids"], "photo")
            state = reopened.db.execute("SELECT state FROM assets WHERE asset_id='photo'").fetchone()
            self.assertEqual(state["state"], MediaState.ACTIVE.value)
        finally:
            reopened.close()
        self.cache = PersistentCache(self.root)

    def test_corrupt_active_asset_invalidates_playlist_on_recovery(self):
        self.cache.put(make_asset(), DATA)
        self.cache.activate_playlist(make_manifest(1, ["photo"]), now=NOW)
        row = self.cache.db.execute("SELECT blob_path FROM assets").fetchone()
        Path(row["blob_path"]).write_bytes(b"broken")
        self.cache.recover()
        self.assertIsNone(self.cache.db.execute("SELECT * FROM playlists").fetchone())

    def test_incomplete_playlist_does_not_replace_existing(self):
        self.cache.put(make_asset(), DATA)
        self.cache.activate_playlist(make_manifest(1, ["photo"]), now=NOW)
        with self.assertRaises(MediaError):
            self.cache.activate_playlist(make_manifest(2, ["photo", "missing"]), now=NOW)
        row = self.cache.db.execute("SELECT revision FROM playlists").fetchone()
        self.assertEqual(row["revision"], 1)

    def test_revision_must_increase(self):
        self.cache.put(make_asset(), DATA)
        self.cache.activate_playlist(make_manifest(1, ["photo"]), now=NOW)
        with self.assertRaises(MediaError):
            self.cache.activate_playlist(make_manifest(1, ["photo"]), now=NOW)

    def test_payload_is_content_addressed(self):
        self.cache.put(make_asset("first"), DATA)
        self.cache.put(make_asset("second"), DATA)
        rows = self.cache.db.execute("SELECT blob_path FROM assets").fetchall()
        self.assertEqual(rows[0]["blob_path"], rows[1]["blob_path"])

    def test_quota_failure_rolls_back_new_metadata(self):
        small = PersistentCache(self.root / "small", quota_bytes=8)
        try:
            data = b"\xff\xd8\xff123456789\xff\xd9"
            with self.assertRaises(MediaError):
                small.put(make_asset("too-big", data=data), data)
            count = small.db.execute("SELECT COUNT(*) n FROM assets").fetchone()["n"]
            self.assertEqual(count, 0)
        finally:
            small.close()

    def test_lru_evicts_oldest_inactive_asset(self):
        cache = PersistentCache(self.root / "lru", quota_bytes=25)
        try:
            data1 = b"\xff\xd8\xff123456789\xff\xd9"
            data2 = b"\xff\xd8\xffabcdefghi\xff\xd9"
            cache.put(make_asset("old", data=data1), data1)
            cache.put(make_asset("new", data=data2), data2)
            cache._touch("shop-1", "new")
            large = b"\xff\xd8\xffABCDEFGHIJKLMN\xff\xd9"
            cache.put(make_asset("incoming", data=large), large)
            ids = {r["asset_id"] for r in cache.db.execute("SELECT asset_id FROM assets")}
            self.assertNotIn("old", ids)
            self.assertIn("incoming", ids)
        finally:
            cache.close()

    def test_active_asset_is_protected_from_quota_eviction(self):
        cache = PersistentCache(self.root / "protected", quota_bytes=35)
        try:
            cache.put(make_asset("live"), DATA)
            cache.activate_playlist(make_manifest(1, ["live"]), now=NOW)
            larger = b"\xff\xd8\xff" + b"x" * 30 + b"\xff\xd9"
            with self.assertRaises(MediaError):
                cache.put(make_asset("incoming", data=larger), larger)
            row = cache.db.execute("SELECT state FROM assets WHERE asset_id='live'").fetchone()
            self.assertEqual(row["state"], MediaState.ACTIVE.value)
        finally:
            cache.close()

if __name__ == "__main__":
    unittest.main(verbosity=2)
