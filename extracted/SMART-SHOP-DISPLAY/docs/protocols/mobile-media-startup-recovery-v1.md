# Mobile Media Startup Recovery Protocol v1

Status: Phase 5.4 design proposal. Documentation only; no Flutter, Dart, Kotlin, Swift, native filesystem, or SQLite recovery code is implemented by this document.

## 1. Purpose and safety invariants

Define deterministic, repeatable recovery after process termination, application crash, device restart, or sudden power loss. Recovery reconciles the app-private media filesystem with SQLite metadata before normal playback, downloads, cleanup, or playlist activation are allowed.

The recovery process MUST preserve these invariants:

1. Never play a file merely because it exists on disk. Playback requires current-owner authorization, a registered asset, verified bytes, valid expiry, and membership in the selected active playlist.
2. Never expose a partially written, unverified, quarantined, or orphaned payload to playback.
3. Never replace the last known-good playlist with an incomplete candidate.
4. Never delete a file while a committed metadata row, READY/ACTIVE playlist, active playback lease, or live write session can still reference it.
5. Recovery is owner-scoped, idempotent, bounded, and safe to retry after another interruption.
6. When evidence is ambiguous, fail closed for the affected asset or playlist; do not guess or silently construct a partial playlist.
7. Filesystem operations and SQLite transactions are separate durability domains. A successful operation in one does not imply the other committed.

## 2. Startup gate and recovery states

The media subsystem starts in `RECOVERY_REQUIRED`. It MUST NOT expose normal media reads, playlist activation, quota eviction, or orphan deletion until recovery reaches a terminal result for the authenticated owner and local database.

Suggested recovery states:

- `RECOVERY_REQUIRED`: process start or detected unclean shutdown; no media access granted.
- `RECOVERING`: exclusive recovery lease held; reconciliation in progress.
- `READY`: metadata/filesystem reconciliation completed; safe operations may resume.
- `DEGRADED`: recovery completed but one or more non-active assets were quarantined or marked unusable; unaffected valid active content may continue only if independently verified.
- `BLOCKED`: database integrity, owner identity, or active-playlist integrity cannot be established; do not play cached content for the affected scope.

Persist a recovery generation/marker in SQLite. A process-local flag alone is insufficient because it disappears on process death. Recovery must acquire a database-level exclusive lease or equivalent serialized transaction so two application processes/workers cannot perform conflicting reconciliation. The lease needs an owner scope, generation, start time, and recoverable stale-lease rule; it must not depend solely on a wall-clock timeout when another live process can be identified.

## 3. Required startup sequence

Run these steps in order for each authenticated owner namespace:

1. **Gate access.** Keep playback, writes, activation, and cleanup disabled. Resolve the app-private root using platform APIs and validate that it is the expected root. Reject path traversal and symlink escapes.
2. **Open metadata safely.** Open SQLite with the supported schema version, enable `PRAGMA foreign_keys=ON` on the connection, configure the approved busy timeout and WAL policy, and perform SQLite integrity checks appropriate to the implementation. Do not silently recreate or overwrite an unreadable database.
3. **Establish recovery ownership.** Acquire a serialized recovery lease and increment/persist a recovery generation. If another live recovery owner holds the lease, wait or return a retryable busy result; never run concurrent cleanup.
4. **Inventory durable metadata.** Read write sessions, blobs, assets, playlist revisions/items, expiry, owner scope, and prior recovery markers using owner-scoped queries. Record a bounded snapshot for reconciliation.
5. **Inventory filesystem.** Enumerate only the current owner's known `staging`, `tmp`, `quarantine`, and content-addressed `blobs` directories. Resolve every candidate beneath the owner root; reject symlinks and unexpected file types. Do not follow arbitrary directory entries.
6. **Reconcile write sessions and files.** Apply the classification rules in section 4. Persist each metadata state change transactionally and make file moves/deletions only after the corresponding safe decision is durable.
7. **Verify playlist candidates.** Validate every asset required by the last active playlist and any candidate revision. Recompute payload length and SHA-256 for required active assets; validate expected MIME/extension and use a production media parser for actual container validity and duration. Check expiry using a trusted freshness policy.
8. **Select playback revision.** Retain the last known-good active revision if all required items pass. If a newer candidate is incomplete, keep the prior complete revision. If the currently active revision has a missing, corrupt, unauthorized, or expired required asset, invalidate that revision atomically and enter a fail-closed state for that screen; do not play a partial subset.
9. **Reconcile references and orphans.** Recompute protected references from READY/ACTIVE playlists and in-progress activations. Mark unreferenced final blobs as orphan candidates; do not immediately delete them. Cleanup is deferred until the grace period and a second reference check.
10. **Commit completion.** Persist recovery outcome, generation, counts, and completion marker. Release the lease only after all required metadata changes are committed. Then expose READY or DEGRADED access. BLOCKED prevents playback for the affected scope.

