# SMART SHOP DISPLAY — v2.0

## Scope: deterministic content scheduling reference model

Added `tools/content_scheduler.py` to select a scheduled campaign using:
- shop-local weekday and time window;
- inclusive effective start/end dates;
- enabled/disabled campaign state;
- explicit priority, with deterministic campaign-ID tie-breaking;
- exclusive end-time boundary to avoid overlapping adjacent slots.

Overnight schedules are deliberately rejected in this version. The caller must convert an aware timestamp into the shop's configured IANA timezone before passing a local naive datetime. Production implementation must store the timezone identifier per shop and use a timezone-aware library; it must not rely on the TV device's arbitrary timezone.

## Verification

Run from repository root:

```bash
python -m unittest discover -s tools -p 'test_*.py' -v
```

The scheduler tests cover active windows, end boundaries, weekdays, effective dates, disabled campaigns, priority, deterministic ties, no-match behavior, invalid overnight windows, timezone-aware input rejection, invalid weekdays and invalid date ranges.

## Important limitations

This is an in-memory reference model only. It does not yet deliver schedules through Firebase, update Flutter screens, synchronize TV clocks, or run on a physical display. A production scheduler must define daylight-saving transitions, offline expiry behavior, trusted server time, campaign audit history, and atomic playlist activation. Expired promotions must never be extended merely because a device is offline.
