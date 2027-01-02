"""Selected published source and synthetic urban clearance regressions."""
from pathlib import Path
import json
import math
import sys
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from build_custom_test_world import make_archive
from authored_markers import validate_markers
from publish_custom_world import _production_checks

from published_map_fixture import active_source,fixture_doc,road,bake,authored_road_records
BUILDING_SIZES={"house":(12,17),"building":(22,29),"garage":(20,21),
                "warehouse":(28,37),"gas_station":(18,17)}


class PublishedSource(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.doc=active_source()
        cls.archive=make_archive(cls.doc)

    def test_godot_whole_number_marker_priorities(self):
        marker={"id":"marker-priority","type":"traffic_spawn","name":"City Center traffic",
                "x":100,"y":100,"properties":{"traffic_weight":3.0}}
        for value in (1, 3.0, 10.0):
            marker["properties"]["traffic_weight"]=value
            self.assertEqual(len(validate_markers([marker],[],[],960,720)),1)
        for value in (0, 11, 3.5, True, "3", float("inf"), float("nan")):
            marker["properties"]["traffic_weight"]=value
            with self.assertRaisesRegex(ValueError,"marker-priority"):
                validate_markers([marker],[],[],960,720)
        # Regression through the production compiler, using the bundled map
        # and simulating Godot's JSON number representation.
        doc=json.loads(json.dumps(self.doc))
        for point in doc["markers"]:
            point.setdefault("properties",{})["traffic_weight"]=3.0
        archive=make_archive(doc)
        self.assertEqual(len(archive["editor_game_markers"]),len(doc["markers"]))

    def test_oversized_terrain_stays_editable_and_bakes_inside_world(self):
        doc=json.loads(json.dumps(self.doc))
        points=[{"x":-400,"y":-500},{"x":1400,"y":-500},{"x":1400,"y":1100},{"x":-400,"y":1100}]
        doc["regions"].append({"id":"region-999","name":"Oversized ground","biome":"grass","elevation":0,"points":points})
        archive=make_archive(doc)
        self.assertEqual(archive["terrain"][-1]["points"],[[p["x"],p["y"]] for p in points])
        for chunk in archive["chunks"].values():
            for terrain in chunk.get("terrain",[]):
                self.assertTrue(all(-1e-6<=x<=doc["world"]["width"]+1e-6 and -1e-6<=y<=doc["world"]["height"]+1e-6 for x,y in terrain["points"]))
        doc["regions"][-1]["points"][0]["x"]=-1000000
        with self.assertRaisesRegex(ValueError,"overhang"):
            make_archive(doc)

    def test_valid_selected_source_and_all_authored_entities(self):
        d=self.doc
        self.assertTrue(d["customMap"])
        self.assertEqual(d["format"],"gdt.racing-world")
        self.assertEqual(d["version"],2)
        self.assertGreaterEqual(len(d["roads"]),20)
        self.assertGreaterEqual(len(d["races"]),2)
        self.assertGreaterEqual(len(d["props"]),500)
        self.assertTrue(any(p["type"]=="guardrail" for p in d["props"]))

    def test_genuinely_drivable_world_and_valid_publisher_spawn(self):
        baked=self.archive
        self.assertEqual(baked["format"],"streetbound.streamed-world")
        self.assertEqual(len(authored_road_records(self.doc,baked)),len(self.doc["roads"]))
        self.assertGreaterEqual(len(baked["junctions"]),12)
        self.assertTrue(baked["road_connections"])
        self.assertEqual(len(baked["editor_races"]),len(self.doc["races"]))
        marker=next(m for m in self.doc["markers"] if m["type"]=="player_spawn")
        self.assertEqual(baked["spawn"]["position"],[marker["x"],marker["y"]])
        self.assertGreaterEqual(len(baked["chunks"]),12)
        self.assertGreaterEqual(len(baked["props"]),500)
        self.assertTrue(any(p.get("asset_path") for p in baked["props"]))
        self.assertTrue(all((ROOT/"assets"/p["asset_path"]).is_file() for p in baked["props"] if p.get("asset_path")))

    def test_dense_synthetic_grid_has_building_clearances_and_road_access(self):
        doc=fixture_doc(960,720)
        xs=(70,280,500,715,880);ys=(70,250,430,650)
        doc["roads"]=[road(i,[(x,30),(x,690)],width=16) for i,x in enumerate(xs)]
        doc["roads"] += [road(5+i,[(30,y),(930,y)],width=16) for i,y in enumerate(ys)]
        for i in range(len(xs)-1):
            for j in range(len(ys)-1):
                x=(xs[i]+xs[i+1])/2;y=(ys[j]+ys[j+1])/2
                doc["props"].append(dict(id=f"prop-{i}-{j}",name="QA building",type="building",x=x,y=y,scale=1,rotation=0))
                self.assertGreaterEqual(min(*(abs(x-c)-11-8 for c in xs),*(abs(y-c)-14.5-8 for c in ys)),3.8)
        b=bake(doc)
        self.assertGreaterEqual(len(b["junctions"]),20)
        self.assertEqual(len(b["props"]),12)
        self.assertTrue(all(p["solid"] for p in b["props"]))
        self.assertTrue(all(any(i in c["props"] for c in b["chunks"].values()) for i in range(len(b["props"]))))

    def test_one_spawn_and_event_ids_are_stable(self):
        markers=self.doc["markers"]
        self.assertEqual(len([m for m in markers if m["type"]=="player_spawn"]),1)
        ids=[entity["id"] for collection in ("roads","regions","props","markers","races")
             for entity in self.doc[collection]]
        self.assertEqual(len(ids),len(set(ids)))
        self.assertEqual(len(self.archive["editor_races"]),len(self.doc["races"]))


if __name__=="__main__":
    unittest.main()