The exact implementation may batch filesystem hashing, but it must preserve the ordering and invariants above. Large caches should use bounded work batches and persist a cursor/checkpoint so a second crash can resume safely.

## 4. Interrupted write and filesystem classification

### 4.1 Write-session reconciliation

Use the durable `media_write_sessions` record as the primary intent record. A file name alone never proves that a write is valid or belongs to a committed asset.

| Observed condition | Recovery action |
|---|---|
| Session is live and its writer can be proven active | Leave it untouched; do not classify its staging file as stale. |
| Session is abandoned; staging file is partial or has no completed verification record | Mark session interrupted/failed in a SQLite transaction, then remove or quarantine the staging file after confirming no live writer. It is never playable. |
| Session says verified but staging/final file is absent | Mark session/asset unusable; invalidate any playlist that requires the asset. |
| Staging file exists but no matching session exists | Treat as unknown residue; quarantine or remove after a conservative grace period and a second inventory. |
| Final blob exists and matching committed blob metadata exists | Verify length and SHA-256 before making it eligible for asset/playlist recovery. |
| Final blob exists without committed blob metadata | Mark as orphan candidate. Retain through the orphan grace period; do not infer owner or asset identity from its name. |
| Metadata references a missing final blob | Mark the affected asset corrupt/unavailable and invalidate dependent required playlists. |
| Digest, size, MIME, or container validation differs | Remove from playback eligibility; quarantine the file and mark metadata unusable in a transaction. |
| File exists in quarantine | Never play or activate it. Retain only for bounded diagnostics, then delete under retention policy. |

A stale-session timeout is a policy input, not proof by itself that a writer is dead. The adapter should use an exclusive writer lease/process identity where available. On platforms without reliable process identity, recovery must serialize writers and recovery through one database-backed coordinator.

### 4.2 Atomic placement interruption points

The write protocol is: create exclusive staging file → stream bounded chunks → flush and durable-sync file → verify size/hash/signature → atomically place content-addressed blob on the same filesystem → commit blob/asset metadata → make it eligible for a new playlist revision.

Expected outcomes:

- **Before file sync/verification:** incomplete staging file; never register or play.
- **After verification but before atomic placement:** verified staging candidate may be resumed only if the durable session metadata and full re-verification agree; otherwise quarantine/restart the write.
- **After atomic placement but before metadata commit:** unreferenced final blob; orphan candidate, not playable.
- **After metadata commit but before playlist activation:** registered verified inactive asset; retain if referenced by a valid future revision or retention policy.
- **During activation transaction:** SQLite must expose either the pre-transaction active revision or the fully committed new revision. On rollback/restart, inspect committed state; never infer activation from a file operation or an in-memory flag.

### 4.3 Durability requirements

A successful buffered write is not necessarily durable after power loss. Platform adapters must use supported file flush/synchronization operations before atomic placement, and ensure the containing directory entry is durably recorded where the OS/filesystem supports it. SQLite transaction durability settings must be selected and documented for the target platform; do not weaken synchronous guarantees merely to improve throughput without an explicit product decision and power-loss testing.

Atomic rename is only assumed when source and destination are on the same filesystem/volume and the platform operation provides the required semantics. If that cannot be guaranteed, use a copy-to-new-temp, sync, verify, and atomic finalization protocol with a durable journal; never expose the destination before final verification.

## 5. Active playlist recovery

