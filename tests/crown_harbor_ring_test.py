"""Crown ring authoring: source preservation, real compiler connectivity, clearance."""
import json,math,sys,tempfile,unittest
from collections import defaultdict
from copy import deepcopy
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
from crown_harbor_ring import add_ring,MAIN,FEEDERS,RING_WIDTH,FEEDER_WIDTH
from build_crown_harbor import shape,rect_cells
from build_custom_test_world import path_of
from haven_parking_layout import poly_segment
from publish_custom_world import prepare
from world_release import _check_payloads

class CrownRing(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.base=json.loads((ROOT/'worlds/published/source-a630942de573322b7b1c.world.json').read_bytes())
        cls.world=add_ring(deepcopy(cls.base));cls.old_count=len(cls.base['roads'])
        cls.new=cls.world['roads'][cls.old_count:]
        with tempfile.TemporaryDirectory() as scratch:
            source=Path(scratch)/'crown-harbor.world.json';source.write_text(json.dumps(cls.world,sort_keys=True,separators=(',',':'))+'\n')
            p=prepare(source,ROOT);_check_payloads(p['manifest'],p['binary'],p['raw']);cls.audit=p['audit'];cls.baked=json.loads(p['binary'])
    def test_exact_prior_records_and_determinism(self):
        before=deepcopy(self.world);before['roads']=before['roads'][:self.old_count]
        self.assertEqual(before,self.base)
        self.assertEqual(add_ring(deepcopy(self.base)),self.world)
        with self.assertRaises(ValueError):add_ring(deepcopy(self.world))
        self.assertEqual(len(self.new),16)
        self.assertEqual([r['id'] for r in self.new],[f'road-{i}' for i in range(self.old_count,self.old_count+16)])
    def test_real_four_lane_closed_cycle_and_feeder_graph(self):
        self.assertEqual(self.audit['error_count'],0);self.assertEqual(self.audit['warning_count'],0);self.assertEqual(self.audit['road_components'],1)
        b=self.baked;roads=b['roads'];n=self.old_count
        links={tuple(sorted(pair)) for pair in b['road_connections']}
        ring=roads[n:n+10];feeders=roads[n+10:n+16]
        for i,r in enumerate(ring):
            self.assertEqual(r['kind'],'highway');self.assertEqual(r['lanes'],4);self.assertEqual(r['width'],RING_WIDTH);self.assertEqual(r['end'],ring[(i+1)%10]['start'])
            self.assertIn(tuple(sorted((n+i,n+(i+1)%10))),links)
        self.assertEqual([r.get('elevation') for r in ring[5:8]],[{'start_layer':0,'end_layer':1},{'start_layer':1,'end_layer':1},{'start_layer':1,'end_layer':0}])
        for i,r in enumerate(feeders):
            rid=n+10+i;neighbors={b if a==rid else a for a,b in links if rid in (a,b)}
            self.assertEqual(r['lanes'],2);self.assertTrue(any(n<=k<n+10 for k in neighbors));self.assertTrue(any(k<n for k in neighbors))
        self.assertLess(self.audit['peak_cell_assignments']['segments'],250)
    def test_sweeping_access_approaches_not_square_highway_exits(self):
        for label,pts in FEEDERS:
            if label=='Summit access':continue # deliberately slow lay-by T
            x,y=pts[0];a,b=pts[1];dx,dy=abs(a-x),abs(b-y)
            # Mainline is N/S on both sides, E/W at the quay.
            angle=math.degrees(math.atan2(dx,dy) if x in (45,4145) else math.atan2(dy,dx))
            self.assertLess(angle,70,label);self.assertGreater(len(pts),3)
            for a,b,c in zip(pts,pts[1:],pts[2:]):
                dot=((b[0]-a[0])*(c[0]-b[0])+(b[1]-a[1])*(c[1]-b[1]))/(math.dist(a,b)*math.dist(b,c))
                self.assertLess(math.degrees(math.acos(max(-1,min(1,dot)))),40,label)
    def test_full_grade_zero_and_ramp_clearance_does_not_consume_scenery(self):
        grid=defaultdict(list)
        for prop in self.base['props']:
            poly=shape(prop)
            for cell in rect_cells(poly,2):grid[cell].append((prop['id'],poly))
        for road in self.new:
            grade=road.get('elevation',{})
            if grade.get('start_layer')==grade.get('end_layer')==1:continue
            pts=path_of([(p['x'],p['y']) for p in road['points']]);edge=road['width']*.575
            for a,b in zip(pts,pts[1:]):
                nearby={obj for cell in rect_cells((tuple(a),tuple(b)),edge+2) for obj in grid[cell]}
                for key,poly in nearby:self.assertGreaterEqual(poly_segment(poly,a,b),edge+1.5,(road['name'],key))
if __name__=='__main__':unittest.main()
