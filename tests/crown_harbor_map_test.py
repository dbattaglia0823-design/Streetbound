"""Production-only geometry and immutable content regressions for Crown."""
import hashlib,json,math,sys,tempfile,unittest
from collections import Counter,defaultdict
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from build_crown_harbor import build,shape,center,rect_cells,CANONICAL,ATTACHED,PARKS
from haven_parking_layout import polygon_rectangle,poly_segment,poly_point,separated,closest,edges,add,sub,mul,perp,dot,norm,ds
from haven_attached_rows import FITS
from haven_commercial_access import gap
from world_release import _check_payloads
from publish_custom_world import prepare
from world_release_audit import structural_audit
from compiler_archive_equivalence import assert_archive_equivalent,assert_repeated_compile

class CompilerArchiveEquivalence(unittest.TestCase):
    def test_tiny_float_only_and_strict_schema_order_values(self):
        good=b'{"id":7,"p":[286.4604810854804,1.0],"solid":true}'
        linux=b'{"id":7,"p":[286.46048108548035,1.0],"solid":true}'
        assert_archive_equivalent(self,linux,good)
        for bad in (
            b'{"id":8,"p":[286.4604810854804,1.0],"solid":true}',
            b'{"id":7.0,"p":[286.4604810854804,1.0],"solid":true}',
            b'{"id":7,"p":[286.4604810854804,1.0],"solid":1}',
            b'{"id":7,"p":[286.46048108,1.0],"solid":true}',
            b'{"id":7,"p":[286.4604810854804],"solid":true}',
            b'{"id":7,"p":[1.0,286.4604810854804],"solid":true}',
            b'{"id":7,"p":[286.4604810854804,NaN],"solid":true}',
            b'{"id":7,"p":[286.4604810854804,1.0],"solid":true,"extra":0}',
            b'{"p":[286.4604810854804,1.0],"id":7,"solid":true}',
        ):
            with self.subTest(bad=bad),self.assertRaises(AssertionError):
                assert_archive_equivalent(self,bad,good)


