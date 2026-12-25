# Test Plan — v1.0

## Security tests
- Cross-tenant read/write denial for every collection and storage path.
- Role matrix: owner, manager/editor, display device, unauthenticated user.
- Pairing code expiry, one-time redemption, replay prevention and rate limiting.
- Revoked device cannot fetch new manifests or media.

## Offline and media tests
- Internet loss during download leaves current playlist untouched.
- Corrupt/partial media fails checksum and is not activated.
- App/player restart offline resumes last valid playlist.
- Reconnection triggers safe synchronization.
- Storage pressure does not delete currently active media.
- Unsupported codec/file reports a useful error and preserves existing playlist.

## Connectivity tests
- Same-LAN operation with internet unavailable.
- Bluetooth discovery/pairing on supported Android and iOS devices.
- Confirm Bluetooth is not used for video transfer.
- HDMI output/resolution/audio on each tested TV box model.

## UX and localization
- Arabic RTL layout and mixed Arabic/numeric price formatting.
- French and English translations.
- Phone and tablet responsive layouts.
- Camera/gallery permissions and upload retry behavior.

## Release gates
No production deployment or store submission until automated tests pass, rules are reviewed, a physical Android TV device matrix is tested, and iOS is built/tested on macOS/Xcode.
