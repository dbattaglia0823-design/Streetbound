"""Regression coverage for recursive map art, sprite metadata, and path security."""
import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from project_asset_catalog import catalog, asset_id, building_file, resolve_asset


def fake_png(path, width=256, height=128):
    """The catalog only reads the 24-byte PNG header for dimensions."""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + b"\x00" * 8 +
                     struct.pack(">II", width, height) + b"\x00" * 16)


class MapAssetCatalogTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.base = self.root / "assets" / "Map Building Assets"

    def tearDown(self):
        self.tmp.cleanup()

    def test_original_waterfall_catalog_footprint(self):
        root=Path(__file__).resolve().parents[1]
        path="Map Building Assets/Nature/Rock Waterfall.webp"
        item=resolve_asset(path,asset_id(path),root)
        self.assertEqual(item["worldSize"],[10.5,13.05])
        self.assertEqual(item["collision"],"none")
        self.assertEqual(item["type"],"industrial_prop")
        self.assertIn(item["id"],{a["id"] for a in catalog(root)})
    def test_meetup_prop_catalog(self):
        root=Path(__file__).resolve().parents[1]
        entries=[a for a in catalog(root) if a.get("category")=="Underground Meetup"]
        self.assertEqual(len(entries),7)
        self.assertEqual(sum(a["collision"]=="none" for a in entries),2)
        self.assertTrue(all(a["worldSize"] and a["width"]>0 and a["height"]>0 for a in entries))

    def test_recursive_categories_and_collision(self):
        path = self.base / "Industrial" / "Cargo" / "red_container.png"
        fake_png(path)
        path.with_suffix(".asset.json").write_text(
            json.dumps({"worldSize": [12, 2.5], "collision": "solid"}),
            encoding="utf-8")
        ground = self.base / "Ground Decals" / "Skid Marks" / "rubber.png"
        fake_png(ground)
        result = catalog(self.root)
        self.assertEqual(len(result), 2)
        by_type = {a["type"]: a for a in result}
        self.assertEqual(by_type["industrial_prop"]["worldSize"], [12.0, 2.5])
        self.assertEqual(by_type["industrial_prop"]["collision"], "solid")
        self.assertEqual(by_type["ground_decal"]["collision"], "none")
        item = by_type["industrial_prop"]
        self.assertEqual(resolve_asset(item["path"], item["id"], self.root), item)

    def test_retired_sheets_never_enter_catalog(self):
        path = self.base / "Industrial" / "cargo.png"
        fake_png(path)
        path.with_suffix(".sheet.json").write_text(json.dumps({"grid":{"width":128,"height":128}}))
        self.assertEqual(catalog(self.root), [])
        with self.assertRaises(ValueError):
            resolve_asset("Map Building Assets/Industrial/cargo.png", asset_id("Map Building Assets/Industrial/cargo.png"), self.root)

    def test_reject_invalid_regions_and_path_traversal(self):
        path = self.base / "Industrial" / "barrels.png"
        fake_png(path)
        sheet = path.with_suffix(".sheet.json")
        sheet.write_text(json.dumps({"sprites": [
            {"name": "Overflow", "region": [250, 0, 25, 30]}
        ]}), encoding="utf-8")
        self.assertEqual(catalog(self.root), [])
        for relative in ("../config.png", "Map Building Assets/../config.png",
                         "Map Building Assets//a.png", "Buildings/../../secret.png"):
            with self.assertRaises(ValueError):
                building_file(relative, self.root)

    def test_moved_filename_resolves_to_canonical_location(self):
        old = "Map Building Assets/Buildings/Corner Shop.png"
        new = self.base / "Commercial" / "Downtown" / "Corner Shop.png"
        fake_png(new)
        item = resolve_asset(old, asset_id(old), self.root)
        relative = new.relative_to(self.root / "assets").as_posix()
        self.assertEqual(item["path"], relative)
        self.assertEqual(item["id"], asset_id(relative))
        self.assertEqual(resolve_asset(relative, item["id"], self.root), item)
        # A direct path wins even when another file has the same basename.
        duplicate = self.base / "Other" / "Corner Shop.png"
        fake_png(duplicate)
        self.assertEqual(building_file(relative, self.root), new.resolve())
        with self.assertRaisesRegex(ValueError, "multiple exact filename matches"):
            building_file(old, self.root)
        new.unlink()
        duplicate.unlink()
        with self.assertRaisesRegex(ValueError, "no exact filename match"):
            building_file(old, self.root)

    def test_legacy_buildings_remain_available(self):
        path = self.root / "assets" / "Buildings" / "House.png"
        fake_png(path)
        entry = catalog(self.root)[0]
        self.assertEqual(entry["type"], "house")
        self.assertEqual(entry["id"], asset_id("Buildings/House.png"))

    def test_sheet_directory_is_excluded_even_without_manifest(self):
        path = self.base / "Sprite Sheets" / "cargo.png"
        fake_png(path)
        self.assertEqual(catalog(self.root), [])
        with self.assertRaises(ValueError):
            building_file("Map Building Assets/Sprite Sheets/cargo.png", self.root)

    def test_modular_environment_bake(self):
        """Every reviewed object, including narrow props, follows the same transform."""
        from build_custom_test_world import make_archive
        import math
        root = Path(__file__).resolve().parents[1]
        kit = json.loads((root/"art-source/environment/kit.json").read_text())
        entries = {item["name"]:item for item in catalog(root) if "/Breakwater/" in item["path"]}
        self.assertEqual(set(entries), set(kit))
        doc = json.loads((root/"tests/fixtures/breakwater.world.json").read_text())
        doc["props"] = []
        for i, (name, (kind, w, h, key)) in enumerate(kit.items()):
            item = entries[name]
            self.assertEqual(item["type"], kind)
            self.assertEqual(item["worldSize"], [w,h])
            self.assertLess(abs(item["width"]/item["height"]*h/w-1), .025)
            self.assertEqual(item["collision"], "none" if key in ("tree","bush") else "solid")
            doc["props"].append(dict(id=f"prop-kit-{i}", name=name, type=kind,
                x=100+i%6*100, y=50+i//6*80, rotation=37, scale=1.25, scaleX=1.2, scaleY=.8,
                assetId=item["id"], assetPath=item["path"], assetSize=[w,h], assetCollision=item["collision"]))
        before = json.dumps(doc,sort_keys=True)
        archive = make_archive(doc)
        self.assertEqual(json.dumps(doc,sort_keys=True),before)
        self.assertEqual(len(archive["props"]),len(kit))
        for prop in archive["props"]:
            raw = doc["props"][int(prop["authoring_id"].split("-")[-1])]
            self.assertEqual(prop["asset_path"],raw["assetPath"])
            self.assertEqual(prop["solid"],raw["assetCollision"]=="solid")
            self.assertAlmostEqual(prop["angle"],math.radians(37))
            for value, size, factor in zip(prop["size"],raw["assetSize"],[1.5,1.0]):
                self.assertAlmostEqual(value,size*factor,delta=.001)

    def test_facade_preserves_rotated_legacy_geometry(self):
        from build_custom_test_world import make_archive
        from publish_custom_world import _production_checks
        root = Path(__file__).resolve().parents[1]
        doc = json.loads((root/"tests/fixtures/breakwater.world.json").read_text())
        path = "Map Building Assets/Buildings/City Buildings/Crown and Chip Casino.webp"
        facade = "Map Building Assets/Buildings/Breakwater/Glasshouse Exchange.webp"
        doc["props"] = [dict(id="prop-legacy", type="building", x=360, y=340, scale=1.3,
                             scaleX=.9, scaleY=1.2, rotation=37, drawOrder=4,
                             assetId=asset_id(path), assetPath=path, assetSize=[36,26], assetCollision="solid")]
        old = make_archive(doc)["props"][0]
        doc["props"][0]["facadePath"] = facade
        updated = make_archive(doc)
        self.assertEqual(updated["props"][0], dict(old, facade_path=facade))
        self.assertIn("res://assets/"+facade, _production_checks(doc,updated,root))
        doc["props"][0]["facadePath"] = facade.replace("Glasshouse Exchange","Quay House")
        with self.assertRaises(ValueError):
            make_archive(doc)

    def test_casino_catalog_and_baked_footprint(self):
        """The original overhead casino is an ordinary, solid project asset."""
        from build_custom_test_world import make_archive
        import math

        root = Path(__file__).resolve().parents[1]
        relative = "Map Building Assets/Buildings/City Buildings/Crown and Chip Casino.webp"
        asset = resolve_asset(relative, asset_id(relative), root)
        self.assertEqual(asset["name"], "Crown and Chip Casino")
        self.assertEqual(asset["type"], "building")
        self.assertEqual(asset["collision"], "solid")
        self.assertEqual(asset["worldSize"], [36, 26])
        self.assertAlmostEqual(asset["width"] / asset["height"], 36 / 26, places=2)
        self.assertIn(asset["id"], {entry["id"] for entry in catalog(root)})
        prop = dict(id="prop-casino-fixture", type=asset["type"], name=asset["name"],
                    x=500, y=500, scale=1.5, scaleX=1.2, scaleY=.8, rotation=90,
                    assetId=asset["id"], assetPath=asset["path"],
                    assetSize=asset["worldSize"], assetCollision=asset["collision"])
        doc = {
            "format": "gdt.racing-world", "version": 2, "customMap": True,
            "name": "Casino asset test", "world": {"width": 1000, "height": 1000,
                "base": "grass", "seed": 21},
            "roads": [{"id": "road-0", "name": "Test Street", "roadClass": "city",
                "surface": "asphalt", "width": 12, "lanes": 2,
                "points": [{"x": 100, "y": 400}, {"x": 900, "y": 400}]}],
            "regions": [], "props": [prop], "assets": [], "races": [],
            "markers": [{"id": "marker-0", "type": "player_spawn",
                         "x": 250, "y": 400, "rotation": 90}],
        }
        before = json.dumps(doc, sort_keys=True)
        archive = make_archive(doc)
        self.assertEqual(json.dumps(doc, sort_keys=True), before)
        baked = next(p for p in archive["props"] if p.get("authoring_id") == prop["id"])
        self.assertTrue(baked["solid"])
        self.assertEqual(baked["asset_path"], relative)
        self.assertEqual(baked["size"], [64.8, 31.2])
        self.assertAlmostEqual(baked["angle"], math.pi / 2)

    def test_shipped_map_library_uses_standalone_art(self):
        root = Path(__file__).resolve().parents[1]
        base = root / 'assets' / 'Map Building Assets'
        removed = base / 'Sprite Sheets'
        self.assertFalse(any(p.is_file() for p in removed.rglob('*')))
        entries = catalog(root)
        self.assertTrue(any(p['path'].startswith('Map Building Assets/') for p in entries))
        self.assertFalse(any('/Sprite Sheets/' in p['path'] for p in entries))
        self.assertFalse(any(p.get('region') for p in entries))
        for path in (root / 'map-editor' / 'maps').glob('*.world.json'):
            doc = json.loads(path.read_text(encoding='utf-8'))
            for prop in doc.get('props', []):
                self.assertNotIn('/Sprite Sheets/', prop.get('assetPath', ''))
                self.assertFalse(prop.get('assetRegion'), f'{path.name}: {prop.get("id")} references a sheet')


if __name__ == "__main__":
    unittest.main()
