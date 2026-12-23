"""Geometry-only production regression: no editor runtime or live map writes."""
import copy
import math
import sys
from pathlib import Path
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
import junction_bake
from junction_corner_geometry import compact, valid_polygon, track_union, _contains, _union_contour, eligible
from road_widths import adapt, ROAD_WIDTH_SCALE, JUNCTION_APRON_SCALE,junction_clearance_polygon

def roads_for(ends, widths, square=False, styles=None, kinds=None, layers=None):
    roads=[];nodes={};segments=[];grid={}
    for i,(a,b) in enumerate(ends):
        ka,kb=f'{i}a',f'{i}b';nodes[ka]=a;nodes[kb]=b
        r=dict(id=i,name=f'Road {i}',start=ka,end=kb,kind=kinds[i] if kinds else 'local',
               surface='ASPHALT',width=widths[i],lanes=2,points=[a,b])
        if square:r["junctionStyle"]="square"
        if layers and layers[i]:r['elevation']={"start_layer":layers[i],"end_layer":layers[i]}
        roads.append(r);segments.append(dict(road=i,a=a,b=b))
    for i,seg in enumerate(segments):
        for x in range(math.floor(min(seg["a"][0],seg["b"][0])/64)-2,math.floor(max(seg["a"][0],seg["b"][0])/64)+3):
            for y in range(math.floor(min(seg["a"][1],seg["b"][1])/64)-2,math.floor(max(seg["a"][1],seg["b"][1])/64)+3):
                grid.setdefault(f'{x},{y}',[]).append(i)
    return roads,nodes,segments,grid

def bake(f):
    old_args=copy.deepcopy(f)
    with patch.object(junction_bake,"compact",return_value=None), patch.object(junction_bake,"track_union",return_value=None):
        old=junction_bake.build_junctions(*old_args)
    current_args=copy.deepcopy(f)
    current=junction_bake.build_junctions(*current_args)
    assert old[1:]==current[1:]
    assert old_args[0]==current_args[0],"marking/bend gaps or road IDs changed"
    return old[0],current[0],current_args[0]

def mouth(a,side):
    p,d,w=a["p"],a["direction"],a["width"]
    length=math.hypot(*d);normal=[-d[1]/length,d[0]/length]
    return [p[k]+side*normal[k]*w*.5 for k in (0,1)]

def dist(a,b):return math.dist(a,b)

