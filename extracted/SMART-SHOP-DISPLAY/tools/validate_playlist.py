#!/usr/bin/env python3
"""Dependency-free sanity validator for the v1 playlist contract sample."""
import json, sys
from datetime import datetime
from pathlib import Path

path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parents[1] / "docs/contracts/sample-playlist-v1.json"
data = json.loads(path.read_text(encoding="utf-8"))
required = {"schemaVersion", "shopId", "screenId", "revision", "generatedAt", "items"}
assert set(data) == required, f"root keys mismatch: {set(data) ^ required}"
assert data["schemaVersion"] == 1 and data["revision"] >= 1
assert data["shopId"] and data["screenId"]
datetime.fromisoformat(data["generatedAt"].replace("Z", "+00:00"))
assert isinstance(data["items"], list)
for item in data["items"]:
    assert {"id", "type", "durationSeconds"}.issubset(item)
    assert item["type"] in {"product", "image", "video", "announcement"}
    assert isinstance(item["durationSeconds"], int) and 1 <= item["durationSeconds"] <= 3600
    if "price" in item: assert isinstance(item["price"], (int, float)) and item["price"] >= 0
    if "promoPrice" in item: assert isinstance(item["promoPrice"], (int, float)) and item["promoPrice"] >= 0
print(f"PASS: playlist revision {data['revision']}; {len(data['items'])} items")
