"""Map-specific production gates: immutable identity, real geometry and gameplay."""
from collections import Counter
from pathlib import Path
import json
import math
import sys
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from build_haven_reach import build,dist_segment
from haven_street_frontage import eligible as is_urban_frontage
from haven_attached_rows import connected as is_connected, fitted as attached_hull, FITS, asset
from haven_shared_frontage import SHARED,points as sidewalk_points
from haven_uniform_buildings import FIT_DATA,polygon as actual_building_hull,is_building as is_explicit_structure,dimensions as source_dimensions
from haven_commercial_access import gap as polygon_gap
from haven_parking_layout import polygon_rectangle,poly_segment,poly_point,separated,closest,edges,sub,add,mul,norm,perp,dot,sd
from publish_custom_world import prepare
from world_release_audit import structural_audit
from world_release import _check_payloads

def baked_source(p):
    return {"type":p.get("editor_type",p.get("kind","")),"name":p.get("editor_name",""),
            "assetPath":p.get("asset_path",""),"assetSize":p["size"],
            "rotation":math.degrees(p["angle"]),"x":p["p"][0],"y":p["p"][1]}

def real_hull(p):
    source=baked_source(p)
    return actual_building_hull(source) if is_explicit_structure(source) else polygon_rectangle(p["p"],p["size"],math.degrees(p["angle"]))

def attached_seam(a,b):
    # Allow only actual same-facing, nearly touching side walls with
    # substantial depth overlap and visibly abutting strong alpha edges.
    x,y=baked_source(a),baked_source(b)
    if not (is_connected(x) and is_connected(y)) or abs(x["rotation"]-y["rotation"])>.01:return None
    r=math.radians(x["rotation"]);u=(math.cos(r),math.sin(r));v=perp(u)
    ah,bh=real_hull(a),real_hull(b)
    ax=[dot(p,u) for p in ah];bx=[dot(p,u) for p in bh];ay=[dot(p,v) for p in ah];by=[dot(p,v) for p in bh]
    gap=max(min(ax)-max(bx),min(bx)-max(ax))
    overlap=min(max(ay),max(by))-max(min(ay),min(by))
    if not -.221<=gap<=.001 or overlap<8:return None
    visual=[]
    for p in (x,y):
        f=FITS[asset(p)];at=dot((p["x"],p["y"]),u);w=p["assetSize"][0]
        visual.append((at+f[4]*w,at+f[5]*w))
    g=max(visual[0][0]-visual[1][1],visual[1][0]-visual[0][1])
    if not -.016<=g<=.004:return None
    return gap,overlap