The playlist pointer and revision in SQLite are authoritative; directory contents are not a playlist manifest.

For each owner/screen:

1. Load the committed ACTIVE revision and its ordered items.
2. Confirm exactly one active revision is present, consistent with the partial unique index.
3. Confirm every required asset belongs to the same owner and references a committed blob row.
4. Confirm each required payload exists beneath the owner root, is a regular file (not a symlink), and matches recorded byte length and SHA-256.
5. Validate expiry using trusted time/freshness rules. If trusted time is unavailable, apply the separately approved offline grace policy; do not extend expiry indefinitely or invent a timestamp.
6. Confirm the media parser accepts the actual file and that MIME/container/duration constraints remain satisfied.
7. If all required items pass, retain the complete active revision. Optional items that fail may be omitted only if the playlist contract explicitly permits optional omission and the omission is recorded; required items may never be silently omitted.
8. If any required item fails, invalidate the affected active revision atomically and stop playback for that screen until a complete valid revision is available. Do not fall back to an expired, corrupt, or unauthorized older revision.
9. A newer READY revision does not replace the current revision until all its required payloads pass and activation commits atomically. The old revision remains protected until that commit succeeds.

A previous revision may be selected only if it is still retained, complete, unexpired, authorized, and explicitly eligible under the playlist policy. “Previous” alone does not make it safe.

## 6. SQLite consistency and database failure

- Enable foreign keys on every connection and validate owner-scoped composite relationships.
- Run `PRAGMA quick_check` or `PRAGMA integrity_check` according to the startup policy. A non-`ok` result blocks destructive cleanup and playlist activation.
- If WAL files are present, let SQLite perform its supported WAL recovery. Do not manually delete, rename, or edit `-wal` or `-shm` files while the database may be open.
- If schema version is newer than the adapter supports, stop and require an app update; never downgrade by deleting tables or rewriting the database.
- If a migration is pending, use the separately versioned migration/backup procedure. Do not run the v1 creation DDL over an existing database.
- If the database cannot be opened or integrity cannot be established, preserve the database and all payload files for diagnosis. Do not create an empty database and then delete “orphan” media based on that empty view.
- If a transaction fails, roll it back and retry idempotently. Filesystem cleanup must not precede the durable metadata decision that authorizes it.

## 7. Orphan, temporary, and quarantine cleanup

Cleanup is a separate phase after successful reconciliation, not part of the initial inventory.

- `staging/`: remove only abandoned, unverified sessions after writer-death confirmation and a conservative grace period.
- `tmp/`: remove only known operation temp files with no live operation/session and no durable reference.
- `blobs/`: delete only after a committed metadata plan proves no asset, READY/ACTIVE playlist, pending activation, or playback lease references the blob. Recheck immediately before unlink.
- `quarantine/`: never expose to playback; apply a bounded retention period and size cap. Keep diagnostics free of credentials and personal identifiers.
- Unknown paths, symlinks, malformed names, and paths escaping the owner root are not followed. Quarantine safely when possible; otherwise leave untouched and report a security/integrity event.
- If unlink fails, retain an orphan-cleanup marker and retry later. Repeated cleanup must not damage valid assets.
- Quota eviction runs only after recovery and follows the existing expired-inactive then LRU-inactive policy. It must protect all active/READY playlist references and in-progress activation assets.

Use a two-pass deletion strategy: first persist an orphan candidate with observed identity and timestamp; later re-inventory and re-check all references before deleting. This prevents a crash between metadata and filesystem operations from turning a recoverable payload into data loss.

## 8. Idempotency, retries, and observability

Recovery MUST be idempotent: repeating it after success or after interruption produces the same valid metadata, files, and playlist selection.

- Every recovery run has a generation ID and structured outcome.
- Each classification/action is keyed by stable owner-scoped identifiers, not by absolute paths.
- Persist checkpoints after bounded batches; replaying a batch must be safe.
- Retry transient busy, I/O, and disk-full errors with bounded backoff. Do not loop indefinitely at startup.
- Permanent integrity, authorization, schema, or path-safety failures move the affected scope to DEGRADED/BLOCKED and require explicit repair or re-download.
- Logs should record counts and opaque IDs/error codes, not raw account identifiers, absolute paths, media contents, tokens, or credentials.
- Recovery telemetry is local by default; remote reporting must follow the product privacy policy and avoid sensitive path/account data.

