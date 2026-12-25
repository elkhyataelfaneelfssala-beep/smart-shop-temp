# SMART SHOP DISPLAY — Status v1.3

## Delivered in this increment
- Replaced the static Flutter dashboard with a local in-memory product catalogue prototype.
- Added product creation with positive-price validation and MAD display.
- Added a versioned JSON playlist contract and representative sample playlist.
- Added a dependency-free Python sanity validator for the sample contract.

## Verification performed
- `python3 tools/validate_playlist.py` passes against the sample playlist.
- ZIP archive integrity test passes (see release notes / delivery message).

## Explicit limitations
- Flutter SDK and Android/Gradle build tooling are not installed in this execution environment; no APK/IPA or TV APK build is claimed.
- Product data is in-memory demo data and is lost when the app process restarts.
- Firebase, authentication, Bluetooth pairing, Wi-Fi transfer, media playback, and offline cache are not connected yet.
- Playlist validation script is a lightweight sanity check, not a full JSON Schema validator.

## Next engineering increment
Implement a deterministic TV playlist playback state machine and offline media-cache acceptance rules, then add automated tests. Keep the previous active playlist until every asset in the new revision is downloaded and verified.
