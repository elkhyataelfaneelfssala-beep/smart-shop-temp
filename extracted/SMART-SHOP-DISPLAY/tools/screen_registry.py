#!/usr/bin/env python3
"""In-memory reference model for shop branches and multiple display screens.

Not a production backend: persistence, authenticated authorization, atomic
transactions and push delivery must be implemented before deployment.
"""
from __future__ import annotations
from dataclasses import dataclass, replace
from typing import Callable
import time

class ScreenRegistryError(ValueError):
    pass

@dataclass(frozen=True)
class Screen:
    shop_id: str
    branch_id: str
    screen_id: str
    display_name: str
    active_playlist_id: str | None = None
    last_seen_at: float | None = None
    enabled: bool = True

class ScreenRegistry:
    def __init__(self, *, clock: Callable[[], float] = time.time):
        self._clock = clock
        self._screens: dict[tuple[str, str, str], Screen] = {}

    @staticmethod
    def _key(shop_id: str, branch_id: str, screen_id: str) -> tuple[str, str, str]:
        values = (shop_id, branch_id, screen_id)
        if any(not isinstance(v, str) or not v.strip() or len(v) > 128 for v in values):
            raise ScreenRegistryError("shop, branch and screen IDs must be non-empty strings up to 128 chars")
        return values

    def register(self, *, shop_id: str, branch_id: str, screen_id: str, display_name: str) -> Screen:
        key = self._key(shop_id, branch_id, screen_id)
        if key in self._screens:
            raise ScreenRegistryError("screen already exists in this shop branch")
        if not isinstance(display_name, str) or not display_name.strip() or len(display_name.strip()) > 80:
            raise ScreenRegistryError("display name must be 1-80 characters")
        screen = Screen(*key, display_name.strip())
        self._screens[key] = screen
        return screen

    def get(self, *, shop_id: str, branch_id: str, screen_id: str) -> Screen:
        key = self._key(shop_id, branch_id, screen_id)
        try:
            return self._screens[key]
        except KeyError as exc:
            raise ScreenRegistryError("screen not found in the specified shop branch") from exc

    def assign_playlist(self, *, shop_id: str, branch_id: str, screen_id: str, playlist_id: str) -> Screen:
        if not isinstance(playlist_id, str) or not playlist_id.strip() or len(playlist_id) > 128:
            raise ScreenRegistryError("invalid playlist ID")
        current = self.get(shop_id=shop_id, branch_id=branch_id, screen_id=screen_id)
        if not current.enabled:
            raise ScreenRegistryError("disabled screen cannot receive assignments")
        updated = replace(current, active_playlist_id=playlist_id)
        self._screens[(shop_id, branch_id, screen_id)] = updated
        return updated

    def heartbeat(self, *, shop_id: str, branch_id: str, screen_id: str) -> Screen:
        current = self.get(shop_id=shop_id, branch_id=branch_id, screen_id=screen_id)
        updated = replace(current, last_seen_at=self._clock())
        self._screens[(shop_id, branch_id, screen_id)] = updated
        return updated

    def set_enabled(self, *, shop_id: str, branch_id: str, screen_id: str, enabled: bool) -> Screen:
        if not isinstance(enabled, bool):
            raise ScreenRegistryError("enabled must be boolean")
        current = self.get(shop_id=shop_id, branch_id=branch_id, screen_id=screen_id)
        updated = replace(current, enabled=enabled)
        self._screens[(shop_id, branch_id, screen_id)] = updated
        return updated

    def list_branch(self, *, shop_id: str, branch_id: str) -> list[Screen]:
        self._key(shop_id, branch_id, "_branch_scope_")
        return sorted((s for s in self._screens.values()
                       if s.shop_id == shop_id and s.branch_id == branch_id),
                      key=lambda s: s.screen_id)

    def assign_branch_playlist(self, *, shop_id: str, branch_id: str, playlist_id: str) -> list[Screen]:
        screens = self.list_branch(shop_id=shop_id, branch_id=branch_id)
        if not screens:
            raise ScreenRegistryError("branch has no registered screens")
        # Validate all targets first; disabled screens cause an all-or-nothing failure.
        if any(not s.enabled for s in screens):
            raise ScreenRegistryError("branch assignment aborted: at least one screen is disabled")
        if not isinstance(playlist_id, str) or not playlist_id.strip() or len(playlist_id) > 128:
            raise ScreenRegistryError("invalid playlist ID")
        updated = []
        for screen in screens:
            updated.append(self.assign_playlist(shop_id=shop_id, branch_id=branch_id,
                                                screen_id=screen.screen_id, playlist_id=playlist_id))
        return updated

    def status(self, *, shop_id: str, branch_id: str, screen_id: str, stale_after_seconds: int = 120) -> str:
        if isinstance(stale_after_seconds, bool) or not isinstance(stale_after_seconds, int) or stale_after_seconds < 1:
            raise ScreenRegistryError("stale threshold must be a positive integer")
        screen = self.get(shop_id=shop_id, branch_id=branch_id, screen_id=screen_id)
        if not screen.enabled:
            return "disabled"
        if screen.last_seen_at is None or self._clock() - screen.last_seen_at > stale_after_seconds:
            return "offline"
        return "online"
