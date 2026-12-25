import unittest
from datetime import date, time, datetime, timezone
from content_scheduler import Campaign, ScheduleError, select_campaign

class SchedulerTests(unittest.TestCase):
    def setUp(self):
        self.base = dict(campaign_id='weekday-sale', playlist_id='sale-list',
            weekdays=frozenset({0,1,2,3,4}), start_time=time(9), end_time=time(17),
            effective_from=date(2026,1,1), effective_until=date(2026,12,31))

    def test_select_inside_window(self):
        c = Campaign(**self.base)
        self.assertEqual(select_campaign([c], datetime(2026,12,25,10)).campaign_id, c.campaign_id)

    def test_end_boundary_is_exclusive(self):
        c = Campaign(**self.base)
        self.assertIsNone(select_campaign([c], datetime(2026,12,25,17)))

    def test_weekday_filter(self):
        c = Campaign(**self.base)
        self.assertIsNone(select_campaign([c], datetime(2026,12,26,10)))

    def test_effective_date_filter(self):
        c = Campaign(**self.base)
        self.assertIsNone(select_campaign([c], datetime(2027,1,1,10)))

    def test_disabled_campaign_ignored(self):
        c = Campaign(**(self.base | {'enabled': False}))
        self.assertIsNone(select_campaign([c], datetime(2026,12,25,10)))

    def test_priority_wins(self):
        low = Campaign(**self.base)
        high = Campaign(**(self.base | {'campaign_id':'vip', 'priority':10}))
        self.assertEqual(select_campaign([low, high], datetime(2026,12,25,10)).campaign_id, 'vip')

    def test_tie_break_is_deterministic(self):
        a = Campaign(**self.base)
        b = Campaign(**(self.base | {'campaign_id':'aaa'}))
        self.assertEqual(select_campaign([a,b], datetime(2026,12,25,10)).campaign_id, 'aaa')

    def test_no_match(self):
        self.assertIsNone(select_campaign([], datetime(2026,12,25,10)))

    def test_reject_overnight_window(self):
        with self.assertRaises(ScheduleError):
            Campaign(**(self.base | {'start_time':time(22), 'end_time':time(6)})).validate()

    def test_reject_aware_datetime(self):
        c = Campaign(**self.base)
        with self.assertRaises(ScheduleError):
            c.active_at(datetime(2026,12,25,10,tzinfo=timezone.utc))

    def test_invalid_weekday_rejected(self):
        with self.assertRaises(ScheduleError):
            Campaign(**(self.base | {'weekdays':frozenset({7})})).validate()

    def test_invalid_date_range_rejected(self):
        with self.assertRaises(ScheduleError):
            Campaign(**(self.base | {'effective_from':date(2027,1,1), 'effective_until':date(2026,1,1)})).validate()

if __name__ == '__main__':
    unittest.main()
