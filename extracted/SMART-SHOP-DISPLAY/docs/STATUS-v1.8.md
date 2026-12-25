# SMART SHOP DISPLAY — v1.8 status

## Increment
Added a one-time device enrollment reference model and a security contract for binding a TV player to a shop, branch and screen.

## Verification performed
- Python unit tests for successful tenant/screen binding.
- Single-use code enforcement.
- Expiry enforcement.
- Duplicate device rejection.
- TTL and malformed-code validation.

## Not verified / not implemented
- No production backend endpoint or Firebase Cloud Function exists for enrollment.
- The reference registry is in-memory and does not provide distributed atomicity or persistence.
- Authentication, TLS deployment, rate limiting, credential issuance/rotation and device revocation remain implementation tasks.
- No Flutter-to-Kotlin device pairing has been run on physical devices.
- No APK/IPA build or Firebase deployment was performed.
