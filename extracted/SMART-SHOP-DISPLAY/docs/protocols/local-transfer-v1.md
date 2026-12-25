# Local media transfer protocol v1 (design + reference implementation)

## Purpose
Transfer media from the owner's phone to a paired TV player over the same trusted local Wi-Fi network. Internet access is not required for this local path. Bluetooth remains available for discovery/pairing and compatible control, but is not used to stream video.

## Roles
- Mobile controller: selects media and sends a transfer manifest plus file bytes.
- TV player: exposes a temporary local receiver only while the owner starts a transfer.
- Cloud services: optional coordination/sync; never required for a same-LAN transfer.

## Required safeguards
1. Pair the TV using a short-lived, single-use pairing token obtained through an authenticated flow. Do not use a permanent PIN.
2. After pairing, issue a revocable device credential. Authenticate every transfer request; bind it to `shopId` and `screenId`.
3. Accept only a manifest whose `shopId` and `screenId` match the paired device.
4. Use opaque media IDs for filenames. Reject path separators, `..`, absolute paths, duplicate IDs, unknown MIME types, and files above configured limits.
5. Stream each file into a staging directory; enforce byte limits while receiving and verify SHA-256 before marking it ready.
6. Do not change the active playlist until every referenced asset is present and verified. Commit by atomic pointer/metadata swap; preserve the previous active revision on any failure.
7. Use TLS where platform support permits. On a trusted LAN without TLS, require an authenticated session key and a short transfer window; never expose the receiver on public interfaces.
8. Stop the receiver after the transfer window and provide a user-visible disconnect/revoke control.

## Suggested API shape
- `POST /v1/transfers` — create a transfer session with a signed, short-lived authorization.
- `PUT /v1/transfers/{transferId}/assets/{assetId}` — upload one asset; server streams and hashes bytes.
- `POST /v1/transfers/{transferId}/commit` — validate playlist references and atomically activate the new revision.
- `DELETE /v1/transfers/{transferId}` — cancel and discard staging data.

The endpoints above are a contract proposal, not a deployed network service. Production implementation must add rate limits, replay protection, authorization tests, and platform-specific network permission handling.

## Bluetooth boundary
Bluetooth may assist device discovery, initial proximity checks, or compatible remote-control commands. It is not a media transport for video. Video and large images use Wi-Fi; HDMI is the TV Box's physical video output to the display.
