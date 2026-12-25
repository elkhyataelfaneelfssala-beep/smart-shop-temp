# Device enrollment contract v1.1

## Purpose
Bind an Android TV player to exactly one shop, branch and screen using a short-lived one-time code initiated by an authenticated shop administrator.

## Flow
1. An authenticated administrator selects a shop, branch and screen in the mobile app.
2. A trusted backend issues a cryptographically random six-digit code with a short expiry (default 3 minutes; configurable only within a bounded policy).
3. The TV player submits the code and a generated device installation identifier to the backend over TLS.
4. The backend atomically validates and consumes the code, then creates a device binding scoped to the selected shop/branch/screen.
5. The TV receives a device-scoped credential with narrowly limited permissions. It never receives the shop administrator's credentials.

## Security requirements
- Store only a digest of the one-time code; never log the plaintext code.
- Redemption must be an atomic transaction to prevent two devices consuming the same code.
- Expired, malformed, unknown and consumed codes are rejected.
- Rate-limit issuance and redemption by account, device and network; six-digit codes alone are not sufficient protection.
- Bind credentials to a device record and allow revocation/rotation by an authorized administrator.
- Enforce tenant and branch scope server-side on every request; never trust client-supplied shop IDs.
- Use TLS for network transport. Do not expose enrollment endpoints to the public internet without abuse controls.
- A device identifier is not an authenticator; production credentials must be high-entropy and stored using platform-protected storage where available.

## Reference implementation boundary
`tools/enrollment_reference.py` is an in-memory domain model for deterministic unit tests. It does not provide authentication, TLS, persistence, atomic distributed transactions, rate limiting, or production-grade code delivery. These are mandatory before deployment.
