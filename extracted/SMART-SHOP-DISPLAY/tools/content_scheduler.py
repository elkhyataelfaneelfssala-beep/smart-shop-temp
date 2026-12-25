#!/usr/bin/env python3
"""Deterministic reference scheduler for time-based display campaigns.

This is an in-memory domain model, not a production scheduler. All times passed
by callers must already be localized to the shop's configured timezone.
"""
from __future__ import annotations
from dataclasses import dataclass
from datetime import date, time, datetime
from typing import Iterable

class ScheduleError(ValueError):
    pass

@dataclass(frozen=True)
class Campaign:
    campaign_id: str
    playlist_id: str
    weekdays: frozenset[int]  # Monday=0 ... Sunday=6
    start_time: time
    end_time: time
    effective_from: date
    effective_until: date
    priority: int = 0
    enabled: bool = True

    def validate(self) -> None:
        for value, label in ((self.campaign_id, "campaign_id"), (self.playlist_id, "playlist_id")):
            if not isinstance(value, str) or not value.strip() or len(value) > 128:
                raise ScheduleError(f"{label} must be a non-empty string up to 128 chars")
        if not isinstance(self.weekdays, frozenset) or not self.weekdays or any(
            isinstance(day, bool) or not isinstance(day, int) or day not in range(7)
            for day in self.weekdays
        ):
            raise ScheduleError("weekdays must be a non-empty set of integers 0..6")
        if not isinstance(self.start_time, time) or not isinstance(self.end_time, time):
            raise ScheduleError("start_time and end_time must be local time values")
        if self.start_time >= self.end_time:
            raise ScheduleError("overnight or zero-length campaigns are not supported")
        if not isinstance(self.effective_from, date) or not isinstance(self.effective_until, date):
            raise ScheduleError("effective dates are required")
        if self.effective_from > self.effective_until:
            raise ScheduleError("effective_from must not be after effective_until")
        if isinstance(self.priority, bool) or not isinstance(self.priority, int) or not -1000 <= self.priority <= 1000:
            raise ScheduleError("priority must be an integer between -1000 and 1000")
        if not isinstance(self.enabled, bool):
            raise ScheduleError("enabled must be boolean")

    def active_at(self, local_dt: datetime) -> bool:
        self.validate()
        if local_dt.tzinfo is not None:
            raise ScheduleError("pass a timezone-local naive datetime; timezone conversion belongs to caller")
        return (
            self.enabled
            and self.effective_from <= local_dt.date() <= self.effective_until
            and local_dt.weekday() in self.weekdays
            and self.start_time <= local_dt.time() < self.end_time
        )

def select_campaign(campaigns: Iterable[Campaign], local_dt: datetime) -> Campaign | None:
    """Select highest priority; tie-break by campaign_id for deterministic output."""
    if not isinstance(local_dt, datetime):
        raise ScheduleError("local_dt must be a datetime")
    active = [campaign for campaign in campaigns if campaign.active_at(local_dt)]
    if not active:
        return None
    return sorted(active, key=lambda c: (-c.priority, c.campaign_id))[0]
