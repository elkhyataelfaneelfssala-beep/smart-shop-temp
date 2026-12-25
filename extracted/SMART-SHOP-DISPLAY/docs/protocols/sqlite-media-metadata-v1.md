# SQLite Media Metadata Schema v1

Status: Phase 5.3 design artifact. The SQL schema is a proposed baseline for future mobile adapters; it is not yet wired into Flutter, Android, or iOS.

## Files

- `contracts/mobile-media-cache-v1.sql`: executable SQLite DDL for metadata.
- This document: table purposes, relationships, indexes, lifecycle, security and transaction rules.

## Design boundaries

SQLite stores metadata and references only. Image/video/audio bytes remain in the app-private filesystem layout defined by `protocols/mobile-media-files-v1.md`. This schema does not store media BLOBs.

All rows are scoped by an opaque `owner_id` namespace. The authenticated application layer must derive and authorize that scope; a caller-supplied owner ID is never authorization. The same digest under different owners is treated as separate storage.

Timestamps are ISO-8601 UTC strings with explicit `Z`; comparisons in triggers assume normalized UTC formatting. Adapters must normalize timestamps before insertion. Asset expiry is a content policy boundary, not extended by offline operation.

## Tables

| Table | Purpose | Primary relationship |
|---|---|---|
| `schema_meta` | Installed schema version and future migration markers | Key/value |
| `cache_owners` | Local owner namespaces | Parent of all owner-scoped records |
| `media_blobs` | Physical content-addressed payload metadata and relative path | One row per owner + SHA-256 |
| `media_assets` | Logical asset identity, MIME, dimensions, expiry and lifecycle state | References one blob within same owner |
| `media_write_sessions` | Durable staging/write-session and interrupted-write recovery metadata | Belongs to one owner |
| `playlists` | Screen playlist revision, manifest digest and lifecycle | One owner/screen/revision |
| `playlist_items` | Ordered asset membership and required/optional flag | Joins playlist to same-owner assets |

### Relationships

- `cache_owners 1—N media_blobs`, `media_assets`, `media_write_sessions`, and `playlists`.
- `media_blobs 1—N media_assets` within the same owner namespace; this permits safe intra-owner deduplication.
- `playlists 1—N playlist_items`.
- `media_assets 1—N playlist_items`.
- Composite foreign keys include `owner_id` so a playlist cannot reference another owner's asset and a media asset cannot reference another owner's blob.
- A partial unique index permits at most one `ACTIVE` playlist for each owner/screen pair.

## Media lifecycle

Allowed state transitions are enforced by a trigger:

- `STAGED → DOWNLOADING | ERROR`
- `DOWNLOADING → VERIFIED | ERROR`
- `VERIFIED → ACTIVE | EXPIRED | ERROR`
- `ACTIVE → VERIFIED | EXPIRED`
- `ERROR → STAGED` only for an explicit retry
- `EXPIRED` is terminal

The repository must create/verify the corresponding blob before inserting the logical asset row. A trigger checks that the blob exists and that byte sizes match. The SQL checks metadata bounds and MIME/extension pairings; cryptographic hashing, media signature/container parsing, and actual file I/O remain responsibilities of the storage adapter.

## Playlist lifecycle and activation

Playlist states:

- `DRAFT → READY | INVALID`
- `READY → ACTIVE | INVALID`
- `ACTIVE → RETIRED | INVALID`

Composition is mutable only while `DRAFT`. Once ready, build a new revision instead of editing its items. Before activation, a trigger rejects an empty playlist and rejects any required item whose asset is not `VERIFIED`/`ACTIVE` or whose expiry is at/before the activation timestamp.

Recommended activation transaction (one SQLite write transaction):

1. `BEGIN IMMEDIATE`.
2. Confirm the candidate playlist is `READY`, all required assets are present and valid, and every referenced payload passes filesystem integrity checks.
3. Move the previous active playlist for that screen to `RETIRED`.
4. Set candidate `activated_at` and transition it to `ACTIVE`.
5. Reconcile asset states: assets referenced by any active playlist become `ACTIVE`; assets no longer referenced by an active playlist return to `VERIFIED` unless expired.
6. Commit. Any error rolls the transaction back, leaving the previous active revision intact.