Suggested result codes: `RECOVERY_BUSY`, `DATABASE_UNAVAILABLE`, `DATABASE_INTEGRITY_FAILED`, `SCHEMA_UNSUPPORTED`, `OWNER_SCOPE_INVALID`, `STAGING_INTERRUPTED`, `BLOB_MISSING`, `BLOB_HASH_MISMATCH`, `MEDIA_INVALID`, `PLAYLIST_INVALIDATED`, `QUARANTINE_REQUIRED`, `CLEANUP_DEFERRED`, `RECOVERY_DEGRADED`.

## 9. Failure matrix

| Failure | Safe outcome |
|---|---|
| App killed during download | Incomplete staging session is not playable; resume only after session validation or restart the write. |
| Power loss after final rename, before metadata commit | Keep final blob as an orphan candidate; do not register/play it automatically. |
| Power loss after metadata commit, before playlist activation | Keep verified inactive asset; old active playlist remains selected. |
| Power loss during playlist activation | SQLite recovery yields old or new committed revision; validate it before playback. |
| Active payload missing/corrupt | Invalidate that screen's active revision; do not show a partial playlist. |
| Disk full during recovery | Stop destructive cleanup, persist retryable outcome if possible, preserve known-good files and metadata. |
| SQLite corruption or unsupported schema | Block media startup; preserve files/database for repair; do not recreate destructively. |
| Duplicate recovery worker | Serialize using recovery lease; second worker waits or returns RECOVERY_BUSY. |
| Crash during cleanup | Re-run reference checks and cleanup idempotently; never assume prior unlink/metadata step completed. |
| Clock unavailable or untrusted | Apply only an explicitly approved offline freshness policy; otherwise fail closed for expiry-sensitive assets. |

## 10. Security and ownership

- Authenticate the current account before resolving its owner namespace. Never accept a raw owner identifier from an untrusted caller as authorization.
- Keep every database query, file lookup, cleanup decision, and recovery marker scoped to one owner.
- Resolve paths under the native app-private root and reject symlink traversal, hard-link surprises where relevant, and path components outside the generated allowlist.
- Do not use file names as proof of ownership, integrity, or activation.
- Do not log raw absolute paths, user names, phone numbers, email addresses, access tokens, or media payloads.
- Quarantine is not a security boundary by itself; access control remains enforced by the OS sandbox and application authorization layer.

## 11. Acceptance and test plan for a future implementation

Before accepting a native implementation, automated tests must inject termination/power-loss simulations at every durable boundary:

1. During chunk streaming, before and after file sync.
2. After digest verification, before and after atomic placement.
3. Before and after SQLite blob/asset metadata commit.
4. Before, during, and after playlist activation transaction.
5. During each cleanup stage: orphan marking, reference recheck, metadata deletion, and file unlink.
6. During WAL activity and database reopen.
7. During simultaneous writer/recovery attempts and duplicate recovery startup.
8. With missing files, truncated files, digest mismatch, MIME/container mismatch, expired assets, symlink/path traversal, owner mismatch, disk full, permission denial, and unsupported schema.
9. With optional versus required playlist items and multiple screens/owners.
10. By running recovery twice and proving the second run makes no unsafe changes (idempotency).

Acceptance requires:
- no partial or unauthorized playlist is ever played;
- last known-good content remains available whenever it is still valid and intact;
- all destructive cleanup is reference-checked and retry-safe;
- interrupted writes are classified deterministically;
- recovery can itself be interrupted and safely resumed;
- Android and iOS filesystem/SQLite behavior is verified on real supported devices.

These are design acceptance criteria, not tests performed by this documentation-only phase.

## 12. Scope boundary

Phase 5.4 delivers this recovery protocol only. It does not implement platform adapters, Flutter/Kotlin/Swift code, database migrations, Firebase synchronization, background workers, encryption/key management, playback UI, or production deployment. Those require separate phases and explicit verification.
