#!/usr/bin/env python3
"""In-memory reference model for one-time TV-device enrollment.

This is a testable domain model only. Production deployment requires a trusted
backend, authenticated shop users, rate limiting, durable storage and TLS.
"""
from __future__ import annotations
import hashlib
import secrets
import time
from dataclasses import dataclass
from typing import Callable

class EnrollmentError(ValueError):
    pass

@dataclass(frozen=True)
class EnrollmentCode:
    code_hash: str
    shop_id: str
    branch_id: str
    screen_id: str
    expires_at: float
    consumed: bool = False

@dataclass(frozen=True)
class DeviceBinding:
    device_id: str
    shop_id: str
    branch_id: str
    screen_id: str
    enrolled_at: float

class EnrollmentRegistry:
    def __init__(self, *, clock: Callable[[], float] = time.time):
        self._clock = clock
        self._codes: dict[str, EnrollmentCode] = {}
        self._devices: dict[str, DeviceBinding] = {}

    @staticmethod
    def _digest(code: str) -> str:
        return hashlib.sha256(code.encode("utf-8")).hexdigest()

    def issue(self, *, shop_id: str, branch_id: str, screen_id: str, ttl_seconds: int = 180) -> str:
        for value in (shop_id, branch_id, screen_id):
            if not isinstance(value, str) or not value.strip() or len(value) > 128:
                raise EnrollmentError("invalid shop, branch or screen identifier")
        if isinstance(ttl_seconds, bool) or not isinstance(ttl_seconds, int) or not 30 <= ttl_seconds <= 600:
            raise EnrollmentError("TTL must be between 30 and 600 seconds")
        code = f"{secrets.randbelow(1_000_000):06d}"
        digest = self._digest(code)
        # Avoid collisions in the in-memory reference registry.
        while digest in self._codes:
            code = f"{secrets.randbelow(1_000_000):06d}"
            digest = self._digest(code)
        self._codes[digest] = EnrollmentCode(digest, shop_id, branch_id, screen_id, self._clock() + ttl_seconds)
        return code

    def redeem(self, *, code: str, device_id: str) -> DeviceBinding:
        if not isinstance(code, str) or len(code) != 6 or not code.isdigit():
            raise EnrollmentError("invalid enrollment code")
        if not isinstance(device_id, str) or not device_id.strip() or len(device_id) > 128:
            raise EnrollmentError("invalid device identifier")
        digest = self._digest(code)
        record = self._codes.get(digest)
        if record is None:
            raise EnrollmentError("unknown or already-used code")
        if record.consumed:
            raise EnrollmentError("unknown or already-used code")
        if self._clock() >= record.expires_at:
            del self._codes[digest]
            raise EnrollmentError("enrollment code expired")
        if device_id in self._devices:
            raise EnrollmentError("device is already enrolled")
        # Consume before returning the binding: a code can never bind twice.
        self._codes[digest] = EnrollmentCode(record.code_hash, record.shop_id, record.branch_id,
                                              record.screen_id, record.expires_at, True)
        binding = DeviceBinding(device_id, record.shop_id, record.branch_id,
                                record.screen_id, self._clock())
        self._devices[device_id] = binding
        return binding

    def get_device(self, device_id: str) -> DeviceBinding | None:
        return self._devices.get(device_id)
