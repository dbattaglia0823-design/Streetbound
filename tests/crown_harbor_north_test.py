"""Real northern source and production bake regression, without publication."""
import math
from pathlib import Path
import sys
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
import build_haven_reach as author
import crown_harbor_north as north
from build_custom_test_world import make_archive
from mountain_barriers import validate_barriers, nearest


class NorthDistrictTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Standalone fixture with the exact agreed shared arterial. All
        # district-specific road/race/scenery generation is production code.
        cls.previous_size=(author.W,author.H)
        author.W,author.H=4200,3000
        def fixture():
            a=author.Author()
            a.road("fixture-north","North Boulevard",
                   [(300,900),(540,900),(780,900),(1020,900),(1260,900),
                    (1500,900),(1740,900),(1980,900),(2340,900),(2700,900),(3150,900),(3900,900)],
                   "city",18,2)
            a.marker("spawn","Spawn","player_spawn",(540,900))
            north.roads(a);north.terrain(a);north.events(a);north.scenery(a)
            return a.doc
        cls.source=fixture()
        cls.identical=cls.source==fixture()
        cls.archive=make_archive(cls.source)
        cls.roads={r["name"]:r for r in cls.archive["roads"]}
        cls.races={r["name"]:r for r in cls.archive["editor_races"]}

    @classmethod
    def tearDownClass(cls):
        author.W,author.H=cls.previous_size

    def test_real_connected_routes_and_portals(self):
        self.assertTrue(self.identical)
        data=self.archive
        graph={r["id"]:set() for r in data["roads"]}
        for a,b in data["road_connections"]:
            graph[a].add(b);graph[b].add(a)
        reached={0}
        while True:
            expanded=reached|set().union(*(graph[x] for x in reached))
            if expanded==reached:break
            reached=expanded
        self.assertEqual(reached,set(graph))
        self.assertEqual(len(graph),19)
        for name in ("Crown Mountain Pass","Crown Pass East Approach","Forest Rally West Gate",
                     "Forest Rally Service Entrance","Motorsport Park Main Gate","Drag Strip Entrance"):
            self.assertIn(self.roads[name]["id"],graph[0],name)
        grade_names=("Crown Tunnel West Portal","Crown Ridge Tunnel","Crown Tunnel East Portal")
        layers=[tuple(self.roads[n]["elevation"][k] for k in ("start_layer","end_layer")) for n in grade_names]
        self.assertEqual(layers,[(0,-1),(-1,-1),(-1,0)])
        for name in (grade_names[0],grade_names[2]):
            r=self.roads[name];length=sum(math.dist(p,q) for p,q in zip(r["points"],r["points"][1:]))
            self.assertLess(6/length,.06)
        # A graph edge alone did not guarantee a drivable portal: a 90°
        # turn directly at the covered tunnel exit hit its physical wall.
        tunnel=self.roads[grade_names[1]]["points"]
        east=self.roads[grade_names[2]]["points"]
        self.assertEqual(tunnel[-1],east[0])
        self.assertEqual(tunnel[-1][1],tunnel[-2][1])
        self.assertEqual(east[0][1],east[-1][1])
        self.assertGreater(tunnel[-1][0],tunnel[-2][0])
        self.assertGreater(east[-1][0],east[0][0])
        approach=self.roads["Crown Pass East Approach"]["anchors"]
        self.assertEqual(approach[0],east[-1])
        self.assertGreaterEqual(approach[1][0]-approach[0][0],45)
        self.assertEqual(approach[0][1],approach[1][1])
        ridge=next(r for r in self.source["regions"] if r["id"]=="region-north-ridge-core")
        self.assertTrue(ridge["barrier"])
        self.assertGreaterEqual(ridge["elevation"],5)
        validate_barriers(data["roads"],data["terrain"],data["pois"],data["spawn"])
        self.assertEqual(data["editor_warnings"],[])
        self.assertTrue(any(r.get("barrier") for r in data["terrain"]))

    def test_all_native_events_on_actual_surfaces_and_clear_grids(self):
        intended={
            "Crown Mountain Pass Time Trial":"Crown Mountain Pass",
            "Crown Ridge Tunnel Sprint":"Crown Ridge Tunnel",
            "Crown Forest Rally":"Crown Forest Rally Course",
            "Crown Grand Prix":"Crown Motorsport Grand Prix Circuit",
            "Crown Quarter Mile Drag":"Crown Quarter Mile Straight",
            "Crown Drift Arena":"Crown Drift Arena Loop",
        }
        self.assertEqual(set(self.races),set(intended))
        for race_name,road_name in intended.items():
            race=self.races[race_name];road=self.roads[road_name]
            for p in race["points"]+[race["player_start"]]+race.get("enemy_starts",[]):
                dist=min(nearest((p["x"],p["y"]),a,b) for a,b in zip(road["points"],road["points"][1:]))
                self.assertLessEqual(dist,road["width"]*.5-1.1,(race_name,p,dist))
        rally=self.races["Crown Forest Rally"]
        self.assertEqual(self.roads[intended[rally["name"]]]["surface"],"DIRT")
        self.assertGreaterEqual(rally["laps"],2)
        self.assertEqual(self.roads["Crown Motorsport Grand Prix Circuit"]["kind"],"track")
        drag=self.races["Crown Quarter Mile Drag"]
        self.assertEqual(drag["formation"],"side_by_side")
        self.assertEqual(drag["player_start"]["y"],drag["enemy_starts"][0]["y"])
        self.assertAlmostEqual(abs(drag["points"][0]["y"]-drag["points"][-1]["y"]),402)
        self.assertEqual(self.races["Crown Drift Arena"]["competition"],"drift")
        self.assertTrue(all(p["road_layer"]==-1 for p in self.races["Crown Ridge Tunnel Sprint"]["points"]))

    def test_original_art_and_real_drift_pad(self):
        self.assertTrue(any(r["name"]=="Freestyle drift asphalt plaza" and r["biome"]=="asphalt" for r in self.source["regions"]))
        self.assertGreater(len(self.source["props"]),300)
        paths=[p.get("assetPath","") for p in self.source["props"]]
        self.assertFalse(any("/skyline/" in p.lower() or "/breakwater/" in p.lower() for p in paths))
        self.assertGreaterEqual(sum("GrandStand" in p or "Grandstand" in p for p in paths),4)


if __name__=="__main__":
    unittest.main()
