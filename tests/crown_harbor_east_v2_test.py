"""East Crown authoring determinism, genuine connected roads, protected parcels."""
import json,math,sys,tempfile,unittest
from copy import deepcopy
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
from crown_harbor_east_v2 import improve_east,index_world,PREFIX,WIDTH,EDGE,candidate_clear
from build_crown_harbor import CANONICAL,shape,center
from build_custom_test_world import path_of
from haven_commercial_access import gap
from haven_parking_layout import poly_segment,ds
from publish_custom_world import prepare
from world_release import _check_payloads

class EastV2(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Exact published V1 source, deliberately retained alongside V2. If
        # the historical artifact is archived, use the immutable V1 fixture.
        base=ROOT/'worlds/published/source-a630942de573322b7b1c.world.json'
        if not base.exists():base=ROOT/'tests/fixtures/crown-harbor-v1.world.json'
        cls.base=json.loads(base.read_bytes());cls.world=improve_east(deepcopy(cls.base));cls.n=len(cls.base['roads'])
        cls.new=cls.world['props'][len(cls.base['props']):]
        cls.by={p['id']:p for p in cls.new}
        with tempfile.TemporaryDirectory() as d:
            source=Path(d)/'crown-harbor.world.json';source.write_text(json.dumps(cls.world,sort_keys=True,separators=(',',':'))+'\n')
            p=prepare(source,ROOT);_check_payloads(p['manifest'],p['binary'],p['raw']);cls.audit=p['audit'];cls.baked=json.loads(p['binary'])
    def test_additive_deterministic_scope(self):
        self.assertEqual(improve_east(deepcopy(self.base)),self.world)
        for key in ('roads','props','regions','markers','races'):
            self.assertEqual(self.world[key][:len(self.base[key])],self.base[key])
        self.assertEqual(self.world['terrainHeight'],self.base['terrainHeight'])
        self.assertEqual(self.world['assets'],self.base['assets'])
        with self.assertRaises(ValueError):improve_east(deepcopy(self.world))
        for p in self.new:
            self.assertTrue(2730<=p['x']<=4000 and 920<=p['y']<=2160,p['id'])
            if p.get('assetPath') and Path(p['assetPath']).stem in CANONICAL:
                self.assertEqual(tuple(p['assetSize']),CANONICAL[Path(p['assetPath']).stem]);self.assertEqual(p['scale'],1)
        self.assertGreaterEqual(sum(p['type']=='house' for p in self.new),100)
        self.assertGreaterEqual(sum(p['type']=='building' for p in self.new),8)
    def test_grade_zero_real_curved_connections(self):
        self.assertEqual(self.audit['error_count'],0);self.assertEqual(self.audit['warning_count'],0);self.assertEqual(self.audit['road_components'],1)
        roads=self.world['roads'][self.n:];self.assertEqual(len(roads),10)
        links={tuple(sorted(pair)) for pair in self.baked['road_connections']}
        index=index_world(deepcopy(self.base))
        for i,r in enumerate(roads,self.n):
            self.assertEqual(r['id'],f'road-{i}');self.assertEqual(r['width'],WIDTH);self.assertEqual(r['lanes'],2);self.assertNotIn('elevation',r)
            anchors=[(p['x'],p['y']) for p in r['points']]
            self.assertGreater(abs(anchors[0][0]-anchors[-1][0]),18);self.assertEqual(anchors[0][1]+210,anchors[-1][1])
            self.assertTrue(candidate_clear(index,anchors),r['id'])
            self.assertGreaterEqual(sum(i in pair and min(pair)<self.n for pair in links),2)
        self.assertLessEqual(self.audit['peak_cell_assignments']['props'],125)
    def test_all_old_lot_access_and_new_contiguous_parcels(self):
        old=index_world(deepcopy(self.base));new=index_world(deepcopy(self.world))
        for p in self.base['props']:
            if p['type']=='parking' and 2600<p['x']<4100 and 800<p['y']<2300:
                self.assertEqual(old.nearest_street(center(p)),new.nearest_street(center(p)),p['id'])
        lots=[p for p in self.new if p['type']=='parking'];self.assertGreaterEqual(len(lots),8)
        for p in lots:
            shop=self.by[p['id'].removesuffix('-lot')+'-shop']
            self.assertAlmostEqual(gap(shape(p),shape(shop)),1.05,delta=.01)
            distance,key,q=new.nearest_street(center(p));self.assertGreaterEqual(int(key[5:]),self.n)
            self.assertLess(distance,26);self.assertGreaterEqual(distance,EDGE+4)
            self.assertTrue(any(r['id']==p['id'].replace('prop-ch-','region-').removesuffix('-lot')+'-shop-property' for r in self.world['regions']))
        for p in (p for p in self.new if p['type']=='house'):
            self.assertIn(p['id'].replace('prop-ch-','prop-ch-walk-'),self.by)
if __name__=='__main__':unittest.main()
