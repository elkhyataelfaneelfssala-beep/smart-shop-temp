import unittest
from screen_registry import ScreenRegistry, ScreenRegistryError

class Clock:
    def __init__(self): self.now = 1000.0
    def __call__(self): return self.now

class ScreenRegistryTests(unittest.TestCase):
    def setUp(self):
        self.clock = Clock()
        self.registry = ScreenRegistry(clock=self.clock)
        self.registry.register(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1", display_name="واجهة المحل")
        self.registry.register(shop_id="shop-a", branch_id="casablanca", screen_id="tv-2", display_name="داخل المحل")
        self.registry.register(shop_id="shop-a", branch_id="rabat", screen_id="tv-3", display_name="فرع الرباط")
        self.registry.register(shop_id="shop-b", branch_id="casablanca", screen_id="tv-1", display_name="محل آخر")

    def test_branch_listing_is_scoped(self):
        self.assertEqual([s.screen_id for s in self.registry.list_branch(shop_id="shop-a", branch_id="casablanca")], ["tv-1", "tv-2"])
    def test_cross_shop_lookup_rejected(self):
        with self.assertRaises(ScreenRegistryError):
            self.registry.get(shop_id="shop-b", branch_id="rabat", screen_id="tv-1")
    def test_duplicate_registration_rejected(self):
        with self.assertRaises(ScreenRegistryError):
            self.registry.register(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1", display_name="Duplicate")
    def test_assign_one_screen(self):
        result = self.registry.assign_playlist(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1", playlist_id="morning")
        self.assertEqual(result.active_playlist_id, "morning")
        self.assertIsNone(self.registry.get(shop_id="shop-a", branch_id="casablanca", screen_id="tv-2").active_playlist_id)
    def test_assign_entire_branch(self):
        result = self.registry.assign_branch_playlist(shop_id="shop-a", branch_id="casablanca", playlist_id="weekend")
        self.assertEqual(len(result), 2)
        self.assertTrue(all(s.active_playlist_id == "weekend" for s in result))
    def test_branch_assignment_aborts_if_one_disabled(self):
        self.registry.set_enabled(shop_id="shop-a", branch_id="casablanca", screen_id="tv-2", enabled=False)
        with self.assertRaises(ScreenRegistryError):
            self.registry.assign_branch_playlist(shop_id="shop-a", branch_id="casablanca", playlist_id="campaign")
        self.assertIsNone(self.registry.get(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1").active_playlist_id)
    def test_heartbeat_online_then_offline(self):
        self.registry.heartbeat(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1")
        self.assertEqual(self.registry.status(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1"), "online")
        self.clock.now += 121
        self.assertEqual(self.registry.status(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1"), "offline")
    def test_disabled_status(self):
        self.registry.set_enabled(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1", enabled=False)
        self.assertEqual(self.registry.status(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1"), "disabled")
    def test_invalid_playlist_rejected(self):
        with self.assertRaises(ScreenRegistryError):
            self.registry.assign_playlist(shop_id="shop-a", branch_id="casablanca", screen_id="tv-1", playlist_id=" ")
    def test_invalid_name_rejected(self):
        with self.assertRaises(ScreenRegistryError):
            self.registry.register(shop_id="shop-a", branch_id="casablanca", screen_id="tv-4", display_name=" ")

if __name__ == "__main__": unittest.main()
