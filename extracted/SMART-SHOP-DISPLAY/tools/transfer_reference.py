#!/usr/bin/env python3
"""Small dependency-free reference validator for staged local media transfers.
Not a network server and not production security/authentication code.
"""
from __future__ import annotations
import hashlib
import re
from pathlib import Path

ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$")
ALLOWED_MIME = {"image/jpeg", "image/png", "image/webp", "video/mp4"}

class TransferError(ValueError):
    pass

def validate_asset(asset: dict, *, max_bytes: int = 100 * 1024 * 1024) -> None:
    required = {"id", "mimeType", "sizeBytes", "sha256"}
    if not isinstance(asset, dict) or not required.issubset(asset):
        raise TransferError("asset is missing required fields")
    asset_id = asset["id"]
    if not isinstance(asset_id, str) or not ID_RE.fullmatch(asset_id):
        raise TransferError("invalid asset id")
    if asset["mimeType"] not in ALLOWED_MIME:
        raise TransferError("unsupported MIME type")
    size = asset["sizeBytes"]
    if isinstance(size, bool) or not isinstance(size, int) or not 0 <= size <= max_bytes:
        raise TransferError("asset size outside configured limit")
    digest = asset["sha256"]
    if not isinstance(digest, str) or not re.fullmatch(r"[a-fA-F0-9]{64}", digest):
        raise TransferError("invalid SHA-256 digest")

def verify_bytes(asset: dict, payload: bytes, *, max_bytes: int = 100 * 1024 * 1024) -> None:
    validate_asset(asset, max_bytes=max_bytes)
    if len(payload) != asset["sizeBytes"]:
        raise TransferError("received size does not match manifest")
    actual = hashlib.sha256(payload).hexdigest()
    if actual.lower() != asset["sha256"].lower():
        raise TransferError("SHA-256 mismatch")

def safe_staging_path(root: Path, asset_id: str) -> Path:
    if not isinstance(asset_id, str) or not ID_RE.fullmatch(asset_id):
        raise TransferError("invalid asset id")
    root = root.resolve()
    candidate = (root / f"{asset_id}.part").resolve()
    if candidate.parent != root:
        raise TransferError("path escapes staging directory")
    return candidate
