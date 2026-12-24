"""Production source checks for the reusable eastern figure-eight conversion."""
import json,math,sys,tempfile,unittest
from collections import defaultdict,Counter
from copy import deepcopy
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
from crown_harbor_suzuka import reclaim_east_for_suzuka,COURSE,RACE_ID,reserved,TRACK_WIDTH,APEX_RUNOFFS
from build_custom_test_world import path_of
from build_crown_harbor import shape,center,rect_cells
from haven_parking_layout import ds,sd,poly_segment,separated,poly_point,edges
from road_auto_guardrails import _stations,_slice,point_segment
from junction_corner_geometry import _contains
from publish_custom_world import prepare
from world_release import _check_payloads
import crown_harbor_map_test as common

BASE=ROOT/'worlds/published/source-abb4f54d0225dae55be7.world.json'
class EastCircuit(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.base=json.loads(BASE.read_bytes());cls.doc=reclaim_east_for_suzuka(deepcopy(cls.base));cls.props={p['id']:p for p in cls.doc['props']}
        with tempfile.TemporaryDirectory() as directory:
            source=Path(directory)/'crown-harbor.world.json';source.write_text(json.dumps(cls.doc,sort_keys=True,separators=(',',':'))+'\n');p=prepare(source,ROOT);_check_payloads(p['manifest'],p['binary'],p['raw']);cls.archive=json.loads(p['binary']);cls.audit=p['audit']
        cls.baked={p['authoring_id']:p for p in cls.archive['props'] if 'authoring_id' in p};cls.roads=cls.archive['roads'];cls.segments=cls.archive['segments']
        cls.flat=[s for s in cls.segments if not cls.roads[s['road']].get('elevation') and cls.roads[s['road']]['kind'] not in ('railway','track') and cls.roads[s['road']]['surface'] in ('ASPHALT','CONCRETE')]
        cls.solids=[p for p in cls.archive['props'] if p.get('solid') and p.get('authoring_id') in cls.props];cls.solid_grid=defaultdict(list)
        for p in cls.solids:
            h=shape(cls.props[p['authoring_id']])
            for c in rect_cells(h,2):cls.solid_grid[c].append((p['authoring_id'],h))
    def test_deterministic_rezoning_moves_whole_properties_preserves_other_districts(self):
        self.assertEqual(self.doc,reclaim_east_for_suzuka(deepcopy(self.base)))
        with self.assertRaises(ValueError):reclaim_east_for_suzuka(deepcopy(self.doc))
        self.assertEqual(self.doc['world'],self.base['world']);self.assertEqual(self.doc['terrainHeight'],self.base['terrainHeight']);self.assertEqual(self.doc['races'][:-1],self.base['races'])
        old_roads={r['id']:r for r in self.base['roads']};new_roads={r['id']:r for r in self.doc['roads']}
        self.assertEqual(set(old_roads),set(new_roads));changed={r for r in old_roads if old_roads[r]!=new_roads[r]};self.assertEqual(changed,{'road-12','road-13','road-14','road-18','road-19','road-20','road-97','road-98','road-99','road-100','road-101','road-102','road-103','road-105','road-106'})
        for k in ('road-12','road-13','road-14'):self.assertEqual(new_roads[k]['points'],[p for p in old_roads[k]['points'] if p['x']<=2700])
        for k in ('road-18','road-19'):self.assertEqual(new_roads[k]['points'],[p for p in old_roads[k]['points'] if p['y']>=1740])
        ob={p['id']:p for p in self.base['props']};old_lots={k for k,p in ob.items() if p['type']=='parking'};new_lots={k for k,p in self.props.items() if p['type']=='parking'}
        self.assertEqual(len(old_lots),120);self.assertTrue(old_lots<=new_lots);self.assertEqual(len(new_lots),124)
        removed=ob.keys()-self.props.keys();self.assertTrue(all(reserved(center(ob[k])) or k in {'prop-ch-east-v2-105-5-0','prop-ch-walk-east-v2-105-5-0','prop-ch-09972'} for k in removed));self.assertGreater(sum(ob[k]['type']=='house' for k in removed),200)
        moved={k for k in ob.keys()&self.props.keys() if ob[k]!=self.props[k]};self.assertEqual(len(moved),24)
        for k in moved:
            old=ob[k];new=self.props[k];self.assertEqual({f:v for f,v in old.items() if f not in ('x','y','rotation')},{f:v for f,v in new.items() if f not in ('x','y','rotation')},k)
        marks={p['id']:p for p in self.doc['markers']};old_marks={p['id']:p for p in self.base['markers']};self.assertTrue(old_marks.keys()<=marks.keys());self.assertEqual(set(k for k in old_marks if old_marks[k]!=marks[k]),{'marker-crown-coast-convenience','marker-crown-east-fuel','marker-crown-traffic-east'})
        for key in ('coast-convenience','east-fuel'):
            self.assertLess(poly_point(shape(self.props['prop-ch-lot-'+key]),center(marks['marker-crown-'+key])),.001)
        self.assertLess(poly_point(shape(self.props['prop-ch-suzuka-south-east']),center(marks['marker-crown-east-circuit-travel'])),.001)
    def test_production_direct_grade_cycle_and_flat_gate_path(self):
        self.assertEqual(self.audit['error_count'],0);self.assertEqual(self.audit['warning_count'],0);self.assertEqual(self.audit['road_components'],1)
        self.assertTrue(self.audit['peak_cell_assignments']['segments']<=300)
        b=self.archive;rr=b['roads'][97:102];links={tuple(sorted(z)) for z in b['road_connections']}
        self.assertTrue(all(r['kind']=='track' for r in rr));self.assertEqual([r.get('elevation') for r in rr],[None,{'start_layer':0,'end_layer':1},{'start_layer':1,'end_layer':1},{'start_layer':1,'end_layer':0},None])
        for i in range(5):self.assertIn(tuple(sorted((97+i,97+(i+1)%5))),links)
        # Crossing at this station is physically on two distinct track
        # layers, and does not connect or offer a shortcut in the graph.
        self.assertNotIn((97,99),links)
        for rid in (97,99):self.assertLess(min(ds((3095,1400),s['a'],s['b']) for s in self.segments if s['road']==rid),.002)
        self.assertFalse(any(math.dist(j['p'],(3095,1400))<10 and 97 in j['roads'] and 99 in j['roads'] for j in b['junctions']))
        length=sum(_stations(path_of(p))[-1] for _,_,p,_ in COURSE);self.assertTrue(2750<length<3100)
        race=next(r for r in b['editor_races'] if r['id']==RACE_ID);self.assertEqual(race['race_heat'],0);self.assertEqual(len(race['points']),61);self.assertEqual(len(race['enemy_starts']),3)
        for z in race['points']+[race['player_start']]+race['enemy_starts']:
            lay=z.get('road_layer',0);self.assertIn(lay,[0,1]);eligible={97,101} if lay==0 else {99}
            self.assertLess(min(ds(center(z),s['a'],s['b']) for s in self.segments if s['road'] in eligible),.02,z)
        # Baked—not merely control-point—grade mouths must be parallel.
        # Native elevation contact clips by both tangent halfplanes.
        for i,j in ((99,100),(100,101)):
            a=b['roads'][i]['points'];c=b['roads'][j]['points']
            u=(a[-1][0]-a[-2][0],a[-1][1]-a[-2][1]);v=(c[1][0]-c[0][0],c[1][1]-c[0][1])
            cross=(u[0]*v[1]-u[1]*v[0])/(math.hypot(*u)*math.hypot(*v))
            self.assertEqual(a[-1],c[0]);self.assertLess(abs(cross),.001);self.assertGreater(u[0]*v[0]+u[1]*v[1],0)
        self.assertEqual(sum(p.get('road_layer',0)==1 for p in race['points']),4)
        authored=next(r for r in self.doc['races'] if r['id']==RACE_ID);self.assertTrue(all('road_layer' in p for p in authored['points']+[authored['player_start']]+authored['enemy_starts']))
        self.assertTrue(all(math.dist(center(p),center(q))<=210 for p,q in zip(race['points'],race['points'][1:]+race['points'][:1])))
    def test_five_small_actual_inside_aprons_preserve_route_and_no_shortcut(self):
        # These extrema came from actual two-car physical lap traces before
        # the paved shoulders were installed; keep the region count fixed.
        observed=[[(3665.938,1426.953),(3673.391,1427.613)],[(3494.984,1385.969),(3504.819,1392.634)],[(3374.678,1353.592),(3386.414,1362.498)],[(3123.328,1440.66),(3142.143,1448.962)],[(3333.242,1121.834),(3344.139,1123.982)]]
        aprons={r['id']:r for r in self.doc['regions'] if r['id'].startswith('region-suzuka-runoff-')};self.assertEqual(len(aprons),5)
        for (key,control,start,end,limit),samples in zip(APEX_RUNOFFS,observed):
            r=aprons['region-suzuka-runoff-'+key];self.assertEqual(r['biome'],'asphalt');h=[center(p) for p in r['points']];self.assertTrue(all(_contains(p,h) for p in samples),key)
            area=abs(sum(x*y2-y*x2 for (x,y),(x2,y2) in edges(h)))/2;self.assertLess(area,500.)
            path=path_of(control);st=_stations(path);near=_slice(path,st,start-2,end+2)
            # Every point of the local contour remains within the chosen
            # maximum physical shoulder width of its own actual spline.
            for x in range(math.floor(min(z[0] for z in h)),math.ceil(max(z[0] for z in h))+1):
                for y in range(math.floor(min(z[1] for z in h)),math.ceil(max(z[1] for z in h))+1):
                    if _contains((x,y),h):self.assertLessEqual(min(point_segment((x,y),a,b) for a,b in zip(near,near[1:])),limit+.05,key)
            # More than 20m of separation to every other circuit arm,
            # excluding only the adjacent 24m continuation of this bend.
            for _,_,controls,_ in COURSE:
                pts=path_of(controls);ss=_stations(pts)
                for i,(a,b) in enumerate(zip(pts,pts[1:])):
                    if controls==control and ss[i+1]>=start-24 and ss[i]<=end+24:continue
                    if min(math.dist(a,z) for z in h)>100 and min(math.dist(b,z) for z in h)>100:continue
                    d=0 if _contains(a,h) or _contains(b,h) else min(sd(a,b,x,y) for x,y in edges(h));self.assertGreater(d,20.,key)
    def test_all_124_actual_parking_throats_and_new_structure_clearance(self):
        common.CrownHarbor.test_every_parking_parcel_has_actual_aligned_clear_street_throat(self)
        # Every new/re-purposed venue road remains clear of physical old
        # and new solid scenery. Grade 1 intentionally passes over grade 0.
        for s in self.segments:
            if s['road'] not in (20,97,98,99,100,101,102,103,105,106) or s['road']==99:continue
            a,b=tuple(s['a']),tuple(s['b']);edge=self.roads[s['road']]['width']*.575
            for k,h in {v for cell in rect_cells((a,b),edge+2) for v in self.solid_grid[cell]}:
                if self.props[k]['type']=='guardrail':continue
                self.assertGreaterEqual(poly_segment(h,a,b),edge+.5,(s['road'],k))
        rail=[p for p in self.archive['props'] if p.get('authoring_id','').startswith('prop-ch-suzuka-crossing-rail-')];self.assertGreaterEqual(len(rail),14)
        self.assertTrue(all(p.get('guardrail_layers') in ([0],[0,1],[1]) for p in rail))
        self.assertTrue(any(p.get('guardrail_art_layer')==1 and p['guardrail_layers']==[0] for p in rail))
if __name__=='__main__':unittest.main()