The partial unique index guarantees one active playlist per screen. Retiring the old revision before activating the new one is required to satisfy that index within the transaction. The file-system placement of the new payloads must have completed before this transaction begins.

## Indexes

- `idx_media_assets_state_lru(owner_id, state, last_accessed_at)`: quota/LRU candidate selection.
- `idx_media_assets_expiry(owner_id, expires_at)`: expiry sweeps; partial for non-null expiry.
- `idx_media_assets_sha(owner_id, sha256)`: resolve blob references.
- `idx_write_sessions_state(owner_id, state, updated_at)`: recover stale or interrupted writes.
- `idx_playlists_screen_state(owner_id, screen_id, state, revision DESC)`: screen's current and prior revisions.
- `idx_playlist_items_asset(owner_id, asset_id)`: reference checks before cleanup.
- `uq_one_active_playlist_per_screen(owner_id, screen_id) WHERE state='ACTIVE'`: at most one active playlist per screen.

Primary keys and unique constraints also create supporting indexes.

## Protection constraints

- Foreign keys must be enabled on every connection (`PRAGMA foreign_keys=ON`); SQLite does not guarantee this is enabled by default.
- Owner scope is part of every relevant key and foreign key. Never query, update, or delete without owner scope.
- Filesystem paths are relative, app-generated, and checked against absolute paths, traversal segments, and backslashes. Resolve beneath the native app-private root and independently reject symlink escapes in platform code.
- No raw email, phone, shop display name, or user-supplied filename belongs in `owner_id` or `relative_path`.
- The database does not authorize access by itself. The app must authenticate the current owner before any repository operation.
- Media bytes are immutable by digest. Do not overwrite a content-addressed blob; conflicting logical asset identity must be rejected.
- Assets referenced by READY or ACTIVE playlists cannot be deleted. The cleanup service must retire/invalidate a playlist or create a replacement before reclaiming protected assets.
- Active playlist content is immutable. Construct and verify a new revision, then switch it transactionally.
- SQL CHECK constraints and triggers are defense-in-depth, not a substitute for filesystem path validation, digest verification, OS sandboxing, encryption/key management, or tenant authorization.

## Quota and cleanup procedure

1. Select expired inactive assets first, then least-recently-used inactive assets using the state/LRU index.
2. Exclude every asset referenced by a READY or ACTIVE playlist and every asset involved in an in-progress activation.
3. Plan the full deletion set before unlinking files.
4. In a transaction, delete eligible logical asset rows and remove blob rows only when no logical asset references them.
5. After metadata commit, unlink only the exact app-private relative paths returned by the committed deletion plan. If unlink fails, record/reconcile an orphan for a later idempotent pass; never delete an active payload to satisfy quota.
6. If quota cannot be met safely, reject the incoming write with a quota error and preserve the last known-good playlist.

The SQL trigger prevents deleting protected assets, but it does not implement the full quota planner or filesystem unlink protocol.

## Migration and compatibility notes

- Schema version is recorded as `1` in `schema_meta`.
- Apply this DDL to a new database only. Existing databases need explicit numbered migrations with backup/rollback planning; do not rerun altered DDL as an implicit migration.
- The schema uses partial indexes and triggers and targets SQLite 3.24 or later. The mobile adapters must verify the actual SQLite runtime on supported OS versions before implementation.
- Use WAL mode and a bounded busy timeout as connection configuration decisions in the adapter, not as assumptions about this schema file. Each connection must enable foreign keys.
- Android adapter baseline: `busy_timeout = 2500 ms`. AOSP's native `SQLiteConnection` initializes each newly opened SQLite connection with `sqlite3_busy_timeout(db, 2500)`; `SQLiteOpenHelper` has no public API to replace that connection-pool default globally. Do not promise 5000 ms across pooled connections. The adapter may explicitly verify/apply 2500 ms on its configured connection, and tests must assert exactly 2500.
- This is a baseline design. Before production use, add migration tests, corruption recovery tests, concurrency tests, and platform-specific filesystem/SQLite integration tests.

## Out of scope for Phase 5.3

No Flutter/Dart, Kotlin, Swift, Firebase sync, media downloader, playback UI, encryption-at-rest, background transfer, or production deployment code is included.