class HavenReach(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source=ROOT/"map-editor/maps/haven-reach.world.json"
        cls.doc=json.loads(cls.source.read_bytes())
        cls.manifest=json.loads((ROOT/"worlds/haven-reach.json").read_bytes())
        cls.archive_path=ROOT/cls.manifest["archive"].removeprefix("res://")
        cls.snapshot=ROOT/cls.manifest["source"].removeprefix("res://")
        cls.archive=json.loads(cls.archive_path.read_bytes())
        cls.prepared=prepare(cls.source,ROOT)
        cls._previous=json.loads((ROOT/"worlds/published/source-ced8f632375d8c385318.world.json").read_bytes())
        cls._previous_props={p["id"]:p for p in cls._previous["props"]}
        cls._prior_individual_walks={p["id"]:p for p in json.loads((ROOT/"worlds/published/source-44f9e6378d4922072ad2.world.json").read_bytes())["props"] if p["type"]=="sidewalk"}

    def test_original_art_and_exact_immutable_identity(self):
        raw=self.source.read_bytes()
        self.assertEqual(raw,self.snapshot.read_bytes())
        _check_payloads(self.manifest,self.archive_path.read_bytes(),raw)
        self.assertEqual(self.archive["name"],"Haven Reach")
        self.assertEqual(self.archive["editor_world_id"],"haven-reach.world.json")
        self.assertEqual(self.doc,build())
        # Terrain positive draw bands sit above ordinary props in the native
        # renderer; all map terrain must stay under solid authored scenery.
        patches={f"region-bluewater-{side}-gate-{part}" for side in ("west","east")
                 for part in ("mouth","apron")}
        self.assertEqual({r["id"] for r in self.doc["regions"] if r["drawOrder"]>0},patches)
        self.assertTrue(all(-5<=r["drawOrder"]<=0 for r in self.doc["regions"] if r["id"] not in patches))
        for region in self.doc["regions"]:
            if region["id"] not in patches:continue
            self.assertEqual((region["drawOrder"],region["biome"]),(1,"asphalt"))
            # The four isolated identical-material masks cover only empty
            # gate geometry; they cannot hide containers or other solid art.
            x0=min(p["x"] for p in region["points"]);x1=max(p["x"] for p in region["points"])
            y0=min(p["y"] for p in region["points"]);y1=max(p["y"] for p in region["points"])
            self.assertLessEqual(x1-x0,38);self.assertLessEqual(y1-y0,32)
            for prop in self.archive["props"]:
                if not prop.get("solid"):continue
                x,y=prop["p"];radius=math.hypot(*prop["size"])*.5
                self.assertGreaterEqual(math.hypot(max(x0-x,0,x-x1),max(y0-y,0,y-y1)),radius)
        self.assertEqual([r["id"] for r in self.doc["roads"]],[f"road-{i}" for i in range(len(self.doc["roads"]))])
        for i,road in enumerate(self.doc["roads"]):
            self.assertEqual(self.archive["roads"][i]["id"],i)
            self.assertEqual(self.archive["roads"][i]["name"],road["name"])
        for prop in self.doc["props"]:
            if "assetPath" in prop:
                self.assertTrue(prop["assetPath"].endswith(".png"),prop["assetPath"])
                self.assertNotIn("/breakwater/",prop["assetPath"].lower())
                self.assertNotIn("/skyline/",prop["assetPath"].lower())
        self.assertTrue(all(row["path"].endswith(".png") for row in self.prepared["dependencies"]))

    def test_connected_release_and_streaming_limits(self):
        for archive in (self.archive,self.prepared["archive"]):
            audit=structural_audit(archive)
            self.assertEqual(audit["errors"],[])
            self.assertEqual(audit["warnings"],[])
            self.assertEqual(audit["road_components"],1)
            self.assertEqual(archive["size"],[2900,2000])
            self.assertEqual(len(archive["roads"]),72)
            self.assertLessEqual(len(archive["roads"]),180)
            self.assertGreaterEqual(len(archive["junctions"]),90)
            self.assertLess(audit["peak_cell_assignments"]["segments"],300)
            self.assertLess(audit["peak_cell_assignments"]["props"],155)
            self.assertLess(len(self.archive_path.read_bytes()),3_500_000)
            # Authored visual relief is mild and not claimed as physical grade.
            self.assertTrue(all(road.get("grade",0)==0 and not road.get("elevation") for road in archive["roads"][:44]))
            elevated=[road for road in archive["roads"] if road.get("elevation")]
            self.assertEqual(len(elevated),6)
            ramps=[road for road in elevated if road["elevation"]["start_layer"]!=road["elevation"]["end_layer"]]
            self.assertEqual(len(ramps),2)
            for ramp in ramps:
                length=sum(math.dist(a,b) for a,b in zip(ramp["points"],ramp["points"][1:]))
                self.assertGreaterEqual(length,109.9)
                self.assertLess(6/length,.06)
            self.assertEqual(sum(j.get("road_layer",0)==-1 for j in archive["junctions"]),6)
            self.assertFalse(any(j.get("road_layer",0)==0 and 46 in j["roads"] for j in archive["junctions"]))
            self.assertLessEqual(max(archive["terrainHeight"]["values"]),20)
            self.assertGreater(min(archive["terrainHeight"]["values"]),-1)
            self.assertEqual({road["surface"] for road in archive["roads"]},{"ASPHALT","CONCRETE","GRAVEL","DIRT","SAND"})
            # Track is an actual kerbed road type, not decorative art.
            self.assertEqual(sum(road["kind"]=="track" for road in archive["roads"]),2)

    def test_distinct_authored_district_features(self):
        kinds=Counter(p["kind"] for p in self.archive["props"])
        self.assertGreaterEqual(sum(kinds[k] for k in ("building","house","warehouse","garage","fuel")),250)
        self.assertGreaterEqual(kinds["lot"],5)
        self.assertGreaterEqual(kinds["grandstand"],4)
        self.assertGreaterEqual(kinds["industrial_prop"],40)
        self.assertGreaterEqual(kinds["palm"],15)
        self.assertGreaterEqual(kinds["dock"],3)
        self.assertEqual(len(self.archive["editor_races"]),14)
        markers=Counter(m["type"] for m in self.archive["editor_game_markers"])
        for key,minimum in (("player_spawn",1),("garage",3),("dealership",2),("fuel",2),("traffic_spawn",7),
                            ("contract_contact",3),("contract_dropoff",4),("robbery_target",7),("fast_travel",5)):
            self.assertGreaterEqual(markers[key],minimum,key)
        self.assertEqual(markers["player_spawn"],1)
        self.assertEqual(sum(m["properties"].get("garage_default",False) for m in self.archive["editor_game_markers"]),1)
        all_ids=[row["id"] for key in ("roads","regions","props","markers","races") for row in self.doc[key]]
        self.assertEqual(len(all_ids),len(set(all_ids)))
        self.assertGreaterEqual(len([r for r in self.doc["regions"] if r["id"].startswith("region-approach-")]),12)

    def nearest(self,p,layer=0):
        segs=self.archive["segments"]
        roads=self.archive["roads"]
        def compatible(s):
            grade=roads[s["road"]].get("elevation",{"start_layer":0,"end_layer":0})
            return grade["start_layer"]==grade["end_layer"]==layer
        d,idx=min((dist_segment(p,s["a"],s["b"]),s["road"]) for s in segs if compatible(s))
        return d,self.archive["roads"][idx]

    def test_blackline_robbery_presets_and_underground_objectives(self):
        by_id={m["id"]:m for m in self.archive["editor_game_markers"]}
        contact=by_id["marker-campaign-robbery-contact"]
        self.assertEqual(contact["type"],"contract_contact")
        offers=contact["properties"]["offers"]
        self.assertEqual({o["robbery_tier"] for o in offers},{"convenience","pawn","jewelry","warehouse","bank"})
        targets=set()
        for o in offers:
            self.assertFalse({"cash","player_xp","car_xp","underground_rep","wanted_level","time_limit_seconds","robbery_hold_seconds"}&set(o))
            self.assertEqual(by_id[o["destination_marker_id"]]["type"],"contract_dropoff")
            for target_id in o.get("robbery_marker_ids",[o["robbery_marker_id"]]):
                self.assertEqual(by_id[target_id]["type"],"robbery_target")
                self.assertNotIn(target_id,targets)
                targets.add(target_id)
        self.assertEqual(len(targets),7)
        underground=[r for r in self.archive["editor_races"] if r["points"][0].get("road_layer",0)==-1]
        self.assertEqual(len(underground),2)
        self.assertTrue(all(p.get("road_layer")==-1 for r in underground for p in r["points"]))
        self.assertTrue(all(r["enemy_starts"] for r in underground))
        cup=next(r for r in underground if r["id"]=="race-hr-blackline-cup")
        self.assertEqual(cup["race_heat"],0)
        self.assertEqual(len(cup["enemy_starts"]),3)
        self.assertTrue(any(r["race_heat"]>0 for r in underground))

    def test_full_width_race_grids_and_routes(self):
        for race in self.archive["editor_races"]:
            for p in race["points"]+[race["player_start"]]+race["enemy_starts"]:
                layer=race["points"][0].get("road_layer",0) if p not in race["points"] else p.get("road_layer",0)
                gap,road=self.nearest((p["x"],p["y"]),layer)
                self.assertLessEqual(gap,road["width"]*.5-2.0,(race["name"],p,gap))
        for marker in self.archive["editor_game_markers"]:
            gap,road=self.nearest((marker["x"],marker["y"]),marker["properties"].get("road_layer",0))
            if marker["type"] in ("player_spawn","traffic_spawn","fast_travel","arrested_spawn"):
                self.assertLessEqual(gap,road["width"]*.5,marker)
            else:
                self.assertLessEqual(gap,55,marker)

    def test_solid_scenery_clear_of_widened_road_pavement(self):
        # Baked source road widths are tagged 1.10; the runtime adapter
        # may widen them to 1.265. Check the final worst-case clearances
        # against nearby segments (including all disconnected cell edges).
        archive=self.archive
        ratio=1.265/float(archive.get("road_width_scale",1.1))
        roads=archive["roads"];segments=archive["segments"]
        from collections import defaultdict
        grid=defaultdict(list)
        for s in segments:
            a,b=s["a"],s["b"]
            mid=((a[0]+b[0])*.5,(a[1]+b[1])*.5)
            grid[(math.floor(mid[0]/64),math.floor(mid[1]/64))].append(s)
        frontage_ids={p["id"] for p in self.doc["props"] if is_urban_frontage(p)}
        for p in archive["props"]:
            if not p.get("solid"):continue
            pos=p["p"];radius=math.hypot(*p["size"])*.5
            for x in range(math.floor((pos[0]-radius-30)/64),math.floor((pos[0]+radius+30)/64)+1):
                for y in range(math.floor((pos[1]-radius-30)/64),math.floor((pos[1]+radius+30)/64)+1):
                    for s in grid[(x,y)]:
                        road=roads[s["road"]]
                        profile=road.get("elevation",{})
                        # Covered tunnels are below the ground scenery. The
                        # open cuts and all ground roads must remain clear.
                        if profile and max(profile["start_layer"],profile["end_layer"])<0:continue
                        if s["road"]<61 and p.get("authoring_id") not in frontage_ids and not is_explicit_structure(baked_source(p)):
                            clear=dist_segment(pos,s["a"],s["b"])-radius-float(road["width"])*ratio*.5
                        else:
                            rect=real_hull(p)
                            clear=poly_segment(rect,s["a"],s["b"])-float(road["width"])*ratio*.5
                        if p.get("authoring_id") in frontage_ids:
                            self.assertGreaterEqual(clear,road.get("sidewalk_width_m",0)+.395,(p.get("editor_name"),road["name"],clear))
                        else:self.assertGreaterEqual(clear,1.5,(p.get("editor_name"),road["name"],clear))
        # Forecourts are real paved regions and no authored solid collision
        # footprint consumes the marker's access circle.
        for marker in archive["editor_game_markers"]:
            if marker["type"] not in {"garage","dealership","fuel","contract_contact","contract_dropoff","robbery_target"}:continue
            pos=(marker["x"],marker["y"])
            for p in archive["props"]:
                if not p.get("solid"):continue
                gap=(poly_point(real_hull(p),pos)
                     if p.get("authoring_id") in frontage_ids or is_explicit_structure(baked_source(p)) else math.dist(pos,p["p"])-math.hypot(*p["size"])*.5)
                self.assertGreaterEqual(gap,10,(marker["name"],p.get("editor_name")))

    def test_residential_frontage_and_runtime_street_scale(self):
        import statistics
        source={p["id"]:p for p in self.doc["props"]}
        baked={p["authoring_id"]:p for p in self.archive["props"] if "authoring_id" in p}
        houses=[p for p in self.doc["props"] if p["type"]=="house" and
                p["name"].startswith(("Old Haven","Bayview","Harbor Hill","West Shore"))]
        self.assertEqual(len(houses),127)
        roads=self.archive["roads"]
        for i in (0,1,3,4,6,7,9,10,11,12,13,15,16,19,21,23,25,26,27,28,29,30,33,34,35,36,37,48,49,50,52,53,54):
            self.assertEqual(round(roads[i]["width"]*1.15,3),12.0)
            self.assertEqual(roads[i]["lanes"],2)
        lengths=[]
        for house in houses:
            walk=source["prop-front-walk-"+house["id"]]
            self.assertEqual(walk["type"],"sidewalk")
            self.assertFalse(baked[walk["id"]]["solid"])
            s,e=[(walk["x"]+p[0],walk["y"]+p[1]) for p in walk["sidewalkPoints"]]
            lengths.append(math.dist(s,e))
            gap,index=min((dist_segment(s,g["a"],g["b"]),g["road"])
                for g in self.archive["segments"] if not roads[g["road"]].get("elevation")
                and roads[g["road"]].get("sidewalk_width_m",0)>0)
            road=roads[index]
            half=road["width"]*.5;side=road["sidewalk_width_m"]
            # Walk ribbon (rendered at 1.12x) overlaps BOTH the baked
            # editor sidewalk and the widened published runtime sidewalk.
            radius=walk["sidewalkWidth"]*.5
            for edge in (half,half*1.15):
                self.assertGreaterEqual(gap+radius,edge-.01,walk["id"])
                self.assertLessEqual(gap-radius,edge+side+.01,walk["id"])
            theta=math.radians(house["rotation"])
            facing=(-math.sin(theta),math.cos(theta))
            porch=(e[0]-house["x"],e[1]-house["y"])
            dot=sum(a*b for a,b in zip(facing,porch))/math.hypot(*porch)
            self.assertGreater(dot,.998,walk["id"])
            self.assertLess(math.hypot(*porch),house["assetSize"][1]*.5+.01)
            for other in self.archive["props"]:
                if not other.get("solid") or other.get("authoring_id")==house["id"]:continue
                clear=poly_segment(real_hull(other),s,e)
                self.assertGreaterEqual(clear,.8,(walk["id"],other.get("editor_name")))
        self.assertLessEqual(statistics.median(lengths),6.0)
        self.assertLessEqual(max(lengths),30.0)

    def current_frontage_endpoints(self,p):
        # Reconstruct the old individually authored curb start from the
        # immutable pre-consolidation source and actual normalized door pose.
        old=self._previous_props[p["id"]]
        link_id=("prop-front-walk-" if p["type"]=="house" else "prop-city-walk-")+p["id"]
        walk=self._prior_individual_walks[link_id]
        a,_=sidewalk_points(walk);theta=math.radians(p["rotation"]);u=(math.cos(theta),math.sin(theta));v=perp(u)
        delta=sub((p["x"],p["y"]),(old["x"],old["y"]))
        start=add(a,mul(u,dot(delta,u)))
        end=add((p["x"],p["y"]),mul(v,p["assetSize"][1]*FIT_DATA[p["assetPath"]]["fit"][3]))
        return link_id,start,end

    def test_city_infill_preserves_geometry_and_close_facades(self):
        import statistics
        prior=self._previous
        for key in ("races","world","terrainHeight"):
            self.assertEqual(self.doc.get(key),prior.get(key),key)
        for key,exclude in (("markers","marker-robbery-pawn"),("regions","region-approach-robbery-pawn")):
            self.assertEqual([p for p in self.doc[key] if p["id"]!=exclude],[p for p in prior[key] if p["id"]!=exclude],key)
        self.assertEqual(self.doc["roads"][:69],prior["roads"])
        old=self._previous_props;new={p["id"]:p for p in self.doc["props"]}
        old_urban={k:p for k,p in old.items() if is_urban_frontage(p)}
        new_urban={k:p for k,p in new.items() if is_urban_frontage(p)}
        self.assertEqual(set(old_urban),set(new_urban));self.assertEqual(len(new_urban),702)
        self.assertEqual([p for p in self.doc["props"] if p["type"]=="parking" and p["id"] in old],
                         [p for p in prior["props"] if p["type"]=="parking"])
        roads=self.archive["roads"]
        road_segments=[(s["a"],s["b"],roads[s["road"]]["width"]*.575+roads[s["road"]].get("sidewalk_width_m",0))
                       for s in self.archive["segments"] if not roads[s["road"]].get("elevation") and roads[s["road"]].get("sidewalk_width_m",0)>0]
        baked={p["authoring_id"]:p for p in self.archive["props"] if "authoring_id" in p}
        structures=[p for p in self.archive["props"] if p.get("solid")]
        shared=[p for p in new.values() if p["id"].startswith(SHARED)]
        actual=[]
        for k,p in new_urban.items():
            b=baked[k];poly=real_hull(b);pos=b["p"]
            near=[(s,t,e) for s,t,e in road_segments if min(s[0],t[0])-80<pos[0]<max(s[0],t[0])+80 and min(s[1],t[1])-80<pos[1]<max(s[1],t[1])+80]
            gap=min(poly_segment(poly,s,t)-e for s,t,e in near);actual.append(gap)
            self.assertGreaterEqual(gap,.39,k);self.assertLessEqual(gap,3.1,k)
            for other in structures:
                if other is b or math.dist(pos,other["p"])>100:continue
                self.assertTrue(separated(poly,real_hull(other),.34) or attached_seam(b,other) is not None,(k,other["authoring_id"]))
            walk_id,s,t=self.current_frontage_endpoints(p)
            actual_walk=new.get(walk_id)
            if actual_walk is None:
                matches=[p for p in shared if max(dist_segment(z,*sidewalk_points(p)) for z in (s,t))<=p["sidewalkWidth"]*.56-.015]
                self.assertEqual(len(matches),1,k);actual_walk=matches[0]
            else:
                self.assertLess(max(math.dist(a,b) for a,b in zip(sidewalk_points(actual_walk),(s,t))),.01,k)
            self.assertFalse(baked[actual_walk["id"]]["solid"])
            angle=math.radians(p["rotation"]);front=(-math.sin(angle),math.cos(angle))
            self.assertGreater(dot(front,norm(sub(t,pos))),.998,k)
            self.assertLess(math.dist(s,t),10,k)
            for other in structures:
                if other is b or math.dist(pos,other["p"])>100:continue
                self.assertGreaterEqual(poly_segment(real_hull(other),s,t),.8,(k,other["authoring_id"]))
        self.assertLessEqual(statistics.median(actual),1.1)
        self.assertLessEqual(sorted(actual)[int(.9*len(actual))-1],2.5)
        homes=[real_hull(baked[k]) for k,p in new_urban.items() if p["type"]=="house"]
        private=[p for p in self.archive["props"] if p["kind"]=="lot" and "driveway parking" in p.get("editor_name","")]
        self.assertEqual(len(private),30)
        for p in private:
            gap=min(poly_segment(h,s,t) for h in homes for s,t in edges(real_hull(p)))
            prior_homes=[actual_building_hull(q) for q in old_urban.values() if q["type"]=="house"]
            baseline=min(poly_segment(h,s,t) for h in prior_homes for s,t in edges(real_hull(p)))
            # Compare actual alpha-fitted home edges on both maps. One
            # historical driveway was already 12.49m from its nearest
            # opaque home (7.70m nominal canvas); now it is closer.
            self.assertLessEqual(gap,min(13.0,max(8.0,baseline+3.0)),p["authoring_id"])

    def test_attached_storefront_rows_touch_real_roof_and_collider_edges(self):
        from collections import defaultdict
        from haven_uniform_buildings import groups_for
        prior=self._previous
        old={p["id"]:p for p in prior["props"] if is_connected(p)}
        target={p["id"]:p for p in self.doc["props"] if is_connected(p)}
        self.assertEqual(set(old),set(target));self.assertEqual(len(target),474)
        self.assertTrue(all(p["assetSize"]==[11.,11.] for p in target.values()))
        for k in target:
            for c,r in (((720,1250),15),((900,1250),18)):
                self.assertGreaterEqual(poly_point(attached_hull(target[k]),c),r-.001,k)
        baked={p["authoring_id"]:p for p in self.archive["props"] if "authoring_id" in p}
        graph=defaultdict(set);seams=[]
        for i,k in enumerate(sorted(target)):
            for j in sorted(target)[i+1:]:
                edge=attached_seam(baked[k],baked[j])
                if edge:graph[k].add(j);graph[j].add(k);seams.append(edge)
        actual_pairs={tuple(sorted((k,j))) for k,neighbors in graph.items() for j in neighbors}
        from haven_shared_frontage import touching,visible
        old_pairs={tuple(sorted((p["id"],q["id"]))) for i,p in enumerate(old.values()) for q in list(old.values())[i+1:] if math.dist((p["x"],p["y"]),(q["x"],q["y"]))<25 and touching(p,q)}
        self.assertEqual(actual_pairs,old_pairs);self.assertEqual(len(seams),374)
        groups=groups_for(list(target.values()));self.assertEqual(len(groups),100)
        lengths=[]
        for group in groups:
            angle=math.radians(group[0]["rotation"]);u=(math.cos(angle),math.sin(angle))
            bounds=[z for p in group for z in visible(p,u)]
            lengths.append(max(bounds)-min(bounds))
            self.assertTrue(all(len(graph[p["id"]])<=2 for p in group))
        self.assertGreaterEqual(min(map(len,groups)),3)
        self.assertGreaterEqual(max(map(len,groups)),20)
        self.assertGreaterEqual(max(lengths),90)
        self.assertAlmostEqual(sum(lengths),2127.05,places=1)
        self.assertGreaterEqual(min(edge[1] for edge in seams),10.8)

    def test_shared_storefront_sidewalks_cover_every_previous_door_and_curb(self):
        new={p["id"]:p for p in self.doc["props"]}
        shared=[p for p in new.values() if p["id"].startswith(SHARED)]
        self.assertEqual(len(shared),82)
        units=[p for p in new.values() if is_connected(p) and p["id"].startswith("prop-city-infill-row-")]
        self.assertEqual(len(units),359)
        count={p["id"]:0 for p in shared};direct=0
        for unit in units:
            key,s,t=self.current_frontage_endpoints(unit)
            if key in new:direct+=1;continue
            matches=[p for p in shared if max(dist_segment(z,*sidewalk_points(p)) for z in (s,t))<=p["sidewalkWidth"]*.56-.015]
            self.assertEqual(len(matches),1,key);count[matches[0]["id"]]+=1
        self.assertEqual(direct,19);self.assertEqual(sum(count.values()),340)
        self.assertGreaterEqual(min(count.values()),2);self.assertEqual(max(count.values()),9)
        roads=self.archive["roads"];baked={p["authoring_id"]:p for p in self.archive["props"]}
        for p in shared:
            self.assertFalse(baked[p["id"]]["solid"])
            s,t=sidewalk_points(p);mid=((s[0]+t[0])*.5,(s[1]+t[1])*.5)
            g,i=min((dist_segment(mid,z["a"],z["b"]),z["road"]) for z in self.archive["segments"] if roads[z["road"]].get("sidewalk_width_m",0)>0 and not roads[z["road"]].get("elevation"))
            self.assertGreaterEqual(g-p["sidewalkWidth"]*.56-roads[i]["width"]*.575,.10,p["id"])

    def test_native_gap_rails_only_join_unused_real_sidewall_gaps(self):
        old=self._previous_props;new={p["id"]:p for p in self.doc["props"]}
        rails=[p for p in new.values() if p["id"].startswith("prop-city-gap-rail-")]
        self.assertEqual(len(rails),9)
        self.assertEqual({p["id"] for p in rails},{p["id"] for p in old.values() if p["type"]=="guardrail"})
        baked={p["authoring_id"]:p for p in self.archive["props"] if "authoring_id" in p}
        buildings=[p for p in new.values() if is_connected(p)]
        roads=self.archive["roads"]
        ground=[z for z in self.archive["segments"] if not roads[z["road"]].get("elevation") or max(roads[z["road"]]["elevation"]["start_layer"],roads[z["road"]]["elevation"]["end_layer"])>=0]
        flat=[z for z in ground if not roads[z["road"]].get("elevation") and roads[z["road"]]["kind"] not in ("railway","track") and roads[z["road"]]["surface"] in ("ASPHALT","CONCRETE")]
        access=[]
        for p in new.values():
            if p["type"]!="parking":continue
            pos=(p["x"],p["y"]);poly=polygon_rectangle(pos,p["assetSize"],p["rotation"])
            q=min((closest(pos,z["a"],z["b"]) for z in flat),key=lambda v:math.dist(v,pos))
            edge=min((closest(q,a,b) for a,b in edges(poly)),key=lambda v:math.dist(v,q))
            access.append((q,edge,p["entranceWidth"]*.5+1.5))
        total=0
        for rail in rails:
            self.assertTrue(rail["id"].startswith("prop-city-gap-rail-"))
            self.assertEqual((rail["type"],baked[rail["id"]]["kind"],rail["guardrailWidth"]),("guardrail","guardrail",.65))
            s,t=[(rail["x"]+q[0],rail["y"]+q[1]) for q in rail["guardrailPoints"]]
            length=math.dist(s,t);total+=length
            self.assertGreaterEqual(length,1.74);self.assertLessEqual(length,12)
            near=[min((poly_point(attached_hull(p),end),p["id"]) for p in buildings) for end in (s,t)]
            self.assertTrue(all(0<=g<=.027 for g,_ in near),rail["id"])
            self.assertNotEqual(near[0][1],near[1][1])
            for p in buildings:
                if p["id"] not in (near[0][1],near[1][1]):
                    self.assertGreaterEqual(poly_segment(attached_hull(p),s,t),.649,(rail["id"],p["id"]))
            for a,b,w in access:self.assertGreaterEqual(sd(s,t,a,b),w+.649,rail["id"])
            for p in new.values():
                if p["type"]=="sidewalk":
                    pts=sidewalk_points(p)
                    for a,b in zip(pts,pts[1:]):self.assertGreaterEqual(sd(s,t,a,b),p["sidewalkWidth"]*.56+.649,rail["id"])
            for z in ground:
                r=roads[z["road"]];gap=sd(s,t,z["a"],z["b"])
                self.assertGreaterEqual(gap,r["width"]*.575+r.get("sidewalk_width_m",0)+.649,rail["id"])
            for c,r in (((720,1250),15),((900,1250),18)):
                self.assertGreaterEqual(dist_segment(c,s,t),r+.649,rail["id"])
        self.assertGreater(total,25.0);self.assertLessEqual(total,108.0)

    def test_connected_shared_parking_private_driveways_and_service_streets(self):
        # Check the actual baked centerline/warped width and exact native
        # nearest-side driveway geometry, not simply parking prop counts.
        roads=self.archive["roads"];segments=self.archive["segments"]
        lots=[p for p in self.archive["props"] if p["kind"]=="lot"]
        old=json.loads((ROOT/"worlds/published/source-fd481dd3db9f9d16873b.world.json").read_bytes())
        old_ids={p["id"] for p in old["props"] if p["type"]=="parking"}
        self.assertEqual(len(old_ids),8)
        self.assertTrue(old_ids<={p["authoring_id"] for p in lots})
        self.assertEqual(len(lots),85)
        old_lots={p["id"] for p in self._previous["props"] if p["type"]=="parking"}
        self.assertEqual(len(old_lots),61)
        self.assertEqual(sum("driveway parking" in p["editor_name"] for p in lots),30)
        eligible=[s for s in segments if not roads[s["road"]].get("elevation")
                  and roads[s["road"]]["kind"] not in ("railway","track")
                  and roads[s["road"]]["surface"] in ("ASPHALT","CONCRETE")]
        solid=[(p,real_hull(p)) for p in self.archive["props"] if p.get("solid")]
        access_roads=set();total_stalls=0;prior_stalls=0
        for lot in lots:
            pos=lot["p"];angle=math.degrees(lot["angle"])
            poly=polygon_rectangle(pos,lot["size"],angle)
            distance,idx,q=min((dist_segment(pos,s["a"],s["b"]),s["road"],closest(pos,s["a"],s["b"])) for s in eligible)
            gap,entry,side=min((dist_segment(q,u,v),closest(q,u,v),norm(sub(v,u))) for u,v in edges(poly))
            outward=perp(side)
            if dot(outward,sub(entry,pos))<0:outward=mul(outward,-1)
            self.assertGreater(dot(norm(sub(q,entry)),outward),.97,lot["authoring_id"])
            self.assertGreater(gap,1);self.assertLessEqual(gap,26,lot["authoring_id"])
            tangent=perp(outward);half=lot["entrance_width"]*.5
            inside=sub(entry,mul(outward,2))
            throat=(sub(inside,mul(tangent,half)),add(inside,mul(tangent,half)),add(q,mul(tangent,half)),sub(q,mul(tangent,half)))
            access_roads.add(idx)
            for prop,hull in solid:
                if math.dist(prop["p"],pos)>100:continue
                self.assertTrue(separated(poly,hull,.9),(lot["authoring_id"],prop["authoring_id"],"lot"))
                self.assertTrue(separated(throat,hull,.9),(lot["authoring_id"],prop["authoring_id"],"throat"))
            # Match existing runtime full-size bay/aisle module.
            across=0 if lot["stall_direction"]=="horizontal" else 1
            breadth=lot["size"][across];length=lot["size"][1-across]
            margin=6 if length>=12+lot["stall_width"]*2 else 1
            cols=math.floor((length-2*margin)/lot["stall_width"])
            rows=2*math.floor((breadth-2)/17)
            if rows==0 and breadth-2>=11.5:rows=1
            self.assertGreaterEqual(cols*rows,2,lot["authoring_id"])
            total_stalls+=cols*rows
            if lot["authoring_id"] in old_lots:prior_stalls+=cols*rows
        self.assertGreaterEqual(len(access_roads),15)
        self.assertEqual(prior_stalls,381)
        self.assertGreater(total_stalls,381)
        new_roads=roads[61:69]
        self.assertEqual(len(new_roads),8)
        for i,r in enumerate(new_roads,61):
            self.assertEqual(r["id"],i);self.assertFalse(r["traffic_enabled"])
            self.assertFalse(r.get("markings",False));self.assertAlmostEqual(r["width"]*1.15,8.0,places=2)
            self.assertEqual(r["kind"],"driveway" if i<67 else "alley")
            first,last=r["points"][0],r["points"][-1]
            for point in [first] if i<67 else [first,last]:
                gap=min(dist_segment(point,s["a"],s["b"]) for s in eligible if s["road"]<61)
                self.assertLessEqual(gap,.08,(r["name"],point))
            self.assertTrue(any(i in j["roads"] and any(k<61 for k in j["roads"]) for j in self.archive["junctions"]))
        self.assertEqual(len([r for r in new_roads if r["kind"]=="alley"]),2)

    def test_original_sprite_uniformity_and_physical_size_hierarchy(self):
        from collections import defaultdict
        import hashlib
        old={p["id"]:p for p in self._previous["props"] if is_explicit_structure(p)}
        new={p["id"]:p for p in self.doc["props"] if is_explicit_structure(p)}
        self.assertEqual(set(old),set(new));self.assertEqual(len(new),796)
        groups=defaultdict(set);areas=defaultdict(list)
        for k,p in new.items():
            previous=old[k]
            self.assertEqual({a:b for a,b in p.items() if a not in {"x","y","rotation","assetSize","scale","scaleX","scaleY"}},
                             {a:b for a,b in previous.items() if a not in {"x","y","rotation","assetSize","scale","scaleX","scaleY"}})
            path=p["assetPath"];w,h=source_dimensions(p);fit=FIT_DATA[path];px,py=fit["pixels"]
            self.assertAlmostEqual(w/h,px/py,places=3,msg=path)
            self.assertEqual(p.get("scale",1),1);self.assertEqual(p.get("scaleX",1),1);self.assertEqual(p.get("scaleY",1),1)
            groups[(path,str(p.get("assetRegion","")))].add((w,h))
            f=fit["fit"];area=(f[1]-f[0])*w*(f[3]-f[2])*h
            name=Path(path).stem
            category="tower" if name.startswith("Skyscraper") else "attached" if name.startswith("ConnectedBuilding") else ("farmhouse" if p["type"]=="house" and not is_urban_frontage(p) else p["type"])
            areas[category].append(area)
        self.assertEqual(len(groups),48);self.assertTrue(all(len(x)==1 for x in groups.values()))
        for path,fit in FIT_DATA.items():self.assertEqual(hashlib.sha256((ROOT/"assets"/path).read_bytes()).hexdigest(),fit["sha256"])
        self.assertGreater(min(areas["tower"]),2*max(areas["house"]))
        self.assertGreater(min(areas["warehouse"]),max(areas["tower"]))
        self.assertLess(max(areas["attached"]),min(areas["house"]))

    def test_commercial_frontage_real_parking_and_new_surface_routes(self):
        normalized=json.loads((ROOT/"worlds/published/source-e6bea7fb661375ce9602.world.json").read_bytes())
        prev={p["id"]:p for p in normalized["props"]};new={p["id"]:p for p in self.doc["props"]}
        removed=set(prev)-set(new)
        self.assertEqual(len(removed),46)
        self.assertTrue(all(prev[k]["name"]=="Blackline container yard" and "Shipping Container" in prev[k]["assetPath"] for k in removed))
        retained=[p for k,p in prev.items() if "Shipping Container" in p.get("assetPath","") and k not in removed]
        self.assertEqual(len(retained),114);self.assertTrue(all(new[p["id"]]==p for p in retained))
        for k,p in prev.items():
            if k in removed:continue
            if p["type"] in {"streetlight","oak","pine","bush","planter","garden"}:
                self.assertEqual({a:b for a,b in p.items() if a not in {"x","y"}},{a:b for a,b in new[k].items() if a not in {"x","y"}})
            elif k in ("prop-hr-0168","prop-front-walk-prop-hr-0168"):
                self.assertEqual(dict(p,y=round(p["y"]-.1,3)),new[k])
            elif k=="prop-hr-0022":
                self.assertEqual({a:b for a,b in p.items() if a not in {"x","y","rotation"}},{a:b for a,b in new[k].items() if a not in {"x","y","rotation"}})
            else:self.assertEqual(p,new[k],k)
        added=set(new)-set(prev)
        added_lots={k for k in added if k.startswith("prop-shop-parking-")}
        added_walks={k for k in added if k.startswith("prop-shop-walk-")}
        self.assertEqual(len(added_lots),24);self.assertEqual(len(added_walks),29);self.assertEqual(added,added_lots|added_walks)
        for key in ("races","world","terrainHeight"):self.assertEqual(self.doc.get(key),normalized.get(key),key)
        for key,exclude in (("markers","marker-robbery-pawn"),("regions","region-approach-robbery-pawn")):
            self.assertEqual([p for p in self.doc[key] if p["id"]!=exclude],[p for p in normalized[key] if p["id"]!=exclude],key)
        self.assertEqual(self.doc["roads"][:69],normalized["roads"])
        roads=self.archive["roads"]
        expected=[("Blackline Workshop Access",12.),("Blackline Surface Cross Street",12.),("Marina Hotel Driveway",8.)]
        for i,(name,width) in enumerate(expected,69):
            r=roads[i];self.assertEqual(r["name"],name);self.assertAlmostEqual(r["width"]*1.15,width,places=2)
            self.assertFalse(r.get("elevation"));self.assertFalse(r["markings"])
            joins=[j for j in self.archive["junctions"] if i in j["roads"] and any(k<69 for k in j["roads"])]
            self.assertGreaterEqual(len(joins),1 if i==71 else 2)
            self.assertTrue(all(j.get("road_layer",0)==0 and 46 not in j["roads"] for j in joins))
        baked={p["authoring_id"]:p for p in self.archive["props"] if "authoring_id" in p}
        shared={"0002":"prop-access-parking-001","0009":"prop-access-parking-007","0021":"prop-access-parking-002","2757":"prop-shop-parking-2756","2758":"prop-shop-parking-0027"}
        lots=[p for p in new.values() if p["type"]=="parking"]
        by={p["id"]:p for p in lots}
        for key in added_walks:
            suffix=key.removeprefix("prop-shop-walk-")
            site=new["prop-hr-"+suffix]
            lot=by[shared.get(suffix,"prop-shop-parking-"+suffix)]
            h=actual_building_hull(site);lh=actual_building_hull(lot)
            self.assertGreaterEqual(polygon_gap(h,lh),1.0);self.assertLessEqual(polygon_gap(h,lh),15.)
            walk=new[key];path=sidewalk_points(walk)
            self.assertLess(poly_point(lh,path[0]),.01)
            self.assertGreaterEqual(poly_point(h,path[-1]),1.02)
            self.assertLess(poly_point(h,path[-1]),1.10)
            self.assertFalse(baked[key]["solid"])
            for a,b in zip(path,path[1:]):
                for solid in self.archive["props"]:
                    if not solid.get("solid") or solid["authoring_id"]==site["id"] or math.dist(solid["p"],a)>80:continue
                    self.assertGreaterEqual(poly_segment(real_hull(solid),a,b),.8,(key,solid["authoring_id"]))

    def test_market_pawn_parcel_is_entirely_outside_park_and_exactly_scoped(self):
        from haven_pawn_relocation import SHOP,LOT,WALK,MARKER,APPROACH
        prior=json.loads((ROOT/"worlds/published/source-cf1b9c5595966991bbe7.world.json").read_bytes())
        a={p["id"]:p for p in prior["props"]};b={p["id"]:p for p in self.doc["props"]}
        self.assertEqual(set(a),set(b))
        self.assertEqual({k for k in a if a[k]!=b[k]},{SHOP,LOT,WALK})
        for k in (SHOP,LOT):
            self.assertEqual({i:v for i,v in a[k].items() if i not in {"x","y","rotation"}},
                             {i:v for i,v in b[k].items() if i not in {"x","y","rotation"}})
        for key in ("world","roads","races","terrainHeight"):self.assertEqual(self.doc.get(key),prior.get(key),key)
        for key,allowed in (("markers",MARKER),("regions",APPROACH)):
            old={p["id"]:p for p in prior[key]};new={p["id"]:p for p in self.doc[key]}
            self.assertEqual(set(old),set(new))
            self.assertEqual({k for k in old if old[k]!=new[k]},{allowed})
            omit={"x","y"} if key=="markers" else {"points"}
            self.assertEqual({k:v for k,v in old[allowed].items() if k not in omit},{k:v for k,v in new[allowed].items() if k not in omit})
        park=next(r for r in self.doc["regions"] if r["id"]=="region-park-residential")
        region=next(r for r in self.doc["regions"] if r["id"]==APPROACH)
        marker=next(m for m in self.doc["markers"] if m["id"]==MARKER)
        park_poly=tuple((p["x"],p["y"]) for p in park["points"])
        approach_poly=tuple((p["x"],p["y"]) for p in region["points"])
        self.assertEqual(park["biome"],"grass")
        self.assertTrue(separated(actual_building_hull(b[SHOP]),park_poly,1.0))
        self.assertTrue(separated(actual_building_hull(b[LOT]),park_poly,1.0))
        self.assertTrue(separated(approach_poly,park_poly,1.0))
        self.assertGreater(poly_point(park_poly,(marker["x"],marker["y"])),10)
        s,t=sidewalk_points(b[WALK]);self.assertGreater(poly_segment(park_poly,s,t),1)
        self.assertAlmostEqual(polygon_gap(actual_building_hull(b[SHOP]),actual_building_hull(b[LOT])),2.345,places=2)
        _,road=self.nearest((marker["x"],marker["y"]))
        self.assertEqual(road["id"],41)
        self.assertEqual(marker["type"],"robbery_target")
        self.assertEqual(len([p for p in b.values() if p["type"]=="parking"]),85)

    def test_bluewater_container_drift_yard(self):
        roads=self.archive["roads"]
        self.assertEqual(roads[60]["kind"],"driveway")
        self.assertFalse(roads[60]["markings"])
        for road_id,x in ((58,2350),(59,2570),(60,None)):
            self.assertEqual(roads[road_id]["editor_draw_order"],-5)
            self.assertFalse(roads[road_id]["markings"])
            if x is not None:
                self.assertEqual([roads[road_id]["points"][0],roads[road_id]["points"][-1]],[[x,1150],[x,1195]])
                self.assertTrue(all(p[0]==x for p in roads[road_id]["points"]))
        yard=next(r for r in self.doc["regions"] if r["id"]=="region-bluewater-yard")
        self.assertGreater(yard["drawOrder"],roads[60]["editor_draw_order"])
        junctions=[j for j in self.archive["junctions"] if 60 in j["roads"]]
        self.assertTrue(any(58 in j["roads"] for j in junctions))
        self.assertTrue(any(59 in j["roads"] for j in junctions))
        race=next(r for r in self.archive["editor_races"] if r["id"]=="race-hr-container-drift")
        self.assertEqual(race["competition"],"drift")
        self.assertEqual(race["drift_goal"],700)
        self.assertEqual(race["loot_focus"],"drift")
        self.assertEqual(race["race_heat"],0)
        self.assertFalse(race["enemy_starts"])
        self.assertGreaterEqual(len(race["points"]),15)
        self.assertTrue(all(self.nearest((p["x"],p["y"]))[1]["id"]==60 for p in race["points"]))
        containers=[p for p in self.archive["props"] if p.get("authoring_id","").startswith("prop-drift-container-")]
        self.assertGreaterEqual(len(containers),50)
        self.assertTrue(all(p["solid"] and p["asset_path"].endswith(".png") and "Shipping Container" in p["asset_path"] for p in containers))
        for p in containers:
            distance,road=self.nearest(p["p"])
            self.assertGreaterEqual(distance-math.hypot(*p["size"])*.5-road["width"]*.575,4.0)

    def test_bluewater_joined_angles_and_open_freestyle(self):
        # Actual fitted lengths measured from the unchanged Testing Map
        # original PNG colliders, rather than their transparent bounding boxes.
        ratios={"Blue":14.47956/19.2,"Orange":16.83094/19.2,
                "Grey":16.53923/19.2,"Purple":16.62762/19.2,
                "Red":14.80663/19.2,"Green":14.88619/19.2}
        walls={}
        pods={}
        for p in self.doc["props"]:
            if not p["id"].startswith("prop-drift-container-"):continue
            side,index=p["name"].split()[-2:]
            self.assertGreaterEqual(p["assetSize"][1],6.0)
            if "-pod-" in p["id"]:
                pods.setdefault(side,{})[int(index)]=p
                continue
            walls.setdefault(side,{})[int(index)]=p
            self.assertLess(p["x"]+math.hypot(*p["assetSize"])*.5,2600)
        touching=0
        angled=0
        longest=0
        for entries in walls.values():
            run=1
            for index,a in sorted(entries.items()):
                b=entries.get(index+1)
                if b is None:
                    longest=max(longest,run);run=1;continue
                def end(p,sign):
                    angle=math.radians(p["rotation"])
                    color=Path(p["assetPath"]).name.split()[0]
                    distance=p["assetSize"][0]*ratios[color]*.5
                    return (p["x"]+sign*distance*math.cos(angle),p["y"]+sign*distance*math.sin(angle))
                self.assertLess(math.dist(end(a,1),end(b,-1)),.35)
                touching+=1;run+=1
                angle=abs((a["rotation"]-b["rotation"]+180)%360-180)
                if angle>=10:angled+=1
            longest=max(longest,run)
        self.assertGreaterEqual(touching,25)
        self.assertGreaterEqual(angled,6)
        self.assertGreaterEqual(longest,4)
        self.assertLess(longest,18)
        self.assertEqual({k:len(v) for k,v in pods.items()},{"east":4,"loading":2})
        for side,entries in pods.items():
            adjacent=math.dist((entries[0]["x"],entries[0]["y"]),
                               (entries[2 if side=="east" else 1]["x"],entries[2 if side=="east" else 1]["y"]))
            self.assertAlmostEqual(adjacent,5.4,places=2)
        for side,indices in {"-1":(37,38,43,44,49,50),"1":(3,4,34,35,36,37,38,42,43)}.items():
            for index in indices:self.assertNotIn(index,walls[side])
        # Explicit clear cut-through for long staggered rows, not merely
        # disconnected decorative containers. Conservative radius bounds.
        for p in self.archive["props"]:
            if not p.get("solid"):continue
            x,y=p["p"]
            for start,end in [((2399,1315),(2399,1203)),((2492,1316),(2492,1263))]:
                self.assertGreaterEqual(dist_segment((x,y),start,end)-math.hypot(*p["size"])*.5,2.0,
                                        (p.get("editor_name"),p["p"],start,end))
        # A genuine east freestyle rectangle remains free of all solids,
        # not merely an unmarked lane between the walls.
        for p in self.archive["props"]:
            if not p.get("solid"):continue
            x,y=p["p"];radius=math.hypot(*p["size"])*.5
            dx=max(2680-x,0,x-2735);dy=max(1185-y,0,y-1303)
            self.assertGreaterEqual(math.hypot(dx,dy),radius,(p.get("editor_name"),p["p"]))

    def test_explicit_catalog_activation_and_testing_restore_are_immutable(self):
        import tempfile
        from publication_fixture import seeded_project, snapshot
        from publish_custom_world import activate_catalog,restore,active_manifest,DEFAULT
        original=(ROOT/"worlds/active-world.json").read_bytes()
        with tempfile.TemporaryDirectory(prefix="streetbound-haven-select-") as name:
            scratch=seeded_project(Path(name),art=True,current=True)
            before=snapshot(scratch)
            selected=activate_catalog(scratch,scratch/".runtime/backups","haven-reach.world.json")
            self.assertEqual(selected["result"],"activated")
            manifest,archive,source=active_manifest(scratch)
            self.assertEqual(manifest,self.manifest)
            self.assertEqual(archive.read_bytes(),self.archive_path.read_bytes())
            self.assertEqual(source.read_bytes(),self.source.read_bytes())
            self.assertEqual(restore(scratch,scratch/".runtime/backups")["result"],"restored")
            self.assertEqual(active_manifest(scratch)[0],DEFAULT)
            # Explicit restore selects the bundled Testing Map; it must
            # preserve every published source/archive including newer ones.
            before["worlds/active-world.json"]=(scratch/"worlds/testing-map.json").read_bytes()
            self.assertEqual(snapshot(scratch),before)
        self.assertEqual((ROOT/"worlds/active-world.json").read_bytes(),original)


if __name__=="__main__":unittest.main()
