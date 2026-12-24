"""Retained immutable Crown V2: integration, V1 and actual bake validation."""
import hashlib,json,math,sys,tempfile,unittest
from collections import Counter,defaultdict
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
import crown_harbor_map_test as v1_checks
from build_crown_harbor_v2 import build_v2,BASE,BASE_SHA
from build_crown_harbor import shape,rect_cells
from build_custom_test_world import path_of
from crown_harbor_ring import MAIN,FEEDERS,RING_WIDTH
from publish_custom_world import prepare
from world_release import _check_payloads
from world_release_audit import structural_audit
from compiler_archive_equivalence import assert_repeated_compile

class CrownV2(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.path=ROOT/'worlds/published/source-abb4f54d0225dae55be7.world.json';cls.doc=json.loads(cls.path.read_bytes())
        cls.old=json.loads(BASE.read_bytes())
        cls.manifest={'archive':'res://worlds/published/world-abb4f54d0225dae55be7.world.json','format':'streetbound.active-world','id':'crown-harbor.world.json','mode':'published','name':'Crown Harbor','source':'res://worlds/published/source-abb4f54d0225dae55be7.world.json','source_sha256':'386c6d65cf6a3ce82f0733c44fddc1650135098becc225d38c37baa5004f8f0e','version':1}
        cls.archive_path=ROOT/cls.manifest['archive'].removeprefix('res://')
        cls.archive=json.loads(cls.archive_path.read_bytes())
        cls.source_path=ROOT/cls.manifest['source'].removeprefix('res://')
        cls.props={p['id']:p for p in cls.doc['props']}
        cls.baked={p['authoring_id']:p for p in cls.archive['props'] if 'authoring_id' in p}
        cls.roads=cls.archive['roads'];cls.segments=cls.archive['segments']
        cls.flat=[s for s in cls.segments if not cls.roads[s['road']].get('elevation') and cls.roads[s['road']]['kind'] not in ('railway','track') and cls.roads[s['road']]['surface'] in ('ASPHALT','CONCRETE')]
        cls.solids=[p for p in cls.archive['props'] if p.get('solid') and p.get('authoring_id') in cls.props]
        cls.solid_grid=defaultdict(list)
        for p in cls.solids:
            h=shape(cls.props[p['authoring_id']])
            for c in rect_cells(h,2):cls.solid_grid[c].append((p['authoring_id'],h))
    def test_immutable_current_catalog_and_full_reproducibility(self):
        self.assertEqual(self.doc,build_v2())
        self.assertEqual(self.path.read_bytes(),self.source_path.read_bytes())
        _check_payloads(self.manifest,self.archive_path.read_bytes(),self.path.read_bytes())
        with tempfile.TemporaryDirectory() as temp:
            same_identity=Path(temp)/'crown-harbor.world.json'
            same_identity.write_bytes(self.path.read_bytes())
            prepared=prepare(same_identity,ROOT)
            repeat=prepare(same_identity,ROOT)
            _check_payloads(prepared["manifest"],prepared["binary"],prepared["raw"])
            assert_repeated_compile(self,prepared,repeat,self.archive_path.read_bytes())
        # Pin the historical V2 raw package independently of the current
        # catalog pointer; later map revisions never rewrite this archive.
        immutable_v2=ROOT/"worlds/published/world-abb4f54d0225dae55be7.world.json"
        self.assertEqual(hashlib.sha256(immutable_v2.read_bytes()).hexdigest(),
                         "abb4f54d0225dae55be784808ece974816804b491fbeaf42967fa724fcf59062")
        self.assertEqual(self.manifest['id'],'crown-harbor.world.json')
        self.assertNotEqual(self.source_path,BASE);self.assertEqual(hashlib.sha256(BASE.read_bytes()).hexdigest(),BASE_SHA)
        self.assertEqual(json.loads((ROOT/'worlds/map-catalog.json').read_bytes())['maps'],['res://worlds/testing-map.json','res://worlds/haven-reach.json','res://worlds/crown-harbor.json'])
        self.assertNotEqual(json.loads((ROOT/'worlds/active-world.json').read_bytes())['id'],self.manifest['id'])
    def test_exact_old_mission_landmark_and_lot_identity(self):
        self.assertEqual(self.doc['world'],self.old['world']);self.assertEqual(self.doc['terrainHeight'],self.old['terrainHeight'])
        self.assertEqual(self.doc['markers'],self.old['markers']);self.assertEqual(self.doc['races'],self.old['races'])
        self.assertEqual(self.doc['roads'][:len(self.old['roads'])],self.old['roads'])
        old_by={p['id']:p for p in self.old['props']}
        removed=old_by.keys()-self.props.keys()
        self.assertEqual(removed,{k for k in old_by if k.startswith('prop-ch-walk-site-')})
        for k in old_by.keys() & self.props.keys():
            if k.startswith('prop-ch-site-'):
                self.assertEqual({x:v for x,v in old_by[k].items() if x not in ('x','y')},{x:v for x,v in self.props[k].items() if x not in ('x','y')})
            elif k.startswith('prop-ch-lot-'):
                self.assertEqual({x:v for x,v in old_by[k].items() if x!='stallDirection'},{x:v for x,v in self.props[k].items() if x!='stallDirection'},k)
                self.assertEqual(self.props[k]['stallDirection'],'vertical')
            else:self.assertEqual(old_by[k],self.props[k],k)
        self.assertGreater(sum(p['type'] in ('building','house') for p in self.doc['props']),sum(p['type'] in ('building','house') for p in self.old['props'])+200)
        self.assertGreaterEqual(sum(p['type']=='parking' for p in self.doc['props']),109)
        self.assertEqual(sum(r['id'].startswith('region-commercial-parcel-') for r in self.doc['regions']),22)
    def test_connected_loop_curved_city_and_bounded_streaming(self):
        audit=structural_audit(self.archive)
        self.assertEqual(audit['error_count'],0);self.assertEqual(audit['warning_count'],0);self.assertEqual(audit['road_components'],1)
        # Street density increases the peak road cell; bound the new
        # combined graph and separately measure real moving scene performance.
        self.assertLessEqual(audit['peak_cell_assignments']['segments'],300)
        self.assertLess(audit['peak_cell_assignments']['props'],155)
        self.assertLess(len(self.doc['props']),7800);self.assertLess(len(self.archive_path.read_bytes()),8_500_000)
        self.assertEqual([p['id'] for p in self.doc['roads']],[f'road-{i}' for i in range(len(self.roads))])
        ring=[r for r in self.roads if r['name'].startswith('Crown Harbor Ring')]
        self.assertEqual(len(ring),16)
        links={tuple(sorted(p)) for p in self.archive['road_connections']}
        main=ring[:10]
        for i,r in enumerate(main):
            n=main[(i+1)%10];self.assertEqual(r['kind'],'highway');self.assertEqual(r['lanes'],4);self.assertAlmostEqual(r['width']*1.15,22,delta=.002)
            self.assertEqual(r['end'],n['start']);self.assertIn(tuple(sorted((r['id'],n['id']))),links)
        for r in ring[10:]:
            neighbors={b if a==r['id'] else a for a,b in links if r['id'] in (a,b)}
            self.assertTrue(any(k in {m['id'] for m in main} for k in neighbors));self.assertTrue(any(k<len(self.old['roads']) for k in neighbors))
        new_local=[r for r in self.doc['roads'][len(self.old['roads']):] if not r['name'].startswith('Crown Harbor Ring')]
        self.assertGreaterEqual(len(new_local),30)
        def varies(r):
            pts=[(p['x'],p['y']) for p in r['points']]
            angles=[math.atan2(b[1]-a[1],b[0]-a[0]) for a,b in zip(pts,pts[1:]) if math.dist(a,b)>.1]
            return any(.07<abs(math.sin(a-b))<.996 for a,b in zip(angles,angles[1:]))
        self.assertGreaterEqual(sum(varies(r) for r in new_local),30)
        for r in new_local:self.assertAlmostEqual(r['width']*1.15,12,delta=.002)
    def test_all_real_race_points_grid_slots_and_original_art(self):
        v1_checks.CrownHarbor.test_all_actual_races_and_grid_slots_on_compatible_pavement(self)
        v1_checks.CrownHarbor.test_all_canonical_original_structures_attached_rows_and_six_new_art(self)
    def test_all_old_and_new_parking_clear_actual_street_throat(self):
        v1_checks.CrownHarbor.test_every_parking_parcel_has_actual_aligned_clear_street_throat(self)

if __name__=='__main__':unittest.main()
