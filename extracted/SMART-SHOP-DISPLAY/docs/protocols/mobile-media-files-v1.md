# Mobile Media Files and Local Paths v1

Status: Phase 5.2 design proposal. Documentation only; no directories or media files are created by this document.

## Goals

Define a predictable, private, recoverable on-device layout for media owned by a shop account. The layout must support offline playback, safe staging, content integrity, tenant isolation, and future Android/iOS implementations without exposing platform paths to Flutter.

## Storage root

Resolve the root through the operating system at runtime. Never construct it from a hard-coded absolute path, app package name, bundle identifier, or user-visible account name.

| Platform | Durable root | Notes |
|---|---|---|
| Android | App-private internal files directory, under a dedicated `media-cache/v1` child | Private to the app; no broad external-storage permission. Resolve with Android APIs. |
| iOS | App-private Application Support directory, under a dedicated `media-cache/v1` child | Durable app data; exclude re-downloadable media from device backup where supported. Do not use purgeable Caches as the authoritative media store. |

The actual absolute path is an adapter implementation detail. Flutter receives opaque handles and logical identifiers only.

## Directory layout

Logical layout (path separators shown as `/` on both platforms):

```text
<app-private-root>/
  media-cache/
    v1/
      owners/
        <owner-namespace>/
          blobs/
            <sha256-prefix>/
              <sha256>.<ext>
          staging/
            <write-session-id>.part
          quarantine/
            <write-session-id-or-asset-id>.<reason>
          tmp/
            <operation-id>.tmp
```

Rules:

- `owner-namespace` is an opaque, stable, non-user-facing namespace derived by the authenticated application layer. Do not place email addresses, phone numbers, raw user IDs, shop names, or branch names in filesystem paths.
- `sha256-prefix` is a short prefix (for example, the first two hexadecimal characters) used only to fan out large directories.
- `sha256` is the lowercase SHA-256 of the exact payload bytes. The extension is normalized from the validated MIME/extension pair, not trusted from an arbitrary filename.
- Asset identity and ownership are stored in metadata, not inferred from the filename. The same hash under different owner namespaces remains isolated.
- No user-supplied filename is used as a destination path. Preserve a display filename only as sanitized metadata if product requirements later need it.
- `staging`, `tmp`, and final `blobs` must be on the same filesystem/volume to support atomic final placement.
- `quarantine` is not readable by playback. It is temporary diagnostic isolation, not a permanent archive.

## File lifecycle

1. **Allocate:** validate owner scope, asset ID, MIME/extension pair, declared size and configured limits. Allocate a cryptographically unpredictable write-session ID and create a unique staging file exclusively.
2. **Stream:** write bounded chunks to the staging file; count actual bytes and abort immediately if the 100 MiB limit is exceeded. Never load an entire video into memory just to write it.
3. **Flush:** flush file buffers and request durable synchronization using platform-supported APIs.
4. **Verify:** compute SHA-256 from the completed file; compare actual byte count and digest to the manifest; validate file signature and MIME/extension pair. A production media parser must validate the actual image/video container and duration. The Python reference signature check is not sufficient for production.
5. **Place (Android Phase 6.1D):** derive the content-addressed destination under the same owner's `blobs/<sha256-prefix>/<sha256>.<ext>`. The Android adapter flushes and fsyncs the staging file, then verifies actual byte count, SHA-256, MIME/extension allowlist, and basic file signature with `MediaSha256Verifier`. It publishes with an atomic same-filesystem hard-link creation (`link(2)`), which is a no-replace operation: the final name becomes visible in one operation and an existing destination is never overwritten. It then fsyncs the destination directory where supported and unlinks the staging name. If the destination already exists, it is fully re-verified; an identical valid blob is reused, while a corrupt or different blob is a conflict and is never replaced. This implementation deliberately fails closed rather than copying across filesystems if atomic hard-link placement is unavailable.
6. **Register:** commit asset metadata and references transactionally in the metadata repository. The file is not visible to playback until registration succeeds.
7. **Activate:** the playlist repository performs its all-or-nothing activation only after every required asset is registered and verified. The previous active playlist remains protected until activation succeeds.
8. **Cleanup:** remove stale temporary files and unreferenced orphan blobs only after recovery has established that no committed metadata or active playlist references them.

## Atomicity and crash recovery

