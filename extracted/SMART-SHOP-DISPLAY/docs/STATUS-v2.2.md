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
