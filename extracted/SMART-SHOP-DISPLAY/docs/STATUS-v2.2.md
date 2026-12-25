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
