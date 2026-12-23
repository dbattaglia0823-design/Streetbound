"""Check production-original visual routing and asset identity without baking a map."""
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from project_asset_catalog import catalog, resolve_asset, asset_id


class OriginalArtRouting(unittest.TestCase):
    def test_original_source_assets_and_static_browser_parity(self):
        data = json.loads((ROOT / "data/original_art_routes.json").read_text())
        self.assertEqual(data["format"], "streetbound.original-art-routing")
        routes = data["substitutions"]
        self.assertGreaterEqual(len(routes), 39)
        browser = (ROOT / "map-editor/original-art-routes.js").read_text().split("export const originalArtRoutes=", 1)[1]
        self.assertEqual(json.loads(browser.rstrip().rstrip(";")), {
            key: [route["path"], route["quarter_turns"]] for key, route in routes.items()
        })
        recipes = json.loads((ROOT / "art-source/environment/skyline.json").read_text())
        for name, recipe in recipes.items():
            path = next(key for key in routes if key.endswith("/Skyline/" + name + ".webp"))
            self.assertEqual(routes[path]["path"], "Map Building Assets/" + recipe[4])
            self.assertEqual(routes[path]["match"], "historical")
        for key, route in routes.items():
            self.assertTrue((ROOT / "assets" / key).is_file(), key)
            self.assertTrue((ROOT / "assets" / route["path"]).is_file(), route)
            self.assertTrue(route["path"].endswith(".png"), route)
            self.assertIn(route["quarter_turns"], (0, 1), route)
        for path in data["road_art_retained"]:
            self.assertTrue((ROOT / "assets" / path).is_file())
            self.assertNotIn(path, routes)

    def test_catalog_default_and_opt_in_preserve_authored_identity(self):
        before = (ROOT / "worlds/active-world.json").read_bytes()
        production = {a["path"]: a for a in catalog(ROOT)}
        reviewed = {a["path"]: a for a in catalog(ROOT, reviewed_preview=True)}
        self.assertEqual(production.keys(), reviewed.keys())
        for path, item in production.items():
            source = resolve_asset(path, asset_id(path), ROOT)
            for key in ("id", "path", "width", "height", "type", "collision"):
                self.assertEqual(item[key], source[key], path)
                self.assertEqual(item[key], reviewed[path][key], path)
            self.assertNotIn("preview", item)
        preview_data = json.loads((ROOT / "art-source/skyline/previews.json").read_text())
        self.assertEqual({path: item["preview"] for path, item in reviewed.items() if "preview" in item}, preview_data)
        routes = json.loads((ROOT / "data/original_art_routes.json").read_text())["substitutions"]
        for path, route in routes.items():
            self.assertTrue(production[path]["pausedArt"])
            self.assertEqual(production[path]["displayPath"], route["path"])
            self.assertEqual(production[path]["displayQuarterTurns"], route["quarter_turns"])
            self.assertNotIn("pausedArt", reviewed[path])
        self.assertEqual((ROOT / "worlds/active-world.json").read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
