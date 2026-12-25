# Android TV signage player — 0.2.0 (development scaffold)

Implemented source in this increment:
- Full-screen Kotlin Activity with image display and Media3/ExoPlayer video playback.
- Playlist JSON parsing for schema version 1.
- Local playlist loading and candidate validation before atomic activation.
- Revision monotonicity check; invalid/older candidate does not replace the active playlist.
- Keep-screen-on and immersive signage presentation.

## Local media contract
`mediaUrl` must point to a file already downloaded into the app's private files directory (relative paths are resolved under `filesDir`; absolute paths and `file://` URIs are also accepted). Remote URLs are intentionally not fetched by the player. A future sync service must download, verify checksums, and stage every asset before calling `LocalPlaylistStore.activate`.

## Important limitations
This is not yet a production player. There is no enrollment, network sync, Bluetooth pairing, media downloader, checksum manifest, remote control, crash recovery policy, or physical TV/TV Box validation. The app build has not been run in this environment because Android SDK/Gradle are not installed. Test on actual target devices before release.

## Build (developer workstation)
Use JDK 17 or compatible, Android SDK 35, and Gradle 8.7+; then run `gradle :app:assembleDebug` from this directory.
