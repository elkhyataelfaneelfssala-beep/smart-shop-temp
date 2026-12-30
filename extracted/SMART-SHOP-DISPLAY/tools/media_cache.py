#!/usr/bin/env python3
"""Dependency-free reference model for verified media and offline playlist activation.

Not a production downloader, persistent database, Firebase integration, or filesystem transaction.
"""
from __future__ import annotations
from dataclasses import dataclass, field
from datetime import datetime
from enum import Enum
import hashlib
import re

ASSET_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$")
SHA256_RE = re.compile(r"^[a-fA-F0-9]{64}$")
MIME_EXTENSIONS = {
    "image/jpeg": {".jpg", ".jpeg"}, "image/png": {".png"},
    "image/webp": {".webp"}, "video/mp4": {".mp4"},
    "audio/mpeg": {".mp3"}, "audio/mp4": {".m4a"},
}
DEFAULT_MAX_BYTES = 100 * 1024 * 1024
DEFAULT_MAX_VIDEO_SECONDS = 55.0

class MediaError(ValueError):
    """Invalid metadata, payload, lifecycle transition, or cache operation."""

class MediaState(str, Enum):
    STAGED = "staged"
    DOWNLOADING = "downloading"
    VERIFIED = "verified"
    ACTIVE = "active"
    EXPIRED = "expired"
    ERROR = "error"

ALLOWED_TRANSITIONS = {
    MediaState.STAGED: {MediaState.DOWNLOADING, MediaState.ERROR},
    MediaState.DOWNLOADING: {MediaState.VERIFIED, MediaState.ERROR},
    MediaState.VERIFIED: {MediaState.ACTIVE, MediaState.EXPIRED, MediaState.ERROR},
    MediaState.ACTIVE: {MediaState.VERIFIED, MediaState.EXPIRED},
    MediaState.EXPIRED: set(),
    MediaState.ERROR: {MediaState.STAGED},
}

@dataclass(frozen=True)
class MediaAsset:
    asset_id: str
    owner_id: str
    mime_type: str
    extension: str
    size_bytes: int
    sha256: str
    width: int | None = None
    height: int | None = None
    duration_seconds: float | None = None
    expires_at: datetime | None = None

    def validate(self, *, max_bytes: int = DEFAULT_MAX_BYTES,
                 max_video_seconds: float = DEFAULT_MAX_VIDEO_SECONDS) -> None:
        if not isinstance(self.asset_id, str) or not ASSET_ID_RE.fullmatch(self.asset_id):
            raise MediaError("invalid asset id")
        if not isinstance(self.owner_id, str) or not self.owner_id.strip() or len(self.owner_id) > 128:
            raise MediaError("invalid owner_id")
        if self.mime_type not in MIME_EXTENSIONS:
            raise MediaError("unsupported MIME type")
        if not isinstance(self.extension, str) or self.extension.lower() not in MIME_EXTENSIONS[self.mime_type]:
            raise MediaError("file extension does not match MIME type")
        if isinstance(self.size_bytes, bool) or not isinstance(self.size_bytes, int) or not 1 <= self.size_bytes <= max_bytes:
            raise MediaError("asset size outside configured limit")
        if not isinstance(self.sha256, str) or not SHA256_RE.fullmatch(self.sha256):
            raise MediaError("invalid SHA-256 digest")
        for value, label in ((self.width, "width"), (self.height, "height")):
            if value is not None and (isinstance(value, bool) or not isinstance(value, int) or value <= 0):
                raise MediaError(f"{label} must be a positive integer")
        if (self.width is None) != (self.height is None):
            raise MediaError("width and height must be supplied together")
        if self.mime_type.startswith("video/"):
            if isinstance(self.duration_seconds, bool) or not isinstance(self.duration_seconds, (int, float)) or not 0 < self.duration_seconds <= max_video_seconds:
                raise MediaError("video duration missing or exceeds configured limit")
        elif self.duration_seconds is not None and (isinstance(self.duration_seconds, bool) or self.duration_seconds < 0):
            raise MediaError("duration_seconds must be non-negative")
        if self.expires_at is not None and (self.expires_at.tzinfo is None or self.expires_at.utcoffset() is None):
            raise MediaError("expires_at must be timezone-aware")

    def is_expired(self, now: datetime) -> bool:
        if now.tzinfo is None or now.utcoffset() is None:
            raise MediaError("now must be timezone-aware")
        return self.expires_at is not None and now >= self.expires_at

