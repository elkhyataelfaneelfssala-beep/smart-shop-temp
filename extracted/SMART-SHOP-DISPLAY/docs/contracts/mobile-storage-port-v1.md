# Mobile Storage Port v1 — Flutter / Android / iOS

Status: Phase 5.1 design proposal. Documentation only; no Flutter or native platform code is implemented.

## Purpose

Define one platform-neutral storage boundary for the future Flutter mobile application while keeping filesystem behavior native to Android and iOS. The same Dart-facing contract must be used on both platforms. Native adapters own directory resolution, safe file operations, and platform-specific lifecycle behavior.

This port concerns local media bytes and their file handles. It does not replace the media manifest/lifecycle contract in `media-cache-v1.md`, the persistent reference adapter in `persistent-cache-v1.md`, or the future metadata database design.

## Architecture decision

- Flutter feature/domain code depends on a single `MediaStoragePort` abstraction.
- A platform adapter implements the port on each operating system:
  - Android: Kotlin implementation behind a Flutter platform channel.
  - iOS: Swift implementation behind the same Flutter platform-channel contract.
- The recommended bridge is a versioned Flutter MethodChannel for commands and EventChannel only if later progress reporting is required. Do not expose raw platform paths to Dart.
- Both adapters implement identical validation, state, ownership, and error semantics. Platform-specific path resolution remains inside the adapter.
- The Python cache is a reference model only; it is not reused as a mobile runtime component.

A platform-channel boundary is preferred over FFI for this scope: the work is filesystem and OS lifecycle integration, not a shared native computation engine. No channel names, Dart classes, Kotlin classes, or Swift classes are implemented in this phase.

## Logical interface

The future Dart contract should expose the following logical operations. Names are normative concepts; concrete Dart signatures are deferred until implementation is approved.

| Operation | Input | Result / guarantee |
|---|---|---|
| `resolveStorageInfo` | none | Capability/version information and available quota estimates; never disclose absolute paths. |
| `beginWrite` | owner scope, asset ID, expected size/hash, MIME, extension | Opaque write-session handle and staging status. Reject invalid metadata before writing. |
| `appendChunk` | write-session handle, bytes | Accepted byte count; enforce the configured maximum while streaming. |
| `verifyWrite` | write-session handle | Actual size, SHA-256 and signature/MIME checks; a verified but not yet active asset handle. |
| `commitAsset` | verified handle | Final opaque asset handle after atomic placement and durable metadata handoff. |
| `openAsset` | owner scope, asset ID or opaque handle | Read-only stream/file descriptor abstraction; only committed, verified assets are readable. |
| `getAssetInfo` | owner scope, asset ID | Non-sensitive metadata and lifecycle state. |
| `deleteInactiveAsset` | owner scope, asset ID | Deletes only if not referenced by the active playlist or another protected reference. |
| `listRecoveryCandidates` | owner scope | Reports incomplete writes, missing payloads and orphan candidates for the recovery coordinator; does not silently activate anything. |
| `removeStaging` | write-session handle | Idempotently removes an abandoned, non-committed staging entry. |

Playlist activation, revision ordering, and the authoritative active-playlist pointer remain owned by the cache/repository layer and its transactional metadata store. The storage port must provide the atomic file-placement primitive needed by that layer, but must not independently decide which playlist is active.

## Common data and semantics

- Every operation is scoped by an authenticated, authorized owner/shop namespace. Never accept a raw owner ID as proof of authorization.
- Asset identity is the tuple `(owner scope, asset_id)`; content hashes must not enable cross-tenant visibility or deletion.
- Handles are opaque, process-independent identifiers where persistence is needed. They are not absolute paths and must not be accepted across owner scopes.
- Metadata validation follows `media-cache-v1.md`: supported MIME/extension pairs, maximum 100 MiB, video duration no greater than 55 seconds, SHA-256 and actual-byte verification.
- Writes are staged and invisible to playback until verification and commit both succeed.
- A failed or interrupted write is never returned by `openAsset`.
- Commit is idempotent for the same owner, asset identity, and verified content; conflicting content for an existing immutable asset identity is rejected rather than overwritten.
- Deletion is reference-aware and fail-closed. Active playlist assets are never deleted by cleanup or quota enforcement.
- Errors are normalized across platforms: `INVALID_ARGUMENT`, `UNAUTHORIZED_SCOPE`, `NOT_FOUND`, `ALREADY_EXISTS_CONFLICT`, `QUOTA_EXCEEDED`, `INTEGRITY_FAILURE`, `IO_FAILURE`, `INTERRUPTED`, `UNSUPPORTED`, and `INTERNAL`. Native error text may be logged locally but must not leak filesystem paths or secrets to the UI.
- The port must distinguish a recoverable interruption from an integrity failure. Integrity failures quarantine/remove the unusable staged payload and never mark it verified.

## Concurrency and durability

- Serialize mutations for the same owner/asset identity; unrelated assets may proceed concurrently within a bounded transfer limit.
- Use unique staging names and exclusive file creation. Never let two writers share a temporary file.
- Final payload placement must be atomic on the same filesystem. Flush file contents before rename; where supported, flush the containing directory after rename.
- Metadata commit and playlist activation require a transaction in the repository layer. A file rename alone does not make an asset active.
- If the process stops between payload placement and metadata commit, recovery treats the payload as an orphan candidate, not as active media.
- If metadata references a missing or corrupt payload, recovery invalidates the affected playlist fail-closed and reports the inconsistency.

## Platform adapter responsibilities

### Android

- Resolve the app-private internal files directory at runtime; do not hard-code a package path.
- Use internal app storage for durable media. Do not use shared/external storage or request broad storage permissions for this cache.
- Use Android/Kotlin file APIs for exclusive temporary creation, streaming digest calculation, fsync where available, and same-volume atomic move.
- Respect process death and device reboot: all committed media must be discoverable from durable metadata and the resolved app-private root.
- Background transfer scheduling and Android TV player storage are separate concerns and are not implemented by this mobile port.

### iOS

- Resolve the app's Application Support directory at runtime and create the cache root beneath it.
- Keep committed media in app-private storage. Mark re-downloadable media as excluded from device backup where supported; do not put the authoritative media library in the purgeable Caches directory.
- Use Foundation file coordination/atomic replacement as appropriate and flush completed writes before reporting commit.
- Respect iOS background execution limits: the storage port itself does not promise that a transfer continues after suspension or termination.
- File-protection class, keychain integration, and background transfer policy require a later security/platform decision; this contract does not claim encryption-at-rest.

## Versioning and compatibility

The bridge must include a protocol version. Unknown major versions fail with `UNSUPPORTED`; additive optional fields may be introduced only without changing existing semantics. Both platform adapters must pass the same contract test vectors before the Flutter layer can rely on them.

## Explicit exclusions

Phase 5.1 does not implement Flutter/Dart code, MethodChannel handlers, Kotlin/Swift code, SQLite schema, Firebase synchronization, media downloading, playlist activation, encryption/key management, background transfer, or UI. These are later implementation decisions and phases.
