"""Integration of both newly authored racing venues and retained Crown history."""
import hashlib,json,math,sys,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
from build_crown_harbor_v3 import build_v3,BASE,BASE_SHA,BASE_ARCHIVE_SHA
from crown_harbor_silverstone import RACE_ID as NORTH_RACE
from crown_harbor_suzuka import RACE_ID as EAST_RACE
from publish_custom_world import prepare
from world_release import _check_payloads
from world_release_audit import structural_audit
from compiler_archive_equivalence import assert_repeated_compile


def keyed(rows):return {r['id']:r for r in rows}
def length(road):return sum(math.dist(a,b) for a,b in zip(road['points'],road['points'][1:]))

def shape_extent(roads):
    points=[p for r in roads for p in r['points']]
    return (max(p[0] for p in points)-min(p[0] for p in points))*(max(p[1] for p in points)-min(p[1] for p in points))

class CrownV3(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.old=json.loads(BASE.read_bytes());cls.path=ROOT/'map-editor/maps/crown-harbor.world.json';cls.doc=json.loads(cls.path.read_bytes())
        cls.manifest=json.loads((ROOT/'worlds/crown-harbor.json').read_bytes());cls.archive_path=ROOT/cls.manifest['archive'].removeprefix('res://');cls.archive=json.loads(cls.archive_path.read_bytes());cls.source_path=ROOT/cls.manifest['source'].removeprefix('res://')
        cls.prior_path=ROOT/'worlds/published/world-20dacf11747a0d0588e0.world.json';cls.prior=json.loads(cls.prior_path.read_bytes())
        cls.prior_props=keyed(cls.old['props']);cls.props=keyed(cls.doc['props'])

    def test_current_repeatable_bake_and_immutable_guarded_history(self):
        self.assertEqual(hashlib.sha256(BASE.read_bytes()).hexdigest(),BASE_SHA)
        self.assertEqual(hashlib.sha256(self.prior_path.read_bytes()).hexdigest(),BASE_ARCHIVE_SHA)
        self.assertEqual(self.doc,build_v3());self.assertEqual(self.path.read_bytes(),self.source_path.read_bytes())
        self.assertNotEqual(self.source_path,BASE);self.assertEqual(self.manifest['id'],'crown-harbor.world.json')
        _check_payloads(self.manifest,self.archive_path.read_bytes(),self.path.read_bytes())
        a,b=prepare(self.path,ROOT),prepare(self.path,ROOT)
        _check_payloads(a['manifest'],a['binary'],a['raw']);assert_repeated_compile(self,a,b,self.archive_path.read_bytes())
        self.assertEqual(hashlib.sha256((ROOT/'worlds/active-world.json').read_bytes()).hexdigest(),'1292960d7e0fff0f6d17aaafc1b04f212c38cecb00e8b798a3cca7a1c6b98279')
        self.assertEqual(json.loads((ROOT/'worlds/map-catalog.json').read_bytes())['maps'],['res://worlds/testing-map.json','res://worlds/haven-reach.json','res://worlds/crown-harbor.json'])

    def test_both_real_circuits_and_city_rezone_are_bounded(self):
        self.assertEqual(self.old['world'],self.doc['world']);self.assertEqual(self.old['terrainHeight'],self.doc['terrainHeight'])
        old=keyed(self.old['roads']);new=keyed(self.doc['roads'])
        self.assertEqual(list(old),list(new))
        allowed={f'road-{i}' for i in (12,13,14,18,19,20,63,64,65,97,98,99,100,101,102,103,105,106)}
        self.assertEqual({k for k in old if old[k]!=new[k]},allowed)
        # Every highway segment, connection and authored native guardrail is
        # the exact same shape/identity as the water-protected V2.1 source.
        self.assertEqual([r for r in self.old['roads'] if r['name'].startswith('Crown Harbor Ring')],[r for r in self.doc['roads'] if r['name'].startswith('Crown Harbor Ring')])
        rails=[p for p in self.prior_props.values() if p['id'].startswith('prop-crown-ring-guard-')]
        self.assertEqual(len(rails),85);self.assertTrue(all(self.props[p['id']]==p for p in rails))
        north=self.archive['roads'][63];prior=self.prior['roads'][63]
        self.assertGreater(length(north),length(prior)*1.08)
        self.assertGreater(shape_extent([north]),shape_extent([prior])*1.15)
        east=[self.archive['roads'][i] for i in range(97,102)]
        self.assertTrue(all(r['kind']=='track' for r in east))
        self.assertGreater(sum(map(length,east)),2800)
        self.assertEqual([(r.get('elevation') or {}).get('start_layer',0) for r in east],[0,0,1,1,0])
        self.assertEqual([(r.get('elevation') or {}).get('end_layer',0) for r in east],[0,1,1,0,0])
        old_buildings=sum(p['type'] in ('building','house') for p in self.old['props']);new_buildings=sum(p['type'] in ('building','house') for p in self.doc['props'])
        self.assertLess(new_buildings,old_buildings*.95);self.assertGreater(new_buildings,old_buildings*.88)
        self.assertLess(len(self.doc['props']),len(self.old['props']))
        audit=structural_audit(self.archive);self.assertEqual((audit['error_count'],audit['warning_count'],audit['road_components']),(0,0,1))
        self.assertLessEqual(audit['peak_cell_assignments']['segments'],300);self.assertLess(audit['peak_cell_assignments']['props'],155)

    def test_all_previous_race_ids_and_lots_survive(self):
        before=keyed(self.old['races']);now=keyed(self.doc['races']);self.assertEqual(set(now)-set(before),{EAST_RACE})
        for k,row in before.items():
            if k!=NORTH_RACE:self.assertEqual(row,now[k],k);continue
            self.assertEqual({x:v for x,v in row.items() if x not in ('points','player_start','enemy_starts')},{x:v for x,v in now[k].items() if x not in ('points','player_start','enemy_starts')})
        self.assertEqual(now[EAST_RACE]['laps'],3)
        self.assertEqual({p.get('road_layer',0) for p in now[EAST_RACE]['points']},{0,1});self.assertGreaterEqual(len(now[EAST_RACE]['points']),60)
        lots={p['id'] for p in self.old['props'] if p['type']=='parking'};after={p['id'] for p in self.doc['props'] if p['type']=='parking'}
        self.assertEqual(len(lots),120);self.assertTrue(lots<=after);self.assertEqual(len(after-lots),4)
        markers=keyed(self.old['markers']);current=keyed(self.doc['markers']);self.assertTrue(markers.keys()<=current.keys())
        for k,row in markers.items():
            if k in {'marker-crown-coast-convenience','marker-crown-east-fuel','marker-crown-traffic-east'}:
                self.assertEqual({x:v for x,v in row.items() if x not in ('x','y','rotation')},{x:v for x,v in current[k].items() if x not in ('x','y','rotation')})
            else:self.assertEqual(row,current[k],k)

if __name__=='__main__':unittest.main()
