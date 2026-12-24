"""Independent city V2 authoring audit against immutable Crown Harbor V1."""
import collections
import copy
import json
import math
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from crown_harbor_city_v2 import improve_city
from build_custom_test_world import make_archive,path_of


class CrownCityTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.before=json.loads((ROOT/"worlds/published/source-a630942de573322b7b1c.world.json").read_text())
        cls.after=improve_city(copy.deepcopy(cls.before))
        cls.archive=make_archive(cls.after)
        cls.oldn=len(cls.before["roads"])

    def test_exact_old_source_and_new_density(self):
        self.assertEqual(self.after["roads"][:self.oldn],self.before["roads"])
        self.assertEqual(self.after["props"][:len(self.before["props"])],self.before["props"])
        for key in ("regions","world","markers","races","terrainHeight"):
            self.assertEqual(self.after.get(key),self.before.get(key),key)
        self.assertEqual(sum(p["type"]=="parking" for p in self.after["props"]),109)
        new=self.after["props"][len(self.before["props"]):]
        counts=collections.Counter(p["type"] for p in new)
        self.assertGreaterEqual(counts["building"],25)
        self.assertGreaterEqual(counts["house"]+counts["building"],140)
        self.assertEqual(counts["house"]+counts["building"],counts["sidewalk"])
        self.assertLessEqual(len(new),304)
        ids=[p["id"] for p in self.after["props"]]
        self.assertEqual(len(set(ids)),len(ids))
        self.assertEqual(len(set(r["id"] for r in self.after["roads"])),len(self.after["roads"]))
        self.assertEqual([r["id"] for r in self.after["roads"][self.oldn:]],
                         [f"road-{i}" for i in range(self.oldn,len(self.after["roads"]))])
        with self.assertRaises(ValueError):improve_city(self.after)

    def test_connected_curved_real_roads(self):
        new=self.after["roads"][self.oldn:]
        self.assertGreaterEqual(len(new),24)
        self.assertGreaterEqual(sum("Inner Crescent" in r["name"] for r in new),8)
        self.assertEqual(self.archive["editor_warnings"],[])
        length=sum(sum(math.dist(p,q) for p,q in zip(path,path[1:]))
                   for path in (path_of([(p["x"],p["y"]) for p in r["points"]]) for r in new))
        self.assertGreater(length,4500)
        print("NEW REAL STREET LENGTH M",round(length,1))
        for i,r in enumerate(new,self.oldn):
            self.assertEqual(r["lanes"],2)
            self.assertAlmostEqual(r["width"]*1.15,12,places=3)
            self.assertGreaterEqual(len(r["points"]),5)
            self.assertTrue(all(300<=p["x"]<=2700 and 900<=p["y"]<=2160 for p in r["points"]))
            connections={a if b==i else b for a,b in self.archive["road_connections"] if i in (a,b)}
            self.assertGreaterEqual(len(connections),1 if "Inner Crescent" in r["name"] else 2,r["name"])
            # Real junctions must exist near BOTH independent road endpoints,
            # even if a loop joins the same old alley twice.
            for point in (r["points"][0],r["points"][-1]):
                self.assertTrue(any(math.dist((point["x"],point["y"]),j["p"])<3 for j in self.archive["junctions"]),
                                (r["name"],point))

if __name__=="__main__":
    unittest.main()
