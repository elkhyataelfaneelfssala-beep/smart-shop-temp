# Media cache manifest and offline protocol v1

## Scope and relationship to playlist v1

This contract describes the media assets required or eligible for caching by one shop screen and one playlist revision. It complements `playlist-v1.schema.json`; it does not replace the playlist contract. A manifest is a desired-state description, not evidence that any asset has been downloaded, verified, or activated.

The manifest is bound to `shop_id` and `screen_id`. The authenticated server/device session must independently authorize that exact tenant and screen. Never accept client-supplied identity fields as authorization, and never share cache entries across tenants.

## Contract and limits

- Schema: `media-cache-manifest-v1.schema.json`, JSON Schema Draft 2020-12.
- `schema_version` is the string `"1.0"`; `revision` is a positive integer and must increase for activation.
- `generated_at` and `expires_at` are ISO 8601 date-time strings with an explicit timezone (`Z` or numeric offset).
- Supported MIME/extension pairs: `image/jpeg` → `.jpg` or `.jpeg`; `image/png` → `.png`; `image/webp` → `.webp`; `video/mp4` → `.mp4`; `audio/mpeg` → `.mp3`; `audio/mp4` → `.m4a`.
- Maximum asset size: 104,857,600 bytes (100 MiB). The limit is inclusive.
- Maximum video duration: 55 seconds (strictly greater than zero). This keeps clips below one minute.
- SHA-256 is exactly 64 hexadecimal characters. Dimensions, when supplied, must be positive integers and width/height must appear together.
- Asset IDs must be unique within a manifest. JSON Schema's `uniqueItems` compares whole objects, not a selected property; consumers MUST enforce uniqueness of `asset_id` explicitly.
- JSON Schema validates shape and declared bounds. Consumers MUST additionally validate timezone awareness, MIME/extension pairing, uniqueness, and media metadata. Non-video duration metadata may be omitted; video duration is required.

## Lifecycle

1. **Receive/stage:** create an isolated temporary staging entry for each asset. Enforce the byte limit while streaming; do not trust the declared size.
2. **Download:** fetch only from an authenticated, authorized source. Record incomplete transfers as incomplete; never expose them to playback.
3. **Verify:** compare actual byte count and SHA-256 with the manifest; check MIME against the extension and file signature. A trusted media parser must inspect the actual container/codec and video duration. Basic magic-byte checks in the Python reference model are not a complete parser, malware scan, or content-safety check.
4. **Activate:** verify every required asset and every asset referenced by the candidate playlist. Persist a complete manifest, then atomically switch the active playlist/manifest pointer. If any step fails, keep the previous active revision and its media untouched.
5. **Expire:** treat `expires_at` as an authoritative upper bound. Expired media must not be newly activated or used to extend a campaign. Offline operation does not extend an expiry.
6. **Cleanup:** remove expired or least-recently-used inactive assets only after a replacement is successfully active. Active playlist assets are protected. Quota pressure must never cause deletion of the only known-good active playlist.

## Offline-first playback and synchronization

- At startup or network loss, play the last known-good, fully verified active playlist from local cache.
- When connectivity returns, authenticate, fetch a newer manifest, stage and verify its assets, then perform the all-or-nothing activation sequence.
- If synchronization fails, continue the last known-good playlist only within its authoritative campaign/asset expiry limits. Do not extend expiry because the device is offline.
- Device wall clocks can be wrong or manipulated. A production player should use a server-authenticated time anchor with a defined freshness window and monotonic elapsed time between syncs. The precise signed-time format and stale-anchor fail-closed behavior remain implementation decisions; do not treat an untrusted local clock as proof that content remains valid.
- Required assets should be available before activation. Opportunistic assets may be skipped according to product policy, but must not block required content unless the playlist marks them required.

## Quota and eviction

Use a bounded cache. Evict expired inactive items first, then least-recently-used inactive items. Never evict active playlist assets. Stage/activation must fail safely if the quota cannot be satisfied without deleting active media. Retain the old playlist's assets until the new revision is fully verified and activated.

## Transport boundaries

- Wi-Fi/LAN: media upload, download, and synchronization.
- Bluetooth: discovery, pairing, and compatible control only; it is not used for video/media transfer.
- HDMI: physical video output from the TV Box/player to the display.
- Internet/cloud: optional coordination and remote synchronization; local LAN transfer and last-known-good playback should remain available without internet where the paired devices support it.

## Implementation status and limitations

The v2.2 Python module is an in-memory reference model for metadata/payload verification, expiry checks, quota protection, and all-or-nothing playlist switching. It is not a persistent device cache, production downloader, signed-time service, malware scanner, full media parser, Firebase integration, Flutter/iOS/Android TV integration, or a deployed transfer service. The protocol endpoints in `local-transfer-v1.md` remain proposals, not deployed APIs.


## Phase 3 lifecycle reliability addendum

EXPIRED is terminal; ERROR can return only to STAGED through explicit retry. Staging proceeds through STAGED, DOWNLOADING, and VERIFIED. Active assets are not replaced in place. If an active playlist contains an expired asset, invalidate the whole playlist; mark expired media EXPIRED and return still-valid entries to VERIFIED. Activate a fresh valid revision before resuming playback. LRU eviction is restricted to inactive media and quota eviction is planned before deletion.
