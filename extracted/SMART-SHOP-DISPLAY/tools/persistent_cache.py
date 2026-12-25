#!/usr/bin/env python3
"""SQLite + filesystem persistent reference adapter for SMART SHOP DISPLAY v2.2."""
from __future__ import annotations

from dataclasses import asdict
from datetime import datetime, timezone
import hashlib
import os
from pathlib import Path
import re
import shutil
import sqlite3
import tempfile

from media_cache import MediaAsset, MediaError, MediaState, verify_payload, CacheManifest

OWNER_RE = re.compile(r"^[A-Za-z0-9_-]{1,128}$")


class PersistentCache:
    """Owner-scoped persistent media cache; reference implementation, not production SDK."""

    def __init__(self, root: str | Path, quota_bytes: int = 500 * 1024 * 1024):
        if isinstance(quota_bytes, bool) or not isinstance(quota_bytes, int) or quota_bytes < 1:
            raise MediaError("quota_bytes must be positive")
        self.root = Path(root)
        self.blobs = self.root / "blobs"
        self.tmp = self.root / "tmp"
        self.blobs.mkdir(parents=True, exist_ok=True)
        self.tmp.mkdir(parents=True, exist_ok=True)
        self.db_path = self.root / "cache.sqlite3"
        self.quota_bytes = quota_bytes
        self.db = sqlite3.connect(self.db_path)
        self.db.row_factory = sqlite3.Row
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.execute("PRAGMA foreign_keys=ON")
        self.db.executescript("""
        CREATE TABLE IF NOT EXISTS assets (
          owner_id TEXT NOT NULL, asset_id TEXT NOT NULL, mime_type TEXT NOT NULL,
          extension TEXT NOT NULL, size_bytes INTEGER NOT NULL, sha256 TEXT NOT NULL,
          width INTEGER, height INTEGER, duration_seconds REAL, expires_at TEXT,
          state TEXT NOT NULL, blob_path TEXT NOT NULL, last_used INTEGER NOT NULL,
          PRIMARY KEY(owner_id, asset_id)
        );
        CREATE TABLE IF NOT EXISTS playlists (
          owner_id TEXT NOT NULL, screen_id TEXT NOT NULL, playlist_id TEXT NOT NULL,
          revision INTEGER NOT NULL, generated_at TEXT NOT NULL, asset_ids TEXT NOT NULL,
          PRIMARY KEY(owner_id, screen_id)
        );
        """)
        self.db.commit()
        self._clock = 0

    def close(self):
        self.db.close()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()

    @staticmethod
    def _owner(owner_id):
        if not isinstance(owner_id, str) or not OWNER_RE.fullmatch(owner_id):
            raise MediaError("invalid owner_id for filesystem namespace")
        return owner_id

    def _row_asset(self, row):
        expires = datetime.fromisoformat(row["expires_at"]) if row["expires_at"] else None
        return MediaAsset(row["asset_id"], row["owner_id"], row["mime_type"],
                          row["extension"], row["size_bytes"], row["sha256"],
                          row["width"], row["height"], row["duration_seconds"], expires)

    def _path(self, owner, digest, extension):
        return self.blobs / owner / digest[:2] / (digest.lower() + extension.lower())

    @property
    def used_bytes(self):
        row = self.db.execute("SELECT COALESCE(SUM(size_bytes),0) n FROM assets").fetchone()
        return int(row["n"])

    def put(self, asset: MediaAsset, payload: bytes):
        owner = self._owner(asset.owner_id)
        verify_payload(asset, payload)
        prior = self.db.execute("SELECT * FROM assets WHERE owner_id=? AND asset_id=?",
                                (owner, asset.asset_id)).fetchone()
        if prior and prior["state"] == MediaState.ACTIVE.value:
            if prior["sha256"] != asset.sha256 or prior["size_bytes"] != len(payload):
                raise MediaError("cannot replace active asset")
            self._touch(owner, asset.asset_id)
            return
        if prior and prior["state"] == MediaState.EXPIRED.value:
            raise MediaError("expired asset IDs cannot be reused")

        target = self._path(owner, asset.sha256, asset.extension)
        target.parent.mkdir(parents=True, exist_ok=True)
        created = not target.exists()
        temp_name = None
        try:
            if created:
                fd, temp_name = tempfile.mkstemp(prefix="stage-", dir=self.tmp)
                with os.fdopen(fd, "wb") as stream:
                    stream.write(payload)
                    stream.flush()
                    os.fsync(stream.fileno())
                verify_payload(asset, Path(temp_name).read_bytes())
                os.replace(temp_name, target)
                temp_name = None

            self._clock += 1
            expires = asset.expires_at.isoformat() if asset.expires_at else None
            with self.db:
                self.db.execute("""INSERT OR REPLACE INTO assets
                  (owner_id,asset_id,mime_type,extension,size_bytes,sha256,width,height,
                   duration_seconds,expires_at,state,blob_path,last_used)
                  VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                  (owner, asset.asset_id, asset.mime_type, asset.extension, asset.size_bytes,
                   asset.sha256.lower(), asset.width, asset.height, asset.duration_seconds,
                   expires, MediaState.VERIFIED.value, str(target), self._clock))
                # Never evict the incoming asset to satisfy its own put().
                self._quota_incoming_asset_id = asset.asset_id
                try:
                    self._enforce_quota(owner)
                finally:
                    del self._quota_incoming_asset_id
            self._finish_unlinks()
        except Exception:
            if created and target.exists():
                refs = self.db.execute("SELECT COUNT(*) n FROM assets WHERE blob_path=?",
                                       (str(target),)).fetchone()["n"]
                if not refs:
                    target.unlink(missing_ok=True)
            raise
        finally:
            if temp_name:
                Path(temp_name).unlink(missing_ok=True)

    def _touch(self, owner, asset_id):
        self._clock += 1
        self.db.execute("UPDATE assets SET last_used=? WHERE owner_id=? AND asset_id=?",
                        (self._clock, owner, asset_id))
        self.db.commit()

    def get(self, owner_id: str, asset_id: str) -> bytes:
        owner = self._owner(owner_id)
        row = self.db.execute("SELECT * FROM assets WHERE owner_id=? AND asset_id=?",
                              (owner, asset_id)).fetchone()
        if row is None or row["state"] in (MediaState.ERROR.value, MediaState.EXPIRED.value):
            raise MediaError("asset unavailable")
        path = Path(row["blob_path"])
        if not path.is_file():
            raise MediaError("cached payload is missing; run recovery")
        payload = path.read_bytes()
        verify_payload(self._row_asset(row), payload)
        self._touch(owner, asset_id)
        return payload

    def delete(self, owner_id: str, asset_id: str):
        owner = self._owner(owner_id)
        row = self.db.execute("SELECT * FROM assets WHERE owner_id=? AND asset_id=?",
                              (owner, asset_id)).fetchone()
        if row is None:
            return False
        if row["state"] == MediaState.ACTIVE.value:
            raise MediaError("cannot delete active asset")
        path = row["blob_path"]
        with self.db:
            self.db.execute("DELETE FROM assets WHERE owner_id=? AND asset_id=?", (owner, asset_id))
        refs = self.db.execute("SELECT COUNT(*) n FROM assets WHERE blob_path=?", (path,)).fetchone()["n"]
        if not refs:
            Path(path).unlink(missing_ok=True)
        return True

    def _enforce_quota(self, owner):
        total = self.used_bytes
        if total <= self.quota_bytes:
            return
        active = {r["asset_id"] for r in self.db.execute(
            "SELECT asset_id FROM assets WHERE state=?", (MediaState.ACTIVE.value,))}
        rows = self.db.execute("""SELECT * FROM assets
            WHERE state<>? AND NOT (owner_id=? AND asset_id=?)
            ORDER BY CASE WHEN state=? THEN 0 ELSE 1 END, last_used ASC""",
            (MediaState.ACTIVE.value, owner, self._quota_incoming_asset_id,
             MediaState.EXPIRED.value)).fetchall()
        selected = []
        for row in rows:
            if total <= self.quota_bytes:
                break
            if row["asset_id"] in active:
                continue
            selected.append(row)
            total -= row["size_bytes"]
        if total > self.quota_bytes:
            raise MediaError("cache quota exceeded; active assets are protected")
        paths = [r["blob_path"] for r in selected]
        for row in selected:
            self.db.execute("DELETE FROM assets WHERE owner_id=? AND asset_id=?",
                            (row["owner_id"], row["asset_id"]))
        # Caller transaction commits metadata; payloads are removed only afterwards.
        self._pending_unlinks = getattr(self, "_pending_unlinks", []) + paths

    def _finish_unlinks(self):
        paths, self._pending_unlinks = getattr(self, "_pending_unlinks", []), []
        for raw in paths:
            refs = self.db.execute("SELECT COUNT(*) n FROM assets WHERE blob_path=?", (raw,)).fetchone()["n"]
            if not refs:
                Path(raw).unlink(missing_ok=True)

    def activate_playlist(self, manifest: CacheManifest, *, now: datetime | None = None):
        manifest.validate()
        owner = self._owner(manifest.shop_id)
        now = now or datetime.now(timezone.utc)
        if now.tzinfo is None or now.utcoffset() is None:
            raise MediaError("now must be timezone-aware")
        rows = []
        for asset_id in manifest.asset_ids:
            row = self.db.execute("SELECT * FROM assets WHERE owner_id=? AND asset_id=?",
                                  (owner, asset_id)).fetchone()
            if row is None or row["state"] not in (MediaState.VERIFIED.value, MediaState.ACTIVE.value):
                raise MediaError(f"asset is not verified: {asset_id}")
            asset = self._row_asset(row)
            if asset.is_expired(now):
                raise MediaError(f"asset expired: {asset_id}")
            verify_payload(asset, Path(row["blob_path"]).read_bytes())
            rows.append(row)
        prior = self.db.execute("SELECT * FROM playlists WHERE owner_id=? AND screen_id=?",
                                (owner, manifest.screen_id)).fetchone()
        if prior and manifest.revision <= prior["revision"]:
            raise MediaError("playlist revision must increase")
        with self.db:
            self.db.execute("UPDATE assets SET state=? WHERE owner_id=? AND state=?",
                            (MediaState.VERIFIED.value, owner, MediaState.ACTIVE.value))
            for row in rows:
                self.db.execute("UPDATE assets SET state=? WHERE owner_id=? AND asset_id=?",
                                (MediaState.ACTIVE.value, owner, row["asset_id"]))
            self.db.execute("""INSERT OR REPLACE INTO playlists
              (owner_id,screen_id,playlist_id,revision,generated_at,asset_ids)
              VALUES (?,?,?,?,?,?)""",
              (owner, manifest.screen_id, manifest.playlist_id, manifest.revision,
               manifest.generated_at.isoformat(), "\n".join(manifest.asset_ids)))
        return True

    def recover(self):
        """Verify all records, invalidate broken active playlists, and remove orphans/temp files."""
        broken = []
        rows = self.db.execute("SELECT * FROM assets").fetchall()
        for row in rows:
            try:
                payload = Path(row["blob_path"]).read_bytes()
                verify_payload(self._row_asset(row), payload)
            except (OSError, MediaError):
                broken.append((row["owner_id"], row["asset_id"], row["blob_path"]))
        with self.db:
            for owner, asset_id, _ in broken:
                self.db.execute("UPDATE assets SET state=? WHERE owner_id=? AND asset_id=?",
                                (MediaState.ERROR.value, owner, asset_id))
                self.db.execute("DELETE FROM playlists WHERE owner_id=? AND asset_ids LIKE ?",
                                (owner, "%" + asset_id + "%"))
        referenced = {Path(r["blob_path"]).resolve() for r in self.db.execute("SELECT blob_path FROM assets")}
        for path in self.blobs.rglob("*"):
            if path.is_file() and path.resolve() not in referenced:
                path.unlink(missing_ok=True)
        for path in self.tmp.iterdir():
            if path.is_file():
                path.unlink(missing_ok=True)
        return [asset_id for _, asset_id, _ in broken]
