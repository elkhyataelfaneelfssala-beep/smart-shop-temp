# Architecture — v1.0

## System overview

`Flutter mobile app` ⇄ `Firebase Auth / Firestore / Storage / Cloud Functions / FCM`

`Flutter mobile app` ⇄ (local Wi-Fi LAN where supported) ⇄ `Kotlin Android TV player` → HDMI → TV

Bluetooth is reserved for discovery/pairing assistance and compatible controls. It is not a video streaming channel.

## Components
### Mobile
Flutter, feature-oriented modules, localization (ar/fr/en), secure token storage, camera/gallery access, upload queue and offline-friendly local state.

### TV player
Kotlin Android application for Android TV/compatible TV boxes. Use Android Media3 for playback. Persist playlist metadata and downloaded media locally. Treat the player as a restricted device identity, never as an owner session.

### Backend
Firebase Authentication for human identities and device pairing flow; Firestore for shops, branches, memberships, screens, playlists, media metadata and schedules; Firebase Storage for media; Cloud Functions for trusted operations; FCM for notifications where useful.

## Suggested Firestore model
- `users/{uid}`
- `shops/{shopId}`
  - `members/{uid}`
  - `branches/{branchId}`
  - `screens/{screenId}`
  - `products/{productId}`
  - `campaigns/{campaignId}`
  - `playlists/{playlistId}`
  - `pairingSessions/{sessionId}` (short-lived; server-created and single-use)
- `media/{mediaId}` or shop-scoped media metadata with explicit `shopId` ownership.

Every shop-owned document must carry or inherit an unambiguous `shopId`; branch-scoped records also carry `branchId` where applicable. Rules must verify membership and role server-side. Avoid trusting client-supplied ownership fields.

## Offline playlist activation protocol
1. Fetch a versioned playlist manifest.
2. Download all referenced assets into a staging directory/cache namespace.
3. Verify size, MIME type and cryptographic checksum.
4. Verify the manifest version and validity metadata.
5. Atomically mark the new playlist active only after every required asset passes validation.
6. Keep the prior valid playlist until the new one is active and confirmed playable.
7. Garbage-collect old assets only after successful activation and retention checks.

## Time and expiry
Use server-issued timestamps and a documented offline grace policy. If the player clock is unreliable, do not silently extend expired offers indefinitely; define a conservative fallback and surface last sync/time confidence.

## Security
- Tenant isolation by shop membership and role.
- Pairing codes short-lived, single-use, rate-limited and redeemed through trusted backend logic.
- Device credentials scoped to one screen/shop and revocable.
- Storage paths scoped to shop; rules validate metadata ownership.
- Secrets via environment/secret manager, never source control.
- Initial Firestore and Storage rules deny all access until tested policies are implemented.

## Known platform constraints
- Flutter supports Android/iOS, but iOS build/signing requires macOS and Xcode.
- Kotlin player targets Android TV/compatible Android TV boxes, not all Smart TVs.
- Bluetooth capabilities and permissions differ between Android and iOS.
- Weather and prayer-time data need configured location/provider/calculation method and freshness indicators.
