"""Actual V2 to northern Silverstone-inspired Crown GP replacement audit."""
from copy import deepcopy
from pathlib import Path
import json,math,sys,unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from crown_harbor_silverstone import replace_northern_gp,GP_ID,PIT_ID,GATE_ID,RACE_ID,VENUE_IDS,LOTS
from build_custom_test_world import make_archive,path_of
from build_crown_harbor import shape,center
from haven_parking_layout import sd,ds,closest,edges,norm,sub,perp,dot,separated,poly_segment

class CrownSilverstone(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.old=json.loads((ROOT/"worlds/published/source-abb4f54d0225dae55be7.world.json").read_bytes())
        cls.new=replace_northern_gp(deepcopy(cls.old))
        cls.baked=make_archive(cls.new)

    def test_precise_scoped_edit_determinism_and_stable_ids(self):
        self.assertEqual(self.new,replace_northern_gp(deepcopy(self.old)))
        self.assertEqual([p["id"] for p in self.old["props"]],[p["id"] for p in self.new["props"]])
        self.assertEqual([r["id"] for r in self.old["roads"]],[r["id"] for r in self.new["roads"]])
        self.assertEqual([r["id"] for r in self.old["regions"]],[r["id"] for r in self.new["regions"]])
        self.assertEqual(self.new["markers"],self.old["markers"])
        self.assertEqual(self.new["world"],self.old["world"])
        self.assertEqual(self.new["terrainHeight"],self.old["terrainHeight"])
        changed={r["id"] for r,q in zip(self.old["roads"],self.new["roads"]) if r!=q}
        self.assertEqual(changed,{GP_ID,PIT_ID,GATE_ID})
        changed={r["id"] for r,q in zip(self.old["regions"],self.new["regions"]) if r!=q}
        self.assertEqual(changed,{"region-north-paddock",*[f"region-north-runoff-{i}" for i in range(4)]})
        moved=[]
        for p,q in zip(self.old["props"],self.new["props"]):
            if p==q:continue
            self.assertTrue(p["id"] in VENUE_IDS or (p["name"]=="OakTree" and 2780<=p["x"]<=3650 and 80<=p["y"]<=855))
            self.assertEqual({k:v for k,v in p.items() if k not in ("x","y","rotation")},
                             {k:v for k,v in q.items() if k not in ("x","y","rotation")})
            moved.append(p["id"])
        self.assertGreaterEqual(len(moved),len(LOTS)+7)
        self.assertEqual([r["id"] for r in self.old["races"]],[r["id"] for r in self.new["races"]])
        for a,b in zip(self.old["races"],self.new["races"]):
            if a["id"]!=RACE_ID:self.assertEqual(a,b);continue
            self.assertEqual({k:v for k,v in a.items() if k not in ("points","player_start","enemy_starts")},
                             {k:v for k,v in b.items() if k not in ("points","player_start","enemy_starts")})

    def test_scaled_layout_physical_clearance_and_actual_bake(self):
        gs=self.baked["roads"][63];before=self.old["roads"][63]
        oldpath=path_of([(p["x"],p["y"]) for p in before["points"]])
        path=gs["points"]
        def length(path):return sum(math.dist(a,b) for a,b in zip(path,path[1:]))
        length_old,length_new=length(oldpath),length(path)
        print("GP actual centerline metres",round(length_old,1),"->",round(length_new,1))
        self.assertGreater(length_new,length_old*1.08)
        self.assertEqual(gs["kind"],"track")
        self.assertAlmostEqual(gs["width"]*1.15,18.4)
        self.assertLessEqual(len(gs["anchors"]),100)
        self.assertEqual(path[0],path[-1])
        self.assertTrue(all(2780<=p[0]<=3650 and 80<=p[1]<=855 for p in path))
        # No remote track arms approach closely enough to create phantom
        # joins or cut across the narrow central infield. Distances along the
        # actual route exclude only genuinely adjacent curve segments.
        stations=[0.]
        for a,b in zip(path,path[1:]):stations.append(stations[-1]+math.dist(a,b))
        for i,(a,b) in enumerate(zip(path,path[1:])):
            for j in range(i+1,len(path)-1):
                if min(stations[j]-stations[i+1],stations[-1]-stations[j+1]+stations[i])<60:continue
                self.assertGreater(sd(a,b,path[j],path[j+1]),28,(i,j))
        # True physical half-width is 9.2m. Even the slow Loop hairpin's
        # centerline radius exceeds that, so its inner ribbon does not fold.
        radii=[]
        for a,b,c in zip(path,path[1:],path[2:]):
            cross=abs((b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]))
            if cross>1e-6:radii.append(math.dist(a,b)*math.dist(b,c)*math.dist(a,c)/(2*cross))
        self.assertGreater(min(radii),10.5)
        def footprint(line):
            return (max(p[0] for p in line)-min(p[0] for p in line))*(max(p[1] for p in line)-min(p[1] for p in line))
        self.assertGreater(footprint(path),footprint(oldpath)*1.15)
        self.assertEqual(self.baked["editor_warnings"],[])
        links={tuple(pair) for pair in self.baked["road_connections"]}
        self.assertIn((63,65),links);self.assertIn((64,65),links);self.assertIn((11,64),links)
        for endpoint in (self.baked["roads"][65]["anchors"][0],self.baked["roads"][65]["anchors"][-1]):
            self.assertTrue(any(math.dist(endpoint,j["p"])<2 and 63 in j["roads"] and 65 in j["roads"] for j in self.baked["junctions"]))
        race=next(r for r in self.baked["editor_races"] if r["id"]==RACE_ID)
        self.assertGreaterEqual(len(race["points"]),32)
        for p in race["points"]+[race["player_start"]]+race["enemy_starts"]:
            self.assertLess(min(ds((p["x"],p["y"]),a,b) for a,b in zip(path,path[1:])),gs["width"]*.575-1.5)
        self.assertEqual(len(race["enemy_starts"]),3)
        # A pit bypass cannot trigger the mandatory Hamilton start/finish
        # and subsequent Abbey checkpoint: both gate disks are disjoint
        # from the pit lane's full physical width.
        pit=self.baked["roads"][65]
        for p in race["points"][:2]:
            distance=min(ds((p["x"],p["y"]),a,b) for a,b in zip(pit["points"],pit["points"][1:]))
            self.assertGreater(distance,race["checkpoint_radius"]+pit["width"]*.575)
        heading=math.degrees(math.atan2(path[1][0]-path[0][0],-(path[1][1]-path[0][1])))
        self.assertLess(abs((heading-race["player_start"]["rotation"]+180)%360-180),8)

    def test_original_gp_parking_throats_clear_and_marker_access(self):
        solids=[p for p in self.new["props"] if p["type"]!="parking" and 2750<=p["x"]<=3660 and 75<=p["y"]<=860]
        rows={p["id"]:p for p in self.new["props"]}
        flat=[s for s in self.baked["segments"] if not self.baked["roads"][s["road"]].get("elevation") and self.baked["roads"][s["road"]]["kind"] not in ("railway","track") and self.baked["roads"][s["road"]]["surface"] in ("ASPHALT","CONCRETE")]
        for key in LOTS:
            lot=rows[key];h=shape(lot);at=center(lot)
            _,rid,q=min((ds(at,s["a"],s["b"]),s["road"],closest(at,s["a"],s["b"])) for s in flat)
            self.assertEqual(rid,64)
            distance,entry,side=min((ds(q,a,b),closest(q,a,b),norm(sub(b,a))) for a,b in edges(h))
            out=norm(sub(q,entry));t=perp(out);half=lot["entranceWidth"]*.5
            from haven_parking_layout import add,mul
            inside=sub(entry,mul(out,2))
            throat=(sub(inside,mul(t,half)),add(inside,mul(t,half)),add(q,mul(t,half)),sub(q,mul(t,half)))
            self.assertTrue(1<=distance<=25.8 and abs(dot(out,perp(side)))>=.97)
            for p in solids:
                hull=shape(p)
                self.assertTrue(separated(h,hull,.8) and separated(throat,hull,.8),(key,p["id"]))
        self.assertTrue(any(m["id"]=="marker-crown-track-travel" and (m["x"],m["y"])==(3150,850) for m in self.new["markers"]))

if __name__=="__main__":unittest.main()
