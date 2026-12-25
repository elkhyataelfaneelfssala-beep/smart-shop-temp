#!/usr/bin/env python3
import hashlib
import unittest
from datetime import datetime, timedelta, timezone
from media_cache import CacheManifest, MediaAsset, MediaCache, MediaError, MediaState, verify_payload

NOW = datetime(2026, 12, 25, 12, tzinfo=timezone.utc)
DATA = b"\xff\xd8\xffdemo\xff\xd9"

def asset(key, data=DATA, expires=None):
    return MediaAsset(key, "shop-1", "image/jpeg", ".jpg", len(data),
                      hashlib.sha256(data).hexdigest(), 640, 480, expires_at=expires)

def manifest(revision, ids):
    return CacheManifest("shop-1", "screen-1", "playlist-1", revision, NOW, tuple(ids))

class MediaCacheTests(unittest.TestCase):
    def test_valid_signature_hash_and_size(self):
        verify_payload(asset("img-1"), DATA)

    def test_reject_extension_mime_mismatch(self):
        with self.assertRaises(MediaError):
            MediaAsset("img", "shop", "image/jpeg", ".png", 8, "0"*64).validate()

    def test_reject_fake_extension_payload(self):
        raw = b"not image"
        a = MediaAsset("img", "shop", "image/jpeg", ".jpg", len(raw), hashlib.sha256(raw).hexdigest())
        with self.assertRaises(MediaError): verify_payload(a, raw)

    def test_reject_hash_mismatch(self):
        a = MediaAsset("img", "shop", "image/jpeg", ".jpg", len(DATA), "0"*64)
        with self.assertRaises(MediaError): verify_payload(a, DATA)

    def test_reject_size_limit(self):
        with self.assertRaises(MediaError): asset("img").validate(max_bytes=1)

    def test_video_duration_limit(self):
        raw = b"\0\0\0\x18ftypisom"
        a = MediaAsset("vid", "shop", "video/mp4", ".mp4", len(raw), hashlib.sha256(raw).hexdigest(), duration_seconds=56)
        with self.assertRaises(MediaError): a.validate()

    def test_manifest_rejects_duplicate_ids(self):
        with self.assertRaises(MediaError): manifest(1, ["a", "a"]).validate()

    def test_incomplete_playlist_preserves_previous_active_revision(self):
        c = MediaCache(1000); c.stage(asset("old"), DATA); c.activate(manifest(1, ["old"]), now=NOW)
        with self.assertRaises(MediaError): c.activate(manifest(2, ["old", "missing"]), now=NOW)
        self.assertEqual(c.active_revision, 1)
        self.assertEqual(c.active_asset_ids, ("old",))
        self.assertEqual(c.assets["old"].state, MediaState.ACTIVE)

    def test_verified_new_playlist_switches_atomically(self):
        c = MediaCache(1000); c.stage(asset("old"), DATA); c.activate(manifest(1, ["old"]), now=NOW)
        c.stage(asset("new"), DATA); c.activate(manifest(2, ["new"]), now=NOW)
        self.assertEqual(c.active_revision, 2)
        self.assertEqual(c.active_asset_ids, ("new",))
        self.assertEqual(c.assets["old"].state, MediaState.VERIFIED)

    def test_expired_asset_cannot_be_activated(self):
        c = MediaCache(1000); c.stage(asset("old", expires=NOW-timedelta(seconds=1)), DATA)
        with self.assertRaises(MediaError): c.activate(manifest(1, ["old"]), now=NOW)

    def test_cleanup_removes_expired_inactive_asset(self):
        c = MediaCache(1000); c.stage(asset("old", expires=NOW-timedelta(seconds=1)), DATA)
        self.assertEqual(c.cleanup(now=NOW), ["old"])
        self.assertNotIn("old", c.assets)

    def test_cleanup_never_removes_active_asset(self):
        c = MediaCache(1000); c.stage(asset("live", expires=NOW-timedelta(seconds=1)), DATA)
        c.assets["live"].state = MediaState.ACTIVE; c.active_asset_ids = ("live",)
        self.assertEqual(c.cleanup(now=NOW), [])
        self.assertIn("live", c.assets)

    def test_quota_never_evicts_active_and_rolls_back_new_stage(self):
        c = MediaCache(10); c.stage(asset("live"), DATA); c.activate(manifest(1, ["live"]), now=NOW)
        with self.assertRaises(MediaError): c.stage(asset("other"), DATA)
        self.assertIn("live", c.assets); self.assertNotIn("other", c.assets)
        self.assertEqual(c.assets["live"].state, MediaState.ACTIVE)

    def test_reject_non_increasing_revision(self):
        c = MediaCache(1000); c.stage(asset("one"), DATA); c.activate(manifest(2, ["one"]), now=NOW)
        with self.assertRaises(MediaError): c.activate(manifest(2, ["one"]), now=NOW)

if __name__ == "__main__":
    unittest.main(verbosity=2)
