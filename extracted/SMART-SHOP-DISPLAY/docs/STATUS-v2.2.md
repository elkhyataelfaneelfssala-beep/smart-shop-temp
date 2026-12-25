# SMART SHOP DISPLAY — v2.2

## Scope: media management and smart offline cache contracts

### Phase 1 — Media core and cache safety

Implemented a dependency-free Python reference model in `tools/media_cache.py` for media metadata validation, payload size/hash/signature checks, expiry handling, cache quota protection, and all-or-nothing active playlist switching.

Files:
- `tools/media_cache.py`
- `tools/test_media_cache.py`

Verification recorded for Phase 1: 14/14 focused Python unit tests passed locally against the reference model. This was not a GitHub Actions run and did not execute the complete historical project suite.

### Phase 2 — JSON Schema and offline policy

Added:
- `docs/contracts/media-cache-manifest-v1.schema.json`: Draft 2020-12 manifest contract with tenant/screen/playlist identity, revision, timezone-aware date-time formats, MIME/extension pair constraints, 100 MiB asset cap, and 55-second video cap.
- `docs/contracts/sample-media-cache-manifest-v1.json`: two-asset example (image and short video).
- `docs/protocols/media-cache-v1.md`: staging, verification, transactional activation, expiry, offline playback/sync, quota/LRU, tenant isolation, and transport boundaries.
- `tools/test_media_cache_contract.py`: standard-library contract/sample checks and cross-field/uniqueness policy assertions.

The JSON Schema expresses structural and conditional rules. Consumers must additionally enforce unique `asset_id` values, strict timezone parsing, and runtime media parsing. The reference model's signature checks are intentionally basic and are not a full media parser or security scan.

### Verification

Run focused tests:

```bash
python -m unittest discover -s tools -p 'test_media_cache*.py' -v
```

Phase 2 verification covers JSON parsing, contract shape/limits, sample manifest structure, MIME/extension mappings, and manifest policy checks. It does not claim full JSON Schema validator coverage unless a Draft 2020-12 validator is installed and invoked.

### Boundaries

The v2.2 Python cache remains an in-memory reference model. No production downloader, persistent mobile/TV cache, Firebase deployment, Flutter/iOS/Android TV integration, signed server-time service, or deployed transfer endpoint is claimed. No production services or stores were changed.


### Phase 3 — Lifecycle state machine and cache reliability

Added an explicit transition graph: STAGED -> DOWNLOADING/ERROR; DOWNLOADING -> VERIFIED/ERROR; VERIFIED -> ACTIVE/EXPIRED/ERROR; ACTIVE -> VERIFIED/EXPIRED; ERROR -> STAGED for explicit retry; EXPIRED is terminal. Staging follows the lifecycle sequence and rolls back failed staging. Active assets cannot be overwritten in place.

LRU eviction orders inactive assets by least-recently-used time, considers expired inactive assets first, and protects active assets. Quota eviction is planned before deletion so an unsatisfiable quota does not partially evict existing cache entries.

Expiry is fail-closed: if any asset in the active playlist expires, the entire playlist pointer is invalidated; the expired asset becomes EXPIRED and still-valid assets return to VERIFIED. A new valid revision must be activated before playback resumes.

Local unittest result: 30 focused tests passed (OK) using python -m unittest discover -s tools -p 'test_media_cache*.py' -v. This was a local run, not GitHub Actions or the complete historical suite. Contract checks used a local fixture; no full Draft 2020-12 validator is claimed.


### Phase 4 — Persistent cache and storage adapter (reconstructed)

Added a Python standard-library reference adapter in `tools/persistent_cache.py` using SQLite metadata and content-addressed filesystem payloads. It includes owner-scoped records, payload hash/signature verification, atomic temporary-file replacement, quota/LRU handling with active-item protection, persistent playlist records, restart recovery checks, and orphan/temp cleanup.

Added `tools/test_persistent_cache.py` with focused tests for persistence/restart, owner isolation, corruption/missing-file recovery, playlist recovery, quota behavior, content-addressed reuse, and active-asset protection.

Added `docs/protocols/persistent-cache-v1.md` describing storage layout, write protocol, recovery, isolation, and production boundaries.

Important: Phase 4 files were reconstructed anew for this upload sequence and are not claimed to be byte-identical to the earlier local implementation. This adapter is a Python reference implementation, not native Android/iOS storage, Flutter integration, Firebase sync, encryption-at-rest, or production security certification.

#### Phase 4 verification — accepted

GitHub Actions workflow `test-media-cache` run #3 completed successfully (green) on commit `20e5993` (`20e5993ccea467a7d38ddf92568499c8e739c51e`) on branch `work/smart-shop-display-v2.2-media-cache`. The workflow executed the repository's Python unittest discovery command against `extracted/SMART-SHOP-DISPLAY/tools` with pattern `test_*.py`. Based on this successful CI run, Phase 4 is accepted. This records the GitHub Actions result; no local test run was performed for this acceptance.


### Phase 5.1 and 5.2 — Mobile storage contract and media file layout (documentation only)

