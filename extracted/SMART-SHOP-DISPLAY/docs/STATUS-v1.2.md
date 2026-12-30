# Foundation v1.2 status

## Added in this increment
- Flutter app source entry point with Arabic initial locale, RTL direction handling, and Arabic/French/English locale declarations.
- Kotlin Android TV application shell, Gradle Kotlin DSL configuration, and Leanback launcher manifest.
- Draft device enrollment contract covering single-use token lifecycle and security requirements.

## Verification performed
- Source files and expected paths were checked for presence.
- ZIP archive integrity is checked after packaging.

## Not verified / not implemented
- Flutter dependency resolution, analyzer, widget tests, Android/iOS builds.
- Gradle build, APK generation, emulator or physical TV Box tests.
- Firebase project creation, deployment, authentication, Firestore integration, or cloud functions.
- QR enrollment runtime, Bluetooth APIs, Wi-Fi transfer, media playback, offline caching.
- iOS build/signing requires macOS and Xcode and has not been tested.
