# Persistent Cache Adapter v1

Status: reference design and Python implementation; not a production platform adapter.

## Goals
Persist media metadata and payloads across process/device restarts, isolate records by shop owner, verify content on recovery, and preserve the last known-good active playlist.

## Layout
- SQLite database: cache.sqlite3 (WAL mode).
- Content-addressed payloads: blobs/<owner-key>/<sha-prefix>/<sha256><extension>.
- Temporary writes: tmp/ on the same filesystem as the blob directory.
- Store owner ID, asset ID, MIME type, extension, byte length, SHA-256, lifecycle state, last-access time, expiry, and playlist references.

## Write protocol
1. Validate owner-scoped metadata and media signature/size using the media-cache core.
2. Write bytes to a unique temporary file; flush and fsync.
3. Verify byte length, digest, and signature.
4. Atomically rename into the content-addressed location.
5. Commit metadata in a SQLite transaction. On failure, roll back metadata and remove only newly-created unreferenced payloads.
6. Never replace or delete an active asset.

## Quota and cleanup
Evict inactive assets only: expired first, then least-recently-used. Plan the full eviction set before deleting anything; if quota cannot be met without touching active content, fail without partial eviction. Delete a payload only after its metadata transaction commits and no record references it. Remove stale temporary files and unreferenced orphan blobs during recovery.

## Playlist activation and recovery
Persist playlist identity, monotonically increasing revision, and asset IDs transactionally. Activate only after every required payload exists and passes integrity checks. After restart, re-hash and re-check all referenced active payloads. If any required active asset is missing or corrupt, invalidate the playlist pointer (fail closed) and mark the affected asset unusable; do not silently display a partial playlist.

## Isolation and operational limits
Every lookup, mutation, and playlist operation is scoped by owner/shop ID. Content hashes deduplicate bytes only within the permitted ownership boundary. Use app-private storage and restrictive filesystem permissions on device. Production implementations must additionally address encryption-at-rest, secure key management, platform lifecycle/background scheduling, signed server-time freshness, robust media parsing and malware scanning, and native SQLite/filesystem behavior.

This document describes a Python reference adapter, not Flutter Room/SQLite integration, Android/iOS background downloads, Firebase synchronization, or a production security certification.
