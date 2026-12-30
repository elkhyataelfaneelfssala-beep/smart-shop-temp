import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = json.loads((ROOT / 'docs/contracts/playlist-v1.schema.json').read_text())
SAMPLE = json.loads((ROOT / 'docs/contracts/sample-playlist-v1.json').read_text())

class PlaylistContractTests(unittest.TestCase):
    def test_sample_has_required_root_fields(self):
        self.assertTrue(set(SCHEMA['required']).issubset(SAMPLE))

    def test_sample_schema_version_and_identity(self):
        self.assertEqual(SAMPLE['schemaVersion'], 1)
        self.assertTrue(SAMPLE['shopId'])
        self.assertTrue(SAMPLE['screenId'])
        self.assertGreaterEqual(SAMPLE['revision'], 1)

    def test_each_item_has_supported_type_and_duration(self):
        allowed = {'product', 'image', 'video', 'announcement'}
        self.assertTrue(SAMPLE['items'])
        for item in SAMPLE['items']:
            self.assertIn(item['type'], allowed)
            self.assertGreaterEqual(item['durationSeconds'], 1)
            self.assertLessEqual(item['durationSeconds'], 3600)

    def test_no_unknown_item_fields(self):
        allowed = set(SCHEMA['properties']['items']['items']['properties'])
        for item in SAMPLE['items']:
            self.assertLessEqual(set(item), allowed)

if __name__ == '__main__':
    unittest.main()
