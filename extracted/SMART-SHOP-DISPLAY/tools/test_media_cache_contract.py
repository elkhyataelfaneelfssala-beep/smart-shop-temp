#!/usr/bin/env python3
"""Standard-library checks for the v2.2 media manifest contract."""
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCHEMA_PATH = ROOT / "docs/contracts/media-cache-manifest-v1.schema.json"
SAMPLE_PATH = ROOT / "docs/contracts/sample-media-cache-manifest-v1.json"

class MediaCacheContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        cls.sample = json.loads(SAMPLE_PATH.read_text(encoding="utf-8"))

    def test_schema_is_draft_2020_12_and_closed(self):
        self.assertEqual(self.schema["$schema"], "https://json-schema.org/draft/2020-12/schema")
        self.assertEqual(self.schema["type"], "object")
        self.assertFalse(self.schema["additionalProperties"])
        self.assertIn("assets", self.schema["required"])

    def test_limits_are_explicit(self):
        asset = self.schema["properties"]["assets"]["items"]["properties"]
        self.assertEqual(asset["size_bytes"]["maximum"], 104857600)
        self.assertEqual(asset["duration_seconds"]["maximum"], 55)
        self.assertEqual(self.schema["properties"]["schema_version"]["const"], "1.0")

    def test_mime_extension_pairs_are_declared(self):
        item = self.schema["properties"]["assets"]["items"]
        pairs = item["allOf"][-1]["oneOf"]
        declared = set()
        for pair in pairs:
            p = pair["properties"]
            mime = p["mime_type"]["const"]
            ext_rule = p["extension"]
            if "const" in ext_rule:
                exts = {ext_rule["const"]}
            else:
                exts = set(ext_rule["enum"])
            declared.update((mime, ext) for ext in exts)
        self.assertEqual(declared, {
            ("image/jpeg", ".jpg"), ("image/jpeg", ".jpeg"),
            ("image/png", ".png"), ("image/webp", ".webp"),
            ("video/mp4", ".mp4"), ("audio/mpeg", ".mp3"),
            ("audio/mp4", ".m4a"),
        })

    def test_sample_manifest_required_fields_and_two_assets(self):
        required = set(self.schema["required"])
        self.assertTrue(required.issubset(self.sample))
        self.assertEqual(self.sample["schema_version"], "1.0")
        self.assertEqual(len(self.sample["assets"]), 2)
        self.assertEqual(len({a["asset_id"] for a in self.sample["assets"]}), 2)

    def test_sample_asset_sizes_hashes_and_dates(self):
        for asset in self.sample["assets"]:
            self.assertGreaterEqual(asset["size_bytes"], 1)
            self.assertLessEqual(asset["size_bytes"], 104857600)
            self.assertRegex(asset["sha256"], r"^[A-Fa-f0-9]{64}$")
            self.assertTrue(asset["expires_at"].endswith("Z") or "+" in asset["expires_at"])
        video = next(a for a in self.sample["assets"] if a["mime_type"] == "video/mp4")
        self.assertGreater(video["duration_seconds"], 0)
        self.assertLessEqual(video["duration_seconds"], 55)

    def test_video_duration_is_conditionally_required(self):
        rule = self.schema["properties"]["assets"]["items"]["allOf"][0]
        self.assertIn("duration_seconds", rule["then"]["required"])

    def test_dimensions_must_be_paired(self):
        rules = self.schema["properties"]["assets"]["items"]["allOf"]
        self.assertTrue(any("height" in r.get("then", {}).get("required", []) for r in rules))
        self.assertTrue(any("width" in r.get("then", {}).get("required", []) for r in rules))

    def test_asset_id_uniqueness_is_documented(self):
        protocol = (ROOT / "docs/protocols/media-cache-v1.md").read_text(encoding="utf-8")
        self.assertIn("Asset IDs must be unique", protocol)
        self.assertIn("explicitly", protocol)

if __name__ == "__main__":
    unittest.main()