def _valid_signature(mime: str, data: bytes) -> bool:
    if mime == "image/jpeg": return data.startswith(b"\xff\xd8\xff") and data.endswith(b"\xff\xd9")
    if mime == "image/png": return data.startswith(b"\x89PNG\r\n\x1a\n")
    if mime == "image/webp": return len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP"
    if mime in {"video/mp4", "audio/mp4"}: return len(data) >= 12 and data[4:8] == b"ftyp"
    if mime == "audio/mpeg": return data.startswith(b"ID3") or (len(data) > 1 and data[0] == 0xff and data[1] & 0xe0 == 0xe0)
    return False

def verify_payload(asset: MediaAsset, payload: bytes, *, max_bytes: int = DEFAULT_MAX_BYTES) -> None:
    asset.validate(max_bytes=max_bytes)
    if not isinstance(payload, bytes): raise MediaError("payload must be bytes")
    if len(payload) != asset.size_bytes: raise MediaError("received size does not match metadata")
    if hashlib.sha256(payload).hexdigest().lower() != asset.sha256.lower(): raise MediaError("SHA-256 mismatch")
    if not _valid_signature(asset.mime_type, payload): raise MediaError("file signature does not match MIME type")

@dataclass(frozen=True)
class CacheManifest:
    shop_id: str
    screen_id: str
    playlist_id: str
    revision: int
    generated_at: datetime
    asset_ids: tuple[str, ...]

    def validate(self) -> None:
        for value in (self.shop_id, self.screen_id, self.playlist_id):
            if not isinstance(value, str) or not value.strip() or len(value) > 128:
                raise MediaError("manifest identity fields are required")
        if isinstance(self.revision, bool) or not isinstance(self.revision, int) or self.revision < 1:
            raise MediaError("revision must be a positive integer")
        if self.generated_at.tzinfo is None or self.generated_at.utcoffset() is None:
            raise MediaError("generated_at must be timezone-aware")
        if not isinstance(self.asset_ids, tuple) or len(set(self.asset_ids)) != len(self.asset_ids):
            raise MediaError("asset_ids must be a tuple of unique ids")
        if any(not isinstance(x, str) or not ASSET_ID_RE.fullmatch(x) for x in self.asset_ids):
            raise MediaError("manifest contains invalid asset id")

@dataclass
class _Cached:
    asset: MediaAsset
    payload: bytes
    state: MediaState
    last_used: int

