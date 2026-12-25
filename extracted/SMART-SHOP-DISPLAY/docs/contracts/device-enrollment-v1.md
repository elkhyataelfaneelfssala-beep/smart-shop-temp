# Device enrollment contract — draft v1

## Goal
Pair a TV player with exactly one shop/branch using a short-lived, single-use QR enrollment token. The QR must not contain owner credentials or long-lived Firebase secrets.

## Proposed lifecycle
1. An authenticated shop administrator requests an enrollment token for a selected shop and branch.
2. Backend creates a cryptographically random token record with `shopId`, `branchId`, `createdAt`, `expiresAt`, `usedAt = null`, and a hashed token value.
3. TV player scans QR and submits token over TLS.
4. Backend validates expiry and unused state, atomically marks it used, and issues a device-scoped credential with minimal permissions.
5. Player stores device credential using platform-protected storage and fetches only its assigned display configuration.

## Required safeguards
- Token is single-use and short-lived (initial proposed TTL: 5 minutes; confirm through security review).
- Never place Firebase service-account credentials or shop-admin tokens in the TV app.
- Enforce shop/branch ownership server-side; never trust client-supplied `shopId` alone.
- Support device revocation and credential rotation.
- Rate-limit enrollment attempts and audit successful/failed attempts.
- QR payload contains only the opaque enrollment token and protocol version.

## Not implemented
This document is a contract draft. No token issuer, backend endpoint, QR scanner, credential storage or enrollment test has been implemented.
