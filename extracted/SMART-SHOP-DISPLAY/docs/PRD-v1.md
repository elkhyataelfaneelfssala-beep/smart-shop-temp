# Product Requirements Document — v1.0

## 1. Product vision
SMART SHOP DISPLAY lets a shop owner manage promotional content from a mobile app and display it on one or more in-store televisions through a compatible Android TV device/player.

## 2. Target customers
Initial pilot: clothing shops. Future sectors: groceries, restaurants, cafés, pharmacies, electronics, footwear, furniture and other retail/service businesses.

## 3. Main user roles
- Shop owner: owns shop settings, screens, content and subscriptions.
- Shop manager/editor: manages permitted content and schedules.
- Display device: downloads and plays an assigned playlist; it must not receive owner credentials.
- Platform operator: support and platform-level administration with tightly controlled access.

## 4. Mobile app capabilities
- Create/manage shop profile, logo, contact details and branches.
- Create products with name, image/video, price and optional previous price/discount.
- Manage promotions, validity windows and scheduled campaigns.
- Upload/manage images and short videos subject to documented size, duration and codec limits.
- Select display templates: product showcase, offers, video, mixed smart display.
- Assign playlists to one screen, groups of screens or branches.
- Pair a display using a short-lived, single-use QR pairing code.
- View device status, last sync and content delivery status.
- Arabic, French and English interface; Arabic uses RTL layout.

## 5. TV player capabilities
- Pair securely with a shop and screen.
- Download assigned media and metadata.
- Verify downloaded media before activating a new playlist.
- Continue playing the last valid playlist when offline.
- Retain the previous valid playlist if a new download is incomplete or corrupt.
- Show device connectivity and last successful sync in diagnostics.
- Support Android TV / compatible Android TV Box; compatibility must be tested per device class.

## 6. Display content
Shop name/logo, products, product images, prices, discounts, contact details, social handles, images, videos, clock/date, optional weather/prayer-time widgets, scrolling announcements and QR codes.
External data widgets must show freshness/last-updated status. Prayer-time calculation method and shop location must be configured, not guessed.

## 7. Connectivity model
- Wi-Fi LAN: local control/sync when phone and player share a network, where supported.
- Wi-Fi: primary media transfer and local network communication.
- Bluetooth: discovery, pairing assistance and compatible low-bandwidth controls only; not video transport.
- Internet: cloud synchronization, authentication and external data services.
- HDMI: physical audio/video output from the Android TV device to the television.

## 8. Non-functional requirements
- Offline-first playback.
- Tenant isolation for every shop-owned resource.
- Least-privilege authorization.
- Resilient downloads with integrity checks.
- Accessible responsive mobile UI for phones and tablets.
- Observability for sync failures and player health.
- No secrets committed to source control.

## 9. Out of scope for initial foundation
Payments/subscriptions, public app-store release, guaranteed compatibility with every Smart TV, direct support for Tizen/webOS without dedicated clients, and production cloud deployment.

## 10. Acceptance criteria for MVP
1. An owner can create a shop and pair a compatible TV player securely.
2. Owner can publish a playlist containing images and supported video.
3. Player downloads and validates all assets before switching playlists.
4. Player continues the last valid playlist after internet loss and restart.
5. Updates synchronize after connectivity returns.
6. A user from Shop A cannot read or modify Shop B data.
7. Arabic/French/English language switching works, including RTL layout.
8. Tested device matrix and known limitations are documented.
