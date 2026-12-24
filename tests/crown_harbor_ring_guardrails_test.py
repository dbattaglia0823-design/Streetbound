"""Exact source road-edge, layer bands, seamless rail and access safety checks."""
import hashlib,json,math,sys,unittest
from collections import defaultdict,Counter
from copy import deepcopy
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
from crown_harbor_ring_guardrails import add_ring_guardrails,rail_specs,chain_for,bands_for,ID_PREFIX,OFFSET,WIDTH,MAX_PIECE,PREFIX
from build_crown_harbor import shape,rect_cells
from build_custom_test_world import path_of
from haven_parking_layout import poly_segment,ds
from road_auto_guardrails import point_segment

def abs_points(p):return [(round(p['x']+x,3),round(p['y']+y,3)) for x,y in p['guardrailPoints']]
class WaterfrontRail(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.base=json.loads((ROOT/'worlds/published/source-abb4f54d0225dae55be7.world.json').read_bytes())
        cls.world=add_ring_guardrails(deepcopy(cls.base));cls.rails=[p for p in cls.world['props'] if p['id'].startswith(ID_PREFIX)]
        cls.specs=list(rail_specs(cls.base));cls.chain,cls.stations,cls.bounds=chain_for(cls.base)
    def test_prior_world_identity_and_determinism(self):
        raw=(json.dumps(self.base,sort_keys=True,separators=(',',':'),allow_nan=False)+'\n').encode()
        self.assertEqual(hashlib.sha256(raw).hexdigest(),'386c6d65cf6a3ce82f0733c44fddc1650135098becc225d38c37baa5004f8f0e')
        self.assertEqual(dict(self.world,props=self.world['props'][:-len(self.rails)]),self.base)
        self.assertEqual(self.world,add_ring_guardrails(deepcopy(self.base)))
        with self.assertRaises(ValueError):add_ring_guardrails(deepcopy(self.world))
        self.assertEqual(len(self.rails),85);self.assertLess(len(self.world['props']),8000)
    def test_connected_continuous_rail_props_and_true_layer_transitions(self):
        self.assertEqual(OFFSET,11.);self.assertEqual(WIDTH,.65)
        for side in ('outer','inner'):
            rails=[p for p in self.rails if f'{ID_PREFIX}{side}-' in p['id']];specs=[s for s in self.specs if s[0]==side]
            last=None;distance=0.
            for p,sp in zip(rails,specs):
                pts=abs_points(p);self.assertEqual(pts,sp[-1]);self.assertEqual(p['guardrailLayers'],sp[2]);self.assertEqual(p['guardrailWidth'],WIDTH);self.assertEqual(p.get('guardrailArtLayer',max(p['guardrailLayers'])),sp[5])
                self.assertTrue(2<=len(pts)<=100);self.assertLessEqual(sp[4]-sp[3],MAX_PIECE+.001)
                self.assertLessEqual(math.hypot(*p['assetSize']),130.)
                self.assertTrue(all(math.dist(a,b)>=.5 for a,b in zip(pts,pts[1:])))
                if last is not None:self.assertEqual(last,pts[0])
                last=pts[-1];distance+=sum(math.dist(a,b) for a,b in zip(pts,pts[1:]))
            self.assertGreater(distance,5800 if side=='outer' else 3500)
            self.assertEqual(Counter(tuple(p['guardrailLayers']) for p in rails)[(0,1)],2)
            b=bands_for(self.bounds,side);self.assertEqual([tuple(z[2]) for z in b],[(0,),(0,),(0,1),(1,),(0,1),(0,),(0,)])
            self.assertEqual([z[3] for z in b],[0,1,1,1,1,1,0])
            self.assertEqual(sum(p.get('guardrailArtLayer')==1 for p in rails),2)
            for z in (b[2],b[4]):self.assertAlmostEqual(z[1]-z[0],170*.8/6,places=6)
            if side=='outer':self.assertEqual(abs_points(rails[0])[0],(4156.,650.));self.assertEqual(abs_points(rails[-1])[-1],(34.,2500.))
            else:self.assertEqual(abs_points(rails[0])[0],(4134.,920.));self.assertEqual(abs_points(rails[-1])[-1],(1700.,2834.))
    def test_actual_rail_edges_clear_traffic_lanes_existing_ground_props_and_access(self):
        ground=defaultdict(list);main=defaultdict(list);objects=defaultdict(list)
        for a,b in zip(self.chain,self.chain[1:]):
            a,b=tuple(a),tuple(b)
            for cell in rect_cells((a,b),20):main[cell].append((a,b))
        for r in self.base['roads']:
            if r['name'].startswith(PREFIX) and r['name'].removeprefix(PREFIX) in ('East approach','North causeway ramp','Crown Bay causeway','South causeway ramp','Southern expressway','Southwest curve','West straight'):continue
            grade=r.get('elevation',{})
            levels=grade.get('point_layers',[grade.get('start_layer',0),grade.get('end_layer',0)])
            if 0 not in levels:continue
            pts=path_of([(p['x'],p['y']) for p in r['points']]);half=r['width']*.575
            for a,b in zip(pts,pts[1:]):
                a,b=tuple(a),tuple(b)
                for cell in rect_cells((a,b),half+3):ground[cell].append((r['name'],a,b,half))
        for p in self.base['props']:
            if p['type']=='sidewalk':continue # existing non-solid footpaths checked roads/lot geometry
            h=shape(p)
            for cell in rect_cells(h,2):objects[cell].append((p['id'],h))
        for p in self.rails:
            pts=abs_points(p)
            for a,b in zip(pts,pts[1:]):
                cells=list(rect_cells((a,b),20));roads={r for cell in cells for r in main[cell]}
                for i in range(5):
                    at=tuple(x+(y-x)*i/4 for x,y in zip(a,b));d=min(point_segment(at,x,y) for x,y in roads)
                    self.assertGreaterEqual(d,10.87,p['id']);self.assertLessEqual(d,11.14,p['id'])
                # Grade 1 rails are deliberately clear of lower road/object
                # collision layers. Ground and dual bands cannot block them.
                if 0 not in p['guardrailLayers']:continue
                cells=list(rect_cells((a,b),2));other={r for cell in cells for r in ground[cell]}
                for name,x,y,half in other:
                    # Sample both rail endpoints and middle against nearby
                    # non-mainline road ribbons, incl all six actual feeders.
                    for i in range(5):
                        at=tuple(z+(w-z)*i/4 for z,w in zip(a,b));self.assertGreaterEqual(point_segment(at,x,y),half+WIDTH*.5-.03,(p['id'],name))
                for key,h in {obj for cell in cells for obj in objects[cell]}:
                    self.assertGreaterEqual(poly_segment(h,a,b),WIDTH*.5-.03,(p['id'],key))
if __name__=='__main__':unittest.main()