Added:
- `docs/contracts/mobile-storage-port-v1.md`: platform-neutral `MediaStoragePort` contract for Flutter, with native Android/Kotlin and iOS/Swift adapters planned behind a MethodChannel. The API uses opaque handles rather than exposing absolute filesystem paths and specifies validation, owner scoping, atomicity, durability, and error behavior.
- `docs/protocols/mobile-media-files-v1.md`: app-private media layout for content-addressed blobs, staging, quarantine, and temporary files; documents write/verify/commit, crash recovery, path safety, quota, and backup boundaries.

These phases were documentation/design only. No Flutter implementation or native Android/iOS code was added.

### Phase 5.3 — SQLite metadata schema design

Added `docs/contracts/mobile-media-cache-v1.sql` and `docs/protocols/sqlite-media-metadata-v1.md`. The version-1 schema defines seven tables: `schema_meta`, `cache_owners`, `media_blobs`, `media_assets`, `media_write_sessions`, `playlists`, and `playlist_items`. It includes owner-scoped composite foreign keys, metadata constraints, lifecycle guards, playlist guards, and a partial unique index enforcing one active playlist per owner/screen.

Added `tools/test_sqlite_schema.py`. GitHub Actions `test-media-cache` run #8 passed on commit `4c7428823b7bf71fa71ff00ece2da78ccaa96645`; Phase 5.3 was accepted on that basis. The related documentation and test files were subsequently moved under the project documentation/tools paths in commit `2a3b10968c0bee1cd27391729b72ac91e44b9abc`, with the schema test path updated accordingly; Actions run #9 passed as reported. The Python workflow remains at the repository root.

### Phase 5.4 — Startup and crash recovery design (documentation only)

Added `docs/protocols/mobile-media-startup-recovery-v1.md`, documenting startup readiness gates, recovery states, staging/temp/orphan discovery, active playlist and required-asset validation, SQLite integrity/WAL/schema migration safety, idempotent cleanup and retries, tenant/path safety, failure handling, and an acceptance test plan. This phase was accepted as a documentation/design deliverable. No native platform recovery implementation is claimed.

### Phase 5.5 — Dart core storage models and port (accepted)

Added the Dart storage foundation under `mobile-app/`:
- `lib/core/storage/storage_models.dart`
- `lib/core/storage/storage_errors.dart`
- `lib/core/storage/media_storage_port.dart`
- `test/storage_models_test.dart`

The files define storage metadata and asset/write/recovery models, typed storage errors, and the abstract storage port. The tests cover model validation including storage capacity, SHA/path, MIME/extension, size/duration, expiry, write request, and typed errors. `main.dart` and `pubspec.yaml` were not modified, and no dependency was added.

GitHub Actions workflow `flutter-test` run #3 and `test-media-cache` run #18 both completed successfully (green) on commit `d496af04f712dcbe00b888f340cd1c8a968c64de`, as reported. Phase 5.5 is accepted. The storage port is currently an interface/model layer only: no concrete Flutter adapter, MethodChannel implementation, Android Kotlin code, iOS Swift code, SQLite runtime integration, or device-level test is claimed.

### Phase 5.6 — Flutter storage service and startup recovery coordinator (accepted)

Implemented the Dart-side storage orchestration layer under `mobile-app/`:

- `lib/core/storage/media_storage_service.dart`: validates requested media metadata, coordinates ordered chunk writes through `MediaStoragePort`, verifies returned metadata, commits verified assets, and performs best-effort staging cleanup on failure.
- `test/fakes/fake_media_storage_adapter.dart`: in-memory fake adapter for deterministic service and recovery tests. It does not perform real filesystem I/O or cryptographic hashing.
- `test/media_storage_service_test.dart`: covers ordered writes, metadata mismatch, incomplete payload cleanup, digest mismatch, owner isolation, active-asset protection, forwarding, and missing-asset behavior.
- `lib/core/storage/media_recovery_coordinator.dart`: provides startup storage checks and recovery-state reporting; removes only explicitly identified incomplete-write staging sessions and preserves unknown or potentially valid data for safe follow-up.
- `test/media_recovery_coordinator_test.dart`: covers interrupted-write cleanup, idempotency, unavailable storage, and concurrent startup calls.

GitHub Actions `flutter-test` run #8 and `test-media-cache` run #23 completed successfully (green) on commit `d50e72f658ef0361ea5c32d0f6c2d3aa8add66e9`, accepting the first delivery batch. The repository tree was then checked: 71 files were present under `extracted/SMART-SHOP-DISPLAY/`, and all 48 original v2.1 files were present.

GitHub Actions `flutter-test` run #11 and `test-media-cache` run #26 completed successfully (green) on commit `fbf755f7195e6796acc44915918592095011a2e7`, accepting the second delivery batch and completing Phase 5.6.

The recovery coordinator is intentionally not wired into `main.dart` at this stage. `main.dart` and `pubspec.yaml` were not modified; no new dependencies, native code, or production integrations were added. The fake adapter is test-only. No concrete Android/iOS storage adapter, MethodChannel, SQLite runtime adapter, or device-level recovery validation is claimed.
