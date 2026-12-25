# SMART SHOP DISPLAY — Status v1.6

## Delivered in this package
- Local Wi-Fi transfer protocol contract and security requirements.
- Dependency-free Python reference validator for asset metadata, byte counts, SHA-256, MIME allowlist, size limits, and confined staging paths.
- Automated unit tests for valid transfers and rejection of malformed or unsafe assets.

## Verification performed
Run from the repository root:

```bash
python -m unittest discover -s tools -p 'test_*.py' -v
python tools/validate_playlist.py
```

These tests validate reference logic and the playlist sample only. They do not establish that a Flutter app, Android TV APK, Wi-Fi server, Bluetooth pairing, Firebase integration, or physical TV has been built or tested.

## Next implementation milestone
Implement the authenticated Android TV local receiver and Flutter sender against `docs/protocols/local-transfer-v1.md`, then test on two devices on the same Wi-Fi network. Add TLS/session authentication, upload cancellation, storage quotas, atomic playlist activation, and device revocation before any production use.
