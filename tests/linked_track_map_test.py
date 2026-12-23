"""Regression checks for the small purpose-built drift practice world.

Use the actual source and production world baker, not a drawn mockup.
"""
from collections import defaultdict, deque
import json
import math
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from build_custom_test_world import make_archive
from publish_custom_world import _production_checks

from published_map_fixture import fixture_doc,road
SOLID_KINDS={"house":(12,17),"building":(22,29),"warehouse":(28,37),
             "garage":(20,21),"gas_station":(18,17),"parked_car":(1.9,4.6)}
TRACK_ROADS={"Tandem Outer Circuit","Outer Drift Skidpad","Inner Donut Ring",
             "Technical S Transitions","Infield Reverse Transitions"}


def point_to_segment(p,a,b):
    dx,dy=b[0]-a[0],b[1]-a[1]
    length2=dx*dx+dy*dy
    if length2<1e-8:
        return math.dist(p,a)
    fraction=min(1,max(0,((p[0]-a[0])*dx+(p[1]-a[1])*dy)/length2))
    return math.hypot(p[0]-a[0]-fraction*dx,p[1]-a[1]-fraction*dy)


def distance_to_road(p,road):
    coords=road["points"]
    return min(point_to_segment(p,a,b) for a,b in zip(coords,coords[1:]))


def synthetic_track():
    doc=fixture_doc(820,700)
    points=[
      [(100,100),(720,100),(720,600),(100,600),(100,100)],
      [(180,350),(250,280),(320,350),(250,420),(180,350)],
      [(450,350),(520,280),(590,350),(520,420),(450,350)],
      [(100,100),(100,300),(180,350)],
      [(180,350),(310,350),(450,350)],
      [(450,350),(650,300),(100,100)],
      [(180,350),(200,500),(100,100)],[(450,350),(400,500),(180,350)]]
    names=["Tandem Outer Circuit","Outer Drift Skidpad","Inner Donut Ring","Training Link","Technical S Transitions","Infield Reverse Transitions","Pit Lane","Service Connector"]
    doc["roads"]=[road(i,xy,name=names[i],roadClass="track",surface="track",width=14) for i,xy in enumerate(points)]
    doc["races"]=[dict(id=f"race-{i}",name=f"Practice {i}",mode="sprint" if i else "circuit",race_kind="time_trial" if i else "circuit",laps=1,
      checkpoint_radius=10,start_radius=8,time_limit=0,enemy_starts=[],points=doc["roads"][i]["points"][:-1]) for i in range(3)]
    doc["markers"]=[dict(id="marker-0",type="player_spawn",name="Spawn",x=100,y=100,rotation=0,properties={})]
    doc["props"]=[dict(id=f"prop-{i}",type="guardrail",name="QA rail",x=100+30*i,y=60,scale=1,rotation=0,assetId="",guardrailWidth=.65,assetSize=[15,.65],guardrailPoints=[[0,0],[15,0]]) for i in range(5)]
    doc["props"] += [dict(id="prop-5",type="garage",name="QA garage",x=40,y=40,scale=1,rotation=0),dict(id="prop-6",type="gas_station",name="QA fuel",x=40,y=80,scale=1,rotation=0)]
    return doc

