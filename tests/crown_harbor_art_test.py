"""Verify real original Crown Harbor art registry and bake a disposable native fixture."""
import argparse
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from project_asset_catalog import catalog, asset_id, resolve_asset
from build_custom_test_world import build_file

MANIFEST = ROOT / "assets/Map Building Assets/Harbor/Crown Harbor/ART_SOURCE.json"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    source = json.loads(MANIFEST.read_text())
    expected = source["assets"]
    assert len(expected) == 6 and len({p["projectId"] for p in expected}) == 6
    rows = {p["path"]: p for p in catalog()}
    positions = [(205, 220), (260, 220), (335, 240), (510, 470), (400, 340), (465, 340)]
    doc = json.loads((ROOT / "tests/fixtures/road-elevation.world.json").read_text())
    doc.update(name="Crown Harbor original art fixture", roads=doc["roads"][:1],
               races=[], props=[], assets=[], regions=[{
                   "id": "region-art-water", "name": "Fixture marina water", "biome": "ocean",
                   "points": [{"x": 480, "y": 430}, {"x": 650, "y": 430},
                              {"x": 650, "y": 560}, {"x": 480, "y": 560}]}])
    for i, (item, (x, y)) in enumerate(zip(expected, positions)):
        path = item["path"]
        actual = ROOT / "assets" / path
        assert hashlib.sha256(actual.read_bytes()).hexdigest() == item["sha256"], path
        assert asset_id(path) == item["projectId"], path
        entry = rows[path]
        assert resolve_asset(path, entry["id"])["id"] == item["projectId"], path
        assert entry["type"] == item["type"] and entry["collision"] == item["collision"], path
        assert [entry["width"], entry["height"]] == item["pixelSize"], path
        assert entry["worldSize"] == item["worldSize"] and not entry.get("pausedArt", False), path
        assert abs(entry["width"]/entry["height"] / (entry["worldSize"][0]/entry["worldSize"][1])-1) < .012, path
        doc["props"].append({"id": f"prop-crown-art-{i}", "name": Path(path).stem,
                             "type": entry["type"], "x": x, "y": y, "rotation": 0, "scale": 1.0,
                             "assetId": entry["id"], "assetPath": path,
                             "assetSize": entry["worldSize"], "assetCollision": entry["collision"]})
        print("PASS", Path(path).stem, entry["worldSize"], entry["collision"], entry["id"])
    args.output.parent.mkdir(parents=True, exist_ok=True)
    fixture = args.output.with_suffix(".source.json")
    fixture.write_text(json.dumps(doc, indent=2))
    archive = build_file(fixture, args.output)
    by_id = {p.get("authoring_id"): p for p in archive["props"] if p.get("authoring_id")}
    assert len(by_id) == len(expected)
    for i, item in enumerate(expected):
        p = by_id[f"prop-crown-art-{i}"]
        assert p["asset_path"] == item["path"] and p["asset_id"] == item["projectId"], p
        assert p["size"] == item["worldSize"] and bool(p["solid"]) == (item["collision"]=="solid"), p
        assert p.get("asset_region", []) == [], p
    print("CROWN HARBOR ART BROWSER AND BAKE: PASS")


if __name__ == "__main__":
    main()
