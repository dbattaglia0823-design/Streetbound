"""Bake a deterministic, test-only district for original/reviewed art A/B.

The user-authored Testing Map intentionally has no legacy procedural props.
Use the production road/terrain compiler and explicit source art identities,
then add representative runtime-generated prop records without authoring
markers. Never modify a published source, package, pointer, or user profile.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from build_custom_test_world import make_archive
from project_asset_catalog import resolve_asset, asset_id

YARD = "Map Building Assets/"
BOX = YARD + "Shipping Containers/"
FINISHES = ("Blue", "Green", "Orange", "Grey", "White", "Red", "Yellow", "Purple")


def build():
    def prop(path, kind, xy, size, collision="solid", rotation=0):
        asset = resolve_asset(path, asset_id(path), ROOT)
        assert asset["type"] == kind, (path, asset["type"], kind)
        return {
            "id": "prop-art-" + str(len(authored)),
            "type": kind, "name": Path(path).stem,
            "x": xy[0], "y": xy[1], "rotation": rotation, "scale": 1.0,
            "assetPath": path, "assetId": asset["id"], "assetSize": size,
            "assetCollision": collision,
        }

    authored = []
    for index, paint in enumerate(FINISHES):
        authored.append(prop(BOX+paint+" Shipping Container.png", "industrial_prop",
                             (440+index%4*24, 455+index//4*22), [12, 4],
                             rotation=15 if index%2 else 0))
    for path, xy, size in (
        ("Industrial Cargo/Semi-Truck Trailer.png", (440, 505), [13, 4.3]),
        ("Industrial Cargo/Pallets.png", (468, 505), [3, 2]),
        ("Nature/OakTree.png", (490, 505), [7, 7]),
        ("Nature/Bush2.png", (511, 505), [3, 3]),
        ("Nature/Bush4.png", (527, 505), [3, 3]),
    ):
        full = YARD+path
        asset = resolve_asset(full, asset_id(full), ROOT)
        authored.append(prop(full, asset["type"], xy, size, asset["collision"], 23))

    doc = {
        "format": "gdt.racing-world", "version": 2, "customMap": True,
        "name": "Art review fixture (QA only)",
        "world": {"width": 1000, "height": 900, "base": "grass", "seed": 614},
        "roads": [{
            "id": "road-0", "name": "Review Street", "roadClass": "city",
            "surface": "asphalt", "width": 14, "lanes": 2, "markings": True,
            "smooth": False, "points": [{"x": 160, "y": 400}, {"x": 840, "y": 400}],
        }],
        "regions": [], "props": authored,
        "markers": [{"id": "marker-1", "name": "Review spawn", "type": "player_spawn",
                     "x": 500, "y": 402, "rotation": 90, "properties": {}}],
        "assets": [], "races": [],
    }
    archive = make_archive(doc)

    def generated(kind, p, size, color, seed, solid, radius=0, angle=0):
        # The streamed renderer's actual procedural records carry no source
        # authoring identity. Deliberately test only this documented route.
        record = {"kind": kind, "p": list(p), "size": list(size),
                  "angle": angle, "color": color, "seed": seed,
                  "solid": solid, "radius": radius, "asset_kind": kind}
        index = len(archive["props"])
        archive["props"].append(record)
        chunk = archive["chunk_size"]
        key = f"{int(p[0]//chunk)},{int(p[1]//chunk)}"
        archive["chunks"].setdefault(
            key, dict(segments=[], props=[], walls=[], junctions=[], terrain=[],
                      relief=[], rails=[], mountains=[], bridges=[]))["props"].append(index)

    generated("warehouse", (500, 375), [25, 19], "a5a199", 24, True)
    generated("tree", (474, 375), [8, 8], "65944e", 20, True, 2.1)
    generated("tree", (526, 375), [8, 8], "65944e", 21, True, 2.1)
    generated("pine", (450, 375), [7, 7], "446439", 22, True, 1.8)
    generated("pine", (550, 375), [7, 7], "446439", 23, True, 1.8)
    generated("rock", (472, 350), [5.4, 4.0], "c3c1ab", 30, True)
    generated("lamp", (500, 415), [1, 1], "d4c6a5", 31, False)
    generated("planter", (483, 415), [3, 3], "7b9a73", 32, False)
    generated("garden", (517, 415), [8, 3], "91aa7c", 33, False)
    for i, seed in enumerate((6, 8, 9, 16, 18, 19, 26, 28)):
        generated("parked_car", (220+i*12, 418), [2.8, 5.6], "bdb9a7",
                  seed, True, angle=0.25)
    archive["stats"]["props"] = len(archive["props"])
    assert archive["editor_custom_test_drive"] and len(archive["roads"]) == 1
    assert len(archive["props"]) == len(authored) + 17
    return archive


if __name__ == "__main__":
    output = ROOT / ".runtime/art-review-fixture.stream.json"
    output.parent.mkdir(exist_ok=True)
    archive = build()
    output.write_text(json.dumps(archive, sort_keys=True, separators=(",", ":"))+"\n")
    print("ART REVIEW FIXTURE PASS", len(archive["props"]), "props", len(archive["roads"]), "road")