@dataclass
class MediaCache:
    """In-memory reference cache with all-or-nothing active playlist switching."""
    quota_bytes: int
    assets: dict[str, _Cached] = field(default_factory=dict)
    active_revision: int | None = None
    active_asset_ids: tuple[str, ...] = ()
    active_playlist_id: str | None = None
    _clock: int = 0

    def __post_init__(self):
        if isinstance(self.quota_bytes, bool) or not isinstance(self.quota_bytes, int) or self.quota_bytes <= 0:
            raise MediaError("quota_bytes must be a positive integer")

    @property
    def used_bytes(self) -> int:
        return sum(len(x.payload) for x in self.assets.values())

    def _transition(self, asset_id: str, target: MediaState) -> None:
        if asset_id not in self.assets:
            raise MediaError(f"unknown asset: {asset_id}")
        current = self.assets[asset_id].state
        if target not in ALLOWED_TRANSITIONS[current]:
            raise MediaError(f"illegal media transition: {current.value} -> {target.value}")
        self.assets[asset_id].state = target

    def stage(self, asset: MediaAsset, payload: bytes) -> None:
        asset.validate()
        old = self.assets.get(asset.asset_id)
        if old and old.state == MediaState.ACTIVE:
            if old.asset.sha256 != asset.sha256 or old.payload != payload:
                raise MediaError("cannot replace an active asset in place")
            self.mark_used(asset.asset_id)
            return
        if old and old.state == MediaState.EXPIRED:
            raise MediaError("expired asset IDs cannot be reused")
        if old and old.state == MediaState.ERROR:
            self._transition(asset.asset_id, MediaState.STAGED)
        self._clock += 1
        staged = _Cached(asset, b"", MediaState.STAGED, self._clock)
        self.assets[asset.asset_id] = staged
        try:
            self._transition(asset.asset_id, MediaState.DOWNLOADING)
            verify_payload(asset, payload)
            staged.payload = payload
            self._transition(asset.asset_id, MediaState.VERIFIED)
            self._enforce_quota(protect={asset.asset_id, *self.active_asset_ids})
        except Exception:
            if old is None:
                self.assets.pop(asset.asset_id, None)
            else:
                self.assets[asset.asset_id] = old
            raise

    def activate(self, manifest: CacheManifest, *, now: datetime) -> None:
        manifest.validate()
        if now.tzinfo is None or now.utcoffset() is None: raise MediaError("now must be timezone-aware")
        if manifest.revision <= (self.active_revision or 0): raise MediaError("playlist revision must increase")
        missing = [x for x in manifest.asset_ids if x not in self.assets]
        if missing: raise MediaError(f"missing assets: {', '.join(missing)}")
        for asset_id in manifest.asset_ids:
            item = self.assets[asset_id]
            if item.state not in {MediaState.VERIFIED, MediaState.ACTIVE}: raise MediaError(f"asset is not verified: {asset_id}")
            if item.asset.is_expired(now): raise MediaError(f"asset is expired: {asset_id}")
            verify_payload(item.asset, item.payload)
        # All checks pass before this active pointer/state swap.
        new_ids = tuple(manifest.asset_ids)
        for asset_id in set(self.active_asset_ids) - set(new_ids):
            if asset_id in self.assets:
                self._transition(asset_id, MediaState.VERIFIED)
        for asset_id in new_ids:
            if self.assets[asset_id].state == MediaState.VERIFIED:
                self._transition(asset_id, MediaState.ACTIVE)
            self._clock += 1
            self.assets[asset_id].last_used = self._clock
        self.active_asset_ids = new_ids
        self.active_revision = manifest.revision
        self.active_playlist_id = manifest.playlist_id

    def mark_used(self, asset_id: str) -> None:
        if asset_id not in self.assets: raise MediaError("asset is not cached")
        self._clock += 1
        self.assets[asset_id].last_used = self._clock

    def expire(self, *, now: datetime) -> list[str]:
        if now.tzinfo is None or now.utcoffset() is None:
            raise MediaError("now must be timezone-aware")
        expired = [key for key, item in self.assets.items()
                   if item.asset.is_expired(now) and item.state != MediaState.EXPIRED]
        if set(expired).intersection(self.active_asset_ids):
            for key in self.active_asset_ids:
                if key in self.assets and self.assets[key].state == MediaState.ACTIVE:
                    target = MediaState.EXPIRED if key in expired else MediaState.VERIFIED
                    self._transition(key, target)
            self.active_asset_ids = ()
            self.active_revision = None
            self.active_playlist_id = None
        for key in expired:
            if key in self.assets and self.assets[key].state != MediaState.EXPIRED:
                self._transition(key, MediaState.EXPIRED)
        return expired

    def cleanup(self, *, now: datetime) -> list[str]:
        # Preserve assets that were active when cleanup began, even if expiry
        # invalidates their playlist during this pass. Never delete ACTIVE state.
        protected_active = {
            key for key, item in self.assets.items()
            if item.state == MediaState.ACTIVE or key in self.active_asset_ids
        }
        self.expire(now=now)
        removed = []
        for key, item in list(self.assets.items()):
            if (item.state == MediaState.EXPIRED
                    and key not in self.active_asset_ids
                    and key not in protected_active):
                del self.assets[key]
                removed.append(key)
        self._enforce_quota(protect=protected_active | set(self.active_asset_ids))
        return removed

    def _enforce_quota(self, *, protect: set[str]) -> None:
        if self.used_bytes <= self.quota_bytes:
            return
        candidates = sorted(
            (0 if item.state == MediaState.EXPIRED else 1, item.last_used, key, len(item.payload))
            for key, item in self.assets.items()
            if key not in protect and item.state != MediaState.ACTIVE
        )
        projected = self.used_bytes
        selected = []
        for _, _, key, size in candidates:
            if projected <= self.quota_bytes:
                break
            selected.append(key)
            projected -= size
        if projected > self.quota_bytes:
            raise MediaError("cache quota exceeded; active assets are protected")
        for key in selected:
            del self.assets[key]
