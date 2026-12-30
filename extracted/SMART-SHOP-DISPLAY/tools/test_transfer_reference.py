#!/usr/bin/env python3
import hashlib
import tempfile
import unittest
from pathlib import Path
from transfer_reference import TransferError, safe_staging_path, validate_asset, verify_bytes

class TransferReferenceTests(unittest.TestCase):
    def setUp(self):
        self.payload = b"sample-media-bytes"
        self.asset = {"id":"asset_01", "mimeType":"image/jpeg", "sizeBytes":len(self.payload), "sha256":hashlib.sha256(self.payload).hexdigest()}

    def test_valid_asset(self):
        validate_asset(self.asset)
        verify_bytes(self.asset, self.payload)

    def test_reject_path_traversal(self):
        bad = dict(self.asset, id="../escape")
        with self.assertRaises(TransferError): validate_asset(bad)

    def test_reject_unsupported_mime(self):
        bad = dict(self.asset, mimeType="application/x-executable")
        with self.assertRaises(TransferError): validate_asset(bad)

    def test_reject_size_mismatch(self):
        with self.assertRaises(TransferError): verify_bytes(self.asset, self.payload + b"x")

    def test_reject_hash_mismatch(self):
        bad = dict(self.asset, sha256="0" * 64)
        with self.assertRaises(TransferError): verify_bytes(bad, self.payload)

    def test_reject_oversize(self):
        bad = dict(self.asset, sizeBytes=1001)
        with self.assertRaises(TransferError): validate_asset(bad, max_bytes=1000)

    def test_staging_path_is_confined(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = safe_staging_path(Path(tmp), "asset_01")
            self.assertEqual(path.parent, Path(tmp).resolve())
            with self.assertRaises(TransferError): safe_staging_path(Path(tmp), "../../bad")

if __name__ == "__main__":
    unittest.main(verbosity=2)
