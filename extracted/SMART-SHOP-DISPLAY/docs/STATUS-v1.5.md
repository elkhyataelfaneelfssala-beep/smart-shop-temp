# SMART SHOP DISPLAY — Status v1.5

## Scope
First TV media-player implementation increment.

## Added
- Kotlin Android TV Activity for full-screen signage.
- Media3 ExoPlayer dependency for local video playback.
- Local image rendering with Android BitmapFactory.
- Playlist v1 JSON parsing and basic structural validation.
- Local playlist store with candidate validation, strictly increasing revision, and temp-file rename activation.
- Product title and MAD price/promo overlay.
- Timed item rotation; videos also advance on playback end.

## Verification performed in this environment
- Source tree and manifest inspected.
- Python playlist contract tests are added in `tools/test_playlist_contract.py` and should be run with `python3 -m unittest discover -s tools -v`.
- ZIP integrity checked after packaging.

## Not verified
- Android/Gradle compilation: unavailable (no Android SDK or Gradle executable detected).
- Flutter compilation: not run.
- Physical TV/TV Box playback: not run.
- Firebase, Wi-Fi sync, Bluetooth pairing, and production security integration: not implemented.

## Next
Implement the media staging/download service with SHA-256 verification and safe playlist activation; then implement local Wi-Fi pairing/sync protocol. Bluetooth remains for compatible discovery/pairing/control, never video transport.
