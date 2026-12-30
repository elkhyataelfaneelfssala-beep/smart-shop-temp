# ADR 0001 — Client platforms

Status: Accepted for initial implementation.

Decision: Flutter for the unified Android/iOS mobile application; Kotlin for the Android TV player.

Rationale: shared mobile codebase with native platform access where required, and a dedicated native Android TV playback client.

Consequences: iOS build/signing needs macOS/Xcode; Android TV compatibility needs physical-device testing.