class CrownHarbor(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Keep all original V1 assertions against the immutable archive;
        # the latest editable catalog entry now has its own V2 tests.
        cls.path=ROOT/"worlds/published/source-a630942de573322b7b1c.world.json"
        cls.doc=json.loads(cls.path.read_bytes())
        cls.manifest={"archive":"res://worlds/published/world-a630942de573322b7b1c.world.json","format":"streetbound.active-world","id":"crown-harbor.world.json","mode":"published","name":"Crown Harbor","source":"res://worlds/published/source-a630942de573322b7b1c.world.json","source_sha256":"14177732716a87e300c39b980e7762ba5356e8eeb62131088cc1bda8ed299aaa","version":1}
        cls.archive_path=ROOT/cls.manifest["archive"].removeprefix("res://")
        cls.archive=json.loads(cls.archive_path.read_bytes())
        cls.source_path=ROOT/cls.manifest["source"].removeprefix("res://")
        cls.props={p["id"]:p for p in cls.doc["props"]}
        cls.baked={p["authoring_id"]:p for p in cls.archive["props"] if "authoring_id" in p}
        cls.roads=cls.archive["roads"]
        cls.segments=cls.archive["segments"]
        cls.flat=[s for s in cls.segments if not cls.roads[s["road"]].get("elevation") and cls.roads[s["road"]]["kind"] not in ("railway","track") and cls.roads[s["road"]]["surface"] in ("ASPHALT","CONCRETE")]
        cls.solids=[p for p in cls.archive["props"] if p.get("solid") and p.get("authoring_id") in cls.props]
        cls.solid_grid=defaultdict(list)
        for p in cls.solids:
            h=shape(cls.props[p["authoring_id"]])
            for c in rect_cells(h,2):cls.solid_grid[c].append((p["authoring_id"],h))
    def test_immutable_separate_valid_catalog_and_reproducible_source(self):
        self.assertEqual(self.path.read_bytes(),self.source_path.read_bytes())
        _check_payloads(self.manifest,self.archive_path.read_bytes(),self.path.read_bytes())
        self.assertEqual(self.manifest["id"],"crown-harbor.world.json")
        self.assertEqual(self.archive["editor_world_id"],self.manifest["id"])
        self.assertEqual(self.doc,build())
        self.assertEqual(hashlib.sha256(self.archive_path.read_bytes()).hexdigest(),"a630942de573322b7b1c69341618192eaebf6fdad0b2098d4a0ccc2d239a5b50")
        with tempfile.TemporaryDirectory() as temp:
            # Compiler identity uses the original editor filename.
            same_identity=Path(temp)/"crown-harbor.world.json"
            same_identity.write_bytes(self.path.read_bytes())
            prepared=prepare(same_identity,ROOT)
            repeat=prepare(same_identity,ROOT)
            _check_payloads(prepared["manifest"],prepared["binary"],prepared["raw"])
            assert_repeated_compile(self,prepared,repeat,self.archive_path.read_bytes())
        catalog=json.loads((ROOT/"worlds/map-catalog.json").read_bytes())
        self.assertEqual(catalog["maps"],["res://worlds/testing-map.json","res://worlds/haven-reach.json","res://worlds/crown-harbor.json"])
        active=json.loads((ROOT/"worlds/active-world.json").read_bytes())
        self.assertNotEqual(active["id"],self.manifest["id"])
    def test_world_districts_road_layers_and_real_streaming_bounds(self):
        a=self.archive
        self.assertEqual(a["size"],[4200,3000])
        audit=structural_audit(a)
        self.assertEqual(audit["error_count"],0);self.assertEqual(audit["warning_count"],0)
        self.assertEqual(audit["road_components"],1)
        self.assertLess(audit["peak_cell_assignments"]["segments"],250)
        self.assertLess(audit["peak_cell_assignments"]["props"],155)
        self.assertLess(len(self.doc["props"]),7500)
        self.assertGreater(len(self.doc["props"]),5000)
        self.assertLess(len(self.archive_path.read_bytes()),7_500_000)
        self.assertEqual([p["id"] for p in self.doc["roads"]],[f"road-{i}" for i in range(len(self.roads))])
        names={p["name"]:p for p in self.roads}
        for name in ("Crown Mountain Pass","Crown Ridge Tunnel","Crown Forest Rally Course","Crown Motorsport Grand Prix Circuit","Crown Quarter Mile Straight","Crown Drift Arena Loop","Crown Harbor Container Freestyle","Docklands Freight Boulevard","Crown Working Quay"):
            self.assertIn(name,names)
        self.assertEqual(names["Crown Ridge Tunnel"]["elevation"],{"start_layer":-1,"end_layer":-1})
        self.assertEqual(names["Crown Forest Rally Course"]["surface"],"DIRT")
        self.assertEqual(len([r for r in self.roads if r["kind"]=="highway"]),3)
        self.assertTrue(any(j.get("road_layer",0)==-1 for j in a["junctions"]))
        self.assertTrue(all(not r.get("elevation") for r in self.roads if r["name"].startswith("Crown Ocean Drive")))
        self.assertEqual({r["biome"] for r in self.doc["regions"]}&{"mountain","rock","forest","ocean","beach","grass","asphalt","city","gravel","dirt"},{"mountain","rock","forest","ocean","beach","grass","asphalt","city","gravel","dirt"})
        for r in self.doc["regions"]:
            if r.get("barrier"):self.assertGreaterEqual(r.get("elevation",0),5)
        for p in ((540,900),(1260,900),(1740,900),(2340,900),(3150,900),(3900,900)):
            self.assertTrue(any(math.dist(j["p"],p)<.5 and len(j["roads"])>=2 and j.get("road_layer",0)==0 for j in a["junctions"]),p)
    def test_all_actual_races_and_grid_slots_on_compatible_pavement(self):
        races=self.archive["editor_races"]
        self.assertEqual(len(races),11)
        for race in races:
            self.assertTrue(race["points"],race["id"])
            for i,p in enumerate(race["points"]+[race["player_start"]]+race["enemy_starts"]):
                at=(p["x"],p["y"]);layer=p.get("road_layer",race["points"][0].get("road_layer",0))
                compatible=[s for s in self.segments if self.roads[s["road"]].get("elevation",{"start_layer":0,"end_layer":0})=={"start_layer":layer,"end_layer":layer}]
                nearest=min(compatible,key=lambda s:ds(at,s["a"],s["b"]))
                self.assertLessEqual(ds(at,nearest["a"],nearest["b"]),self.roads[nearest["road"]]["width"]*.575-1.5,(race["id"],i))
        by={r["id"]:r for r in races}
        self.assertEqual(len(by["race-ch-harbor-sprint"]["enemy_starts"]),3)
        self.assertEqual(by["race-ch-harbor-sprint"]["race_heat"],0)
        self.assertEqual(by["race-ch-crown-quarter-mile"]["formation"],"side_by_side")
        self.assertAlmostEqual(math.dist((3900,650),(3900,248)),402)
        self.assertEqual(by["race-ch-container-drift"]["competition"],"drift")
        self.assertEqual(by["race-ch-crown-drift"]["competition"],"drift")
    def test_all_canonical_original_structures_attached_rows_and_six_new_art(self):
        groups=defaultdict(set);row_groups=defaultdict(list);new=Counter()
        for p in self.doc["props"]:
            if p.get("assetPath"):
                path=p["assetPath"];name=Path(path).stem
                self.assertNotIn("/Skyline/",path);self.assertNotIn("/Breakwater/",path)
                if "/Crown Harbor/" in path:new[name]+=1
                if name in CANONICAL:
                    self.assertEqual(tuple(p["assetSize"]),CANONICAL[name],p["id"])
                    self.assertEqual(p["scale"],1)
                if p["type"] in ("building","house","garage","warehouse","gas_station"):
                    groups[(path,str(p.get("assetRegion","")))].add(tuple(p["assetSize"]))
                if p["id"].startswith("prop-ch-row-") and name in ATTACHED:
                    key=p["id"].rsplit("-",1)[0];row_groups[key].append(p)
        self.assertTrue(all(len(v)==1 for v in groups.values()))
        self.assertEqual(set(new),{"Marina Yacht","Waterfront Pavilion","Quayside Crane","Cliff Ridge","Cliff Outcrop","Pit Garages"})
        self.assertTrue(all(new[k]>0 for k in new))
        seams=0
        for group in row_groups.values():
            self.assertGreaterEqual(len(group),3)
            theta=math.radians(group[0]["rotation"]);u=(math.cos(theta),math.sin(theta));v=perp(u)
            ordered=sorted(group,key=lambda p:dot(center(p),u))
            for a,b in zip(ordered,ordered[1:]):
                f,g=FITS[Path(a["assetPath"]).stem],FITS[Path(b["assetPath"]).stem]
                gap_m=dot(center(b),u)+g[4]*11.-(dot(center(a),u)+f[5]*11.)
                self.assertGreaterEqual(gap_m,-.015);self.assertLessEqual(gap_m,.002)
                ah,bh=shape(a),shape(b)
                ax,bx=[dot(z,u) for z in ah],[dot(z,u) for z in bh]
                av,bv=[dot(z,v) for z in ah],[dot(z,v) for z in bh]
                self.assertLessEqual(max(min(ax)-max(bx),min(bx)-max(ax)),.001)
                self.assertGreaterEqual(min(max(av),max(bv))-max(min(av),min(bv)),10.8)
                seams+=1
        self.assertGreater(seams,1700)
    def test_every_parking_parcel_has_actual_aligned_clear_street_throat(self):
        lots=[p for p in self.archive["props"] if p["kind"]=="lot"]
        self.assertGreaterEqual(len(lots),100)
        stalls=0
        for lot in lots:
            p=self.props[lot["authoring_id"]];h=shape(p);at=center(p)
            _,rid,q=min((ds(at,s["a"],s["b"]),s["road"],closest(at,s["a"],s["b"])) for s in self.flat if math.dist(at,s["a"])<150 or math.dist(at,s["b"])<150)
            g,entry,tang=min((ds(q,a,b),closest(q,a,b),norm(sub(b,a))) for a,b in edges(h))
            out=norm(sub(q,entry))
            self.assertTrue(1<=g<=26 and abs(dot(out,perp(tang)))>=.97,lot["authoring_id"])
            t=perp(out);half=lot["entrance_width"]*.5;inside=sub(entry,mul(out,2))
            throat=(sub(inside,mul(t,half)),add(inside,mul(t,half)),add(q,mul(t,half)),sub(q,mul(t,half)))
            for poly in (h,throat):
                nearby={v for cell in rect_cells(poly,2) for v in self.solid_grid[cell]}
                for k,o in nearby:self.assertTrue(separated(poly,o,.8),(lot["authoring_id"],k))
            breadth,length=lot["size"];sw=lot["stall_width"]
            cols=math.floor((length-(12 if length>=12+2*sw else 2))/sw)
            rows=2*math.floor((breadth-2)/17) or int(breadth-2>=11.5)
            self.assertGreaterEqual(cols*rows,2,lot["authoring_id"]);stalls+=cols*rows
        self.assertGreaterEqual(stalls,1150)
    def test_named_sites_adjacent_lots_links_markers_and_genuine_park_clearance(self):
        lots=[p for k,p in self.props.items() if k.startswith("prop-ch-lot-")]
        named=[p for k,p in self.props.items() if k.startswith("prop-ch-site-")]
        self.assertEqual(len(named),22)
        for p in named:
            key=p["id"].removeprefix("prop-ch-site-")
            lot=self.props["prop-ch-lot-"+key];link=self.props["prop-ch-walk-site-"+key]
            hull,lh=shape(p),shape(lot)
            self.assertTrue(1.5<=gap(hull,lh)<=5.,key)
            path=[add(center(link),q) for q in link["sidewalkPoints"]]
            self.assertLess(poly_point(lh,path[0]),.01,key)
            self.assertTrue(1.03<=poly_point(hull,path[-1])<=1.09,key)
        for r in self.doc["regions"]:
            if not r["id"].startswith("region-park-"):continue
            h=tuple((p["x"],p["y"]) for p in r["points"])
            for p in self.props.values():
                if p["type"] in ("building","house","parking","warehouse","garage","gas_station"):
                    if math.dist(center(p),h[0])<350:self.assertTrue(separated(shape(p),h,.0),(r["id"],p["id"]))
        markers={m["id"]:m for m in self.doc["markers"]}
        for key in ("crown-market-contact","crown-convenience","crown-coast-convenience","crown-pawn","crown-jewelry","crown-port-warehouse","crown-south-warehouse","crown-bank","crown-market-drop","crown-home"):
            m=markers["marker-"+key];pt=center(m)
            self.assertTrue(any(poly_point(shape(lot),pt)<.05 for lot in lots),key)
        self.assertTrue(markers["marker-crown-home"]["properties"]["garage_default"])
        offers=markers["marker-crown-market-contact"]["properties"]["offers"]
        self.assertEqual({o["robbery_tier"] for o in offers if o["kind"]=="robbery"},{"convenience","pawn","jewelry","warehouse","bank"})
        self.assertTrue(all("-" not in o["id"] and o["destination_marker_id"] in markers for o in offers))
    def test_landscaped_city_courts_preserve_every_previous_placement_and_access(self):
        courtyards=[r for r in self.doc["regions"] if r["id"].startswith("region-green-court-")]
        self.assertEqual(len(courtyards),51)
        baseline=dict(self.doc,regions=[r for r in self.doc["regions"] if r not in courtyards])
        raw=(json.dumps(baseline,sort_keys=True,separators=(",",":"),allow_nan=False)+"\n").encode()
        self.assertEqual(hashlib.sha256(raw).hexdigest(),"1147f4515c9e32f300deb3b5416ac5bf158f8733184b9b3fc596ef92c6ba14c0")
        hulls=[];area=0
        for r in courtyards:
            self.assertEqual(r["biome"],"grass");self.assertFalse(r.get("barrier",False));self.assertEqual(r["drawOrder"],-1)
            h=tuple((p["x"],p["y"]) for p in r["points"]);x0,y0=h[0];x1,y1=h[2];a=(x1-x0)*(y1-y0)
            self.assertGreaterEqual(min(x1-x0,y1-y0),35);self.assertGreaterEqual(a,2500);area+=a;hulls.append(h)
            for p in self.props.values():
                if p["type"] in ("oak","pine","palm","planter") or math.dist(center(p),h[0])>300:continue
                if p["type"]=="sidewalk":
                    path=[add(center(p),q) for q in p["sidewalkPoints"]]
                    for l,q in zip(path,path[1:]):self.assertGreaterEqual(poly_segment(h,l,q),float(p["sidewalkWidth"])*.56+.25,(r["id"],p["id"]))
                else:self.assertTrue(separated(h,shape(p),1.5),(r["id"],p["id"]))
            for s in self.flat:
                if math.dist(s["a"],h[0])>300 and math.dist(s["b"],h[0])>300:continue
                self.assertGreaterEqual(poly_segment(h,s["a"],s["b"]),self.roads[s["road"]]["width"]*.575+1.5,r["id"])
            for lot in [p for p in self.archive["props"] if p["kind"]=="lot"]:
                p=self.props[lot["authoring_id"]];at=center(p)
                if math.dist(at,h[0])>300:continue
                lh=shape(p);_,rid,q=min((ds(at,s["a"],s["b"]),s["road"],closest(at,s["a"],s["b"])) for s in self.flat if math.dist(at,s["a"])<150 or math.dist(at,s["b"])<150)
                g,entry,tang=min((ds(q,l,r),closest(q,l,r),norm(sub(r,l))) for l,r in edges(lh))
                self.assertGreaterEqual(poly_segment(h,q,entry),lot["entrance_width"]*.5+1.35,(r["id"],lot["authoring_id"]))
        self.assertGreater(area,410_000)
        for i,h in enumerate(hulls):
            for j,g in enumerate(hulls[i+1:],i+1):self.assertTrue(separated(h,g,1.0),(i,j))
if __name__=="__main__":unittest.main()
