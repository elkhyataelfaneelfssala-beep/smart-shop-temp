#!/usr/bin/env python3
import unittest
from enrollment_reference import EnrollmentError, EnrollmentRegistry

class FakeClock:
    def __init__(self): self.now = 1000.0
    def __call__(self): return self.now

class EnrollmentTests(unittest.TestCase):
    def setUp(self):
        self.clock = FakeClock()
        self.registry = EnrollmentRegistry(clock=self.clock)
        self.code = self.registry.issue(shop_id="shop_1", branch_id="branch_1", screen_id="screen_1", ttl_seconds=60)

    def test_code_binds_device_to_correct_tenant_and_screen(self):
        binding = self.registry.redeem(code=self.code, device_id="tv_01")
        self.assertEqual((binding.shop_id, binding.branch_id, binding.screen_id), ("shop_1", "branch_1", "screen_1"))

    def test_code_is_single_use(self):
        self.registry.redeem(code=self.code, device_id="tv_01")
        with self.assertRaises(EnrollmentError): self.registry.redeem(code=self.code, device_id="tv_02")

    def test_expired_code_is_rejected(self):
        self.clock.now += 60
        with self.assertRaises(EnrollmentError): self.registry.redeem(code=self.code, device_id="tv_01")

    def test_device_cannot_be_enrolled_twice(self):
        self.registry.redeem(code=self.code, device_id="tv_01")
        second = self.registry.issue(shop_id="shop_1", branch_id="branch_1", screen_id="screen_2")
        with self.assertRaises(EnrollmentError): self.registry.redeem(code=second, device_id="tv_01")

    def test_invalid_ttl_rejected(self):
        with self.assertRaises(EnrollmentError): self.registry.issue(shop_id="s", branch_id="b", screen_id="x", ttl_seconds=10)

    def test_invalid_code_format_rejected(self):
        with self.assertRaises(EnrollmentError): self.registry.redeem(code="12ab", device_id="tv_01")

if __name__ == "__main__": unittest.main(verbosity=2)