class CompactGeometryTests(unittest.TestCase):
    def check_shape(self,j):
        self.assertEqual(j.get("corner_geometry_version"),1)
        self.assertTrue(valid_polygon(j["p"],j["polygon"]))
        self.assertEqual(len(j["curbs"]),len(j["approaches"]))
        for i,curve in enumerate(j["curbs"]):
            a,b=j["approaches"][i],j["approaches"][(i+1)%len(j["approaches"])]
            self.assertLess(dist(curve[0],mouth(a,1)),1e-7)
            self.assertLess(dist(curve[-1],mouth(b,-1)),1e-7)
            self.assertTrue(all(math.isfinite(v) for p in curve for v in p))
            # Rounded turns lie only inside the tiny tangent trims. When long
            # mouths remain, the first and last segments are parallel edges.
            if len(curve)>=13:
                d1=[curve[1][k]-curve[0][k] for k in (0,1)]
                d2=[curve[-2][k]-curve[-1][k] for k in (0,1)]
                for d,arm in [(d1,a),(d2,b)]:
                    if math.hypot(*d)>1e-6:
                        self.assertLess(abs(d[0]*arm["direction"][1]-d[1]*arm["direction"][0]),.01)
                # All interior samples are within 1.25 m of the tangent-line
                # intersection (at most 2.5m diameter for the local fillet).
                self.assertLessEqual(max(dist(x,y) for x in curve[1:-1] for y in curve[1:-1]),2.500001)
        self.assertLessEqual(max(dist(j["p"],p) for p in j["polygon"])+2,j["radius"]+.001)

    def test_unequal_t_and_x(self):
        for stem in [([100,100],[100,170]),([100,30],[100,170]),([100,100],[160,145])]:
            old,new,_=bake(roads_for([([20,100],[180,100]),stem],[14,8]))
            self.assertEqual(len(old),1);self.assertEqual(len(new),1)
            j,k=old[0],new[0];self.check_shape(k)
            self.assertEqual(j["approaches"],k["approaches"])
            self.assertEqual(j["radius"],k["radius"]);self.assertEqual(j["kind"],k["kind"])
            self.assertEqual(j["control"],k["control"]);self.assertNotEqual(j["polygon"],k["polygon"])
    def test_square_and_alley(self):
        old,new,_=bake(roads_for([([20,100],[180,100]),([100,100],[100,170])],[14,7],square=True))
        self.check_shape(new[0])
        self.assertTrue(all(len(c)<=3 for c in new[0]["curbs"]))
        old,new,_=bake(roads_for([([20,100],[180,100]),([100,100],[100,170])],[14,4],kinds=['local','alley']))
        self.assertTrue(new[0].get('alley_access') or new[0].get('street_access'))
        self.check_shape(new[0])
        self.assertEqual(old[0]["approaches"],new[0]["approaches"])
    def test_grade_and_track_special(self):
        ends=[([20,100],[180,100]),([100,30],[100,170])]
        self.assertEqual(bake(roads_for(ends,[14,8],layers=[0,1]))[1],[])
        old,new,_=bake(roads_for(ends,[14,8],layers=[1,1]))
        self.assertEqual(new[0]["road_layer"],1);self.check_shape(new[0])
        old,new,_=bake(roads_for(ends,[14,8],kinds=['track','local']))
        self.assertTrue(new[0]["track_access"]);self.check_shape(new[0]);self.assertEqual(old[0]["approaches"],new[0]["approaches"])
        self.assertEqual(old[0]["control"],new[0]["control"])
        angled=[([20,100],[180,100]),([60,150],[100,100])]
        old,new,_=bake(roads_for(angled,[14,8],kinds=['track','local']))
        self.assertEqual(new[0]["track_access"],True);self.check_shape(new[0])
        self.assertEqual(old[0]["approaches"],new[0]["approaches"])
        self.assertEqual(new[0]["control"],"priority")
        self.assertTrue(all(a["control"]==("none" if a["road"]==0 else "yield") for a in new[0]["approaches"]))
        two=[([20,100],[100,100]),([100,100],[140,150])]
        old,new,_=bake(roads_for(two,[14,8],kinds=['track','local']))
        self.assertEqual(old,new)
    def test_width_migration_and_already_widened_archive(self):
        old,_,roads=bake(roads_for([([20,100],[180,100]),([100,100],[100,170])],[14,8]))
        j=old[0];old_radius=j['radius'];a=copy.deepcopy(j['approaches'])
        reserved=junction_clearance_polygon(j)
        world=dict(roads=roads,bridges=[],junctions=[j],props=[])
        adapt(world);self.check_shape(j)
        self.assertEqual(j["polygon"],reserved)
        self.assertEqual(j["radius"],old_radius*JUNCTION_APRON_SCALE)
        for before,after in zip(a,j["approaches"]):
            self.assertEqual(after["width"],round(before["width"]*ROAD_WIDTH_SCALE,3))
            self.assertEqual({k:v for k,v in before.items() if k!="width"},{k:v for k,v in after.items() if k!="width"})
        snapshot=copy.deepcopy(world);adapt(world);self.assertEqual(snapshot,world)
        j.pop("corner_geometry_version");adapt(world);self.check_shape(j);self.assertEqual(snapshot,world)
    def test_fails_closed_to_existing_geometry(self):
        old,_,_=bake(roads_for([([20,100],[180,100]),([100,100],[100,170])],[14,8]))
        j=old[0];before=copy.deepcopy(j)
        self.assertIsNone(compact(j,safe_radius=2.1));self.assertEqual(j,before)
        j["approaches"][0]["direction"]=[float("nan"),0]
        self.assertIsNone(compact(j))

    def test_overlapping_track_mouth_union_and_conservative_width(self):
        # Angular near-overlap after widening: actual local centerline union
        # covers each approach mouth, without inventing a convex-hull apron.
        archive=Path(__file__).resolve().parents[1]/"worlds"/"published"/"world-8cc1cb9d88a1457b9b53.world.json"
        world=__import__("json").loads(archive.read_text())
        before=copy.deepcopy(world)
        adapt(world)
        self.assertEqual(sum(eligible(j) for j in world["junctions"]),29)
        self.assertTrue(all(j.get("corner_geometry_version")==1 for j in world["junctions"] if eligible(j)))
        indices=[4,9,10,21,26,28]
        for i in indices:
            j=world["junctions"][i]
            self.assertEqual(j.get("corner_geometry_version"),1)
            self.assertTrue(valid_polygon(j["p"],j["polygon"]))
            self.assertEqual(j.get("corner_union_fallback"),True)
            if j.get("corner_union_fallback"):
                self.assertEqual(j["curbs"],[])
                self.assertTrue(all(_contains(a["p"],j["polygon"],1e-4) for a in j["approaches"]))
            for a,b in zip(before["junctions"][i]["approaches"],j["approaches"]):
                self.assertEqual({k:v for k,v in a.items() if k!="width"},{k:v for k,v in b.items() if k!="width"})
        snapshot=copy.deepcopy(world);adapt(world);self.assertEqual(snapshot,world)

    def test_boolean_union_rejects_holes_and_disconnected_roads(self):
        def rect(x,y,w,h):return [[x,y],[x+w,y],[x+w,y+h],[x,y+h]]
        elbow=_union_contour([rect(0,0,12,4),rect(0,0,4,12)])
        self.assertTrue(valid_polygon([1,1],elbow))
        self.assertFalse(_contains([6,6],elbow),"concave elbow must not become a convex apron")
        self.assertIsNone(_union_contour([rect(0,0,2,2),rect(8,8,2,2)]))
        ring=[rect(0,0,10,2),rect(0,8,10,2),rect(0,2,2,6),rect(8,2,2,6)]
        self.assertIsNone(_union_contour(ring))

if __name__=="__main__":unittest.main()