The filesystem and metadata database cannot be assumed to share one transaction. Use a recoverable two-resource protocol:

- A staged file with no committed metadata is never playable.
- A final blob with no metadata reference is an orphan candidate. Retain it until recovery/retention policy confirms it is safe to delete.
- A metadata row whose blob is absent or fails hash verification is corrupt; invalidate any playlist requiring it and fail closed.
- A crash during streaming leaves a `.part` file. On startup, classify it as incomplete and remove it after a conservative age/active-writer check.
- A crash after atomic move but before metadata commit leaves an orphan final blob; do not infer ownership or activation from its filename.
- A crash after metadata commit but before playlist activation leaves a verified inactive asset, not an active playlist.
- A crash during playlist activation must resolve to either the old complete revision or the new complete revision, never a mixed playlist.
- Recovery must be idempotent: running it more than once produces the same valid state.

## Path and file safety

- Normalize extensions from a strict allowlist; reject path separators, dot segments, control characters, null bytes, and unexpected Unicode normalization in any externally supplied path component.
- Resolve and validate every path beneath the selected owner root. Reject traversal and symlink escapes; do not follow user-created symlinks.
- Create files with exclusive semantics and restrictive app-private permissions. Do not rely on obscurity of the path as authorization.
- Never expose absolute paths in logs sent to remote services, analytics, exceptions shown to users, or platform-channel responses.
- Do not open a file for playback until it is registered, verified, and authorized for the current owner scope.
- Deletion checks all metadata/playlist references and active state first. A shared content hash must not cause cross-tenant deletion.
- Treat disk-full, permission, device-removal, and I/O errors as explicit failures. Preserve the previous active playlist and leave enough metadata for safe retry/recovery.

## Quota, retention and backup

- Cache quota is bounded and configurable. The exact default capacity and free-space reserve are product decisions to be validated on target devices; do not assume a fixed percentage or silently consume all available storage.
- Evict expired inactive assets first, then least-recently-used inactive assets. Never evict an asset referenced by the active playlist or an in-progress activation.
- If quota cannot be met without removing protected media, fail the incoming write/activation safely and report `QUOTA_EXCEEDED`.
- Temporary files and orphan candidates have separate age-based cleanup policies. Do not delete files belonging to a live writer.
- Media is re-downloadable application data. Exclude it from OS backup where supported to avoid large backups and stale duplicate cache restoration. The authoritative playlist/account metadata backup policy is separate.
- No encryption-at-rest guarantee is made by this layout. Encryption, key lifecycle, iOS file-protection class, and threat-model review require a separate approved design.

## Relationship to the existing persistent-cache protocol

This document specializes the filesystem layout and mobile crash-recovery rules for the future Flutter Android/iOS clients. The Python SQLite adapter remains a reference implementation. Its current layout and behavior are not proof that the native adapters have been implemented or tested.

The future metadata schema (including asset records, owner scope, references, active playlist revision, writer sessions, and recovery markers) is deferred to Phase 5.3. This document intentionally does not prescribe SQLite table definitions or migration code.

## Acceptance criteria for Phase 5.2

- Android and iOS adapters resolve roots through native APIs and keep them app-private.
- No raw account identifier or user filename appears in a path.
- Staging and final blobs share a filesystem, and final placement is atomic.
- Incomplete, corrupt, orphaned, and unreferenced files are distinguishable during recovery.
- Active playlist assets are protected from cleanup and quota eviction.
- Disk-full and interrupted writes fail without replacing the last known-good playlist.
- Contract tests cover path traversal, owner isolation, hash mismatch, duplicate payload reuse, interruption points, and idempotent recovery before platform implementation is accepted.


## Android Phase 6.1D implementation note

The Kotlin `MediaFileStore.publish` API accepts only a completed `MediaWriteSession`, the expected SHA-256, MIME type, and extension. It binds the session to its owner-specific staging path before closing the writer. Verification failure and existing-blob conflicts quarantine the staging payload under the same owner namespace when safe; if quarantine cannot be completed, the staging file is retained for recovery. Error values and the returned blob descriptor contain only logical relative paths, never absolute filesystem paths. Basic signatures do not replace full media-container parsing, duration validation, or malware scanning. SQLite registration, startup recovery, MethodChannel, and playback eligibility remain outside this phase.
