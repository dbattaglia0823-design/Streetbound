"""Retained immutable Crown V2.1: precise append-only water-edge protection and bake."""
import hashlib,json,sys,tempfile,unittest
from collections import Counter
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
from build_crown_harbor_guarded import build_guarded,BASE,BASE_SHA,BASE_ARCHIVE_SHA
from crown_harbor_ring_guardrails import ID_PREFIX
from publish_custom_world import prepare
from world_release import _check_payloads
from world_release_audit import structural_audit
from compiler_archive_equivalence import assert_repeated_compile

class GuardedRelease(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.old=json.loads(BASE.read_bytes());cls.path=ROOT/'worlds/published/source-20dacf11747a0d0588e0.world.json';cls.doc=json.loads(cls.path.read_bytes())
        cls.manifest={'archive':'res://worlds/published/world-20dacf11747a0d0588e0.world.json','format':'streetbound.active-world','id':'crown-harbor.world.json','mode':'published','name':'Crown Harbor','source':'res://worlds/published/source-20dacf11747a0d0588e0.world.json','source_sha256':'383ac0026f0ce15fa9e4fe4e8fb10a46dbc58e6a05b5efaec8380b2071b30c74','version':1};cls.archive_path=ROOT/cls.manifest['archive'].removeprefix('res://');cls.archive=json.loads(cls.archive_path.read_bytes());cls.source_path=ROOT/cls.manifest['source'].removeprefix('res://')
        cls.prior_path=ROOT/'worlds/published/world-abb4f54d0225dae55be7.world.json';cls.prior=json.loads(cls.prior_path.read_bytes())
    def test_immutable_release_and_reproducible_current(self):
        self.assertEqual(hashlib.sha256(BASE.read_bytes()).hexdigest(),BASE_SHA)
        self.assertEqual(hashlib.sha256(self.prior_path.read_bytes()).hexdigest(),BASE_ARCHIVE_SHA)
        self.assertEqual(self.doc,build_guarded());self.assertEqual(self.path.read_bytes(),self.source_path.read_bytes())
        self.assertNotEqual(self.source_path,BASE);self.assertEqual(self.manifest['id'],'crown-harbor.world.json')
        _check_payloads(self.manifest,self.archive_path.read_bytes(),self.path.read_bytes())
        self.assertEqual(hashlib.sha256(self.archive_path.read_bytes()).hexdigest(),'20dacf11747a0d0588e0a199a1602cfa4be4eab688c62d897a4bfbc7b1e2c6eb')
        with tempfile.TemporaryDirectory() as temp:
            same_identity=Path(temp)/'crown-harbor.world.json'
            same_identity.write_bytes(self.path.read_bytes())
            a,b=prepare(same_identity,ROOT),prepare(same_identity,ROOT)
            _check_payloads(a['manifest'],a['binary'],a['raw']);assert_repeated_compile(self,a,b,self.archive_path.read_bytes())
        self.assertEqual(json.loads((ROOT/'worlds/active-world.json').read_bytes())['name'],'Testing Map')
    def test_only_layered_native_guardrails_appended(self):
        self.assertEqual({k:v for k,v in self.doc.items() if k!='props'},{k:v for k,v in self.old.items() if k!='props'})
        self.assertEqual(self.doc['props'][:len(self.old['props'])],self.old['props'])
        new=self.doc['props'][len(self.old['props']):]
        self.assertEqual(len(new),85);self.assertTrue(all(p['type']=='guardrail' and p['id'].startswith(ID_PREFIX) for p in new))
        baked={p['authoring_id']:p for p in self.archive['props'] if str(p.get('authoring_id','')).startswith(ID_PREFIX)}
        self.assertEqual(set(baked),{p['id'] for p in new})
        for p in new:
            self.assertEqual(baked[p['id']]['guardrail_layers'],p['guardrailLayers'])
            self.assertEqual(baked[p['id']]['guardrail_points'],p['guardrailPoints'])
            self.assertEqual(baked[p['id']].get('guardrail_art_layer'),p.get('guardrailArtLayer'))
        self.assertEqual(Counter(tuple(p['guardrail_layers']) for p in baked.values()),{(0,):39,(1,):42,(0,1):4})
        self.assertEqual(sum(p.get("guardrail_art_layer")==1 and p["guardrail_layers"]==[0] for p in baked.values()),4)
        for k in ('roads','segments','road_connections','junctions','terrain','walls','editor_races','editor_game_markers','editor_dealerships','editor_required_assets','editor_asset_manifest'):
            self.assertEqual(self.prior.get(k),self.archive.get(k),k)
        still=[p for p in self.archive['props'] if not str(p.get('authoring_id','')).startswith(ID_PREFIX)]
        self.assertEqual(self.prior['props'],still)
        audit=structural_audit(self.archive)
        self.assertEqual(audit['error_count'],0);self.assertEqual(audit['warning_count'],0);self.assertEqual(audit['road_components'],1)
        self.assertLessEqual(audit['peak_cell_assignments']['segments'],300);self.assertLess(audit['peak_cell_assignments']['props'],155)

if __name__=='__main__':unittest.main()