class SyntheticTrackLayout(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source=synthetic_track()
        cls.original_manifest=(ROOT/"worlds/active-world.json").read_bytes()
        cls.baked=make_archive(cls.source)

    def test_three_practice_zones_and_small_footprint(self):
        d=self.source
        self.assertTrue(d["customMap"])
        self.assertEqual(d["format"],"gdt.racing-world")
        self.assertEqual(d["version"],2)
        self.assertEqual((d["world"]["width"],d["world"]["height"]),(820,700))
        self.assertEqual(len(d["roads"]),8)
        self.assertEqual(len(d["races"]),3)
        self.assertTrue(TRACK_ROADS.issubset({r["name"] for r in d["roads"]}))
        self.assertEqual(len([p for p in d["props"] if p["type"]=="guardrail"]),5)
        self.assertEqual(len([p for p in d["markers"] if p["type"]=="traffic_spawn"]),0)
        self.assertEqual(len(d["props"]),7)
        self.assertEqual(len(d["regions"]),0)

    def test_open_and_closed_driving_areas_survive_real_bake(self):
        b=self.baked
        self.assertEqual(b["format"],"streetbound.streamed-world")
        self.assertEqual(len(b["roads"]),8)
        self.assertGreater(len(b["segments"]),120)
        self.assertGreaterEqual(len(b["junctions"]),5)
        self.assertGreater(len(b["chunks"]),8)
        self.assertEqual(len(b["editor_races"]),3)
        self.assertEqual(len(b["editor_game_markers"]),1)
        self.assertEqual(b["spawn"]["position"],[100,100])
        self.assertEqual(len(b["props"]),len(self.source["props"]))
        self.assertTrue(b["road_connections"])
        for title in ("Outer Drift Skidpad","Inner Donut Ring","Tandem Outer Circuit"):
            r=next(r for r in b["roads"] if r["name"]==title)
            self.assertLess(math.dist(r["points"][0],r["points"][-1]),.05,title)

    def test_track_and_practice_areas_share_one_connected_network(self):
        graph=defaultdict(set)
        for a,b in self.baked["road_connections"]:
            graph[a].add(b)
            graph[b].add(a)
        reached={0}
        queue=deque([0])
        while queue:
            for neighbor in graph[queue.popleft()]:
                if neighbor not in reached:
                    reached.add(neighbor)
                    queue.append(neighbor)
        self.assertEqual(reached,set(range(8)),
                         "Every drift facility must be drivable from the spawn.")

    def test_spawn_and_all_time_trial_checkpoints_are_on_real_pavement(self):
        b=self.baked
        self.assertEqual(len([m for m in self.source["markers"]
                              if m["type"]=="player_spawn"]),1)
        for race in self.source["races"]:
            for p in race["points"]:
                xy=(p["x"],p["y"])
                self.assertTrue(any(distance_to_road(xy,road)<=float(road["width"])/2-1
                                    for road in b["roads"]),
                                (race["name"],xy))
            self.assertEqual(race["enemy_starts"],[],
                             "Drift practice should not require starting traffic.")

    def test_solid_paddock_buildings_do_not_obstruct_any_track(self):
        for p in self.source["props"]:
            if p["type"] not in SOLID_KINDS:
                continue
            w,h=SOLID_KINDS[p["type"]]
            # Deliberately conservative collision clearance test:
            # half the diagonal fits every rotated rectangle.
            radius=math.hypot(w,h)*p["scale"]/2
            for road in self.baked["roads"]:
                distance=distance_to_road([p["x"],p["y"]],road)
                self.assertGreaterEqual(distance-radius-road["width"]/2,2.5,
                                        (p["name"],road["name"],distance))

    def test_safety_rails_follow_paths_outside_running_surface(self):
        for p in self.source["props"]:
            if p["type"]!="guardrail":
                continue
            self.assertAlmostEqual(p["guardrailWidth"],.65)
            points=[[p["x"]+x,p["y"]+y] for x,y in p["guardrailPoints"]]
            self.assertGreaterEqual(len(points),2)
            for at in points:
                self.assertTrue(1<=at[0]<=819 and 1<=at[1]<=699)
                gap=min(distance_to_road(at,r)-r["width"]/2
                        for r in self.baked["roads"])
                self.assertGreaterEqual(gap,6.0,(p["name"],at,gap))

    def test_unique_identity_and_no_extraneous_active_world_change(self):
        source=self.source
        all_entities=[item for collection in ("roads","regions","props","markers","races")
                      for item in source[collection]]
        self.assertEqual(len({e["id"] for e in all_entities}),len(all_entities))
        active=(ROOT/"worlds/active-world.json").read_bytes()
        self.assertEqual(active,self.original_manifest,
                         "Baking a starter map must not overwrite the selected game world.")
        manifest=json.loads(active)
        self.assertEqual(manifest["mode"],"published")
        self.assertTrue((ROOT/manifest["archive"].removeprefix("res://")).is_file())


if __name__=="__main__":
    unittest.main()
