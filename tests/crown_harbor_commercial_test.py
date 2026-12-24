"""Player-inspired contiguous parcel geometry: no stall zone under building."""
from copy import deepcopy
import json,sys,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'tools'))
from crown_harbor_commercial import commercial_parcels
from build_crown_harbor import shape
from haven_commercial_access import gap
from haven_parking_layout import edges, ds, separated

def inside(poly, pt):
    if min(ds(pt,a,b) for a,b in edges(poly))<=.002:return True
    x,y=pt
    return sum((a[1]>y)!=(b[1]>y) and x<(b[0]-a[0])*(y-a[1])/(b[1]-a[1])+a[0] for a,b in edges(poly))%2==1

class Commercial(unittest.TestCase):
    def test_all_named_parcels_fit_and_preserve_original_mission_and_parking(self):
        original=json.loads((ROOT/'worlds/published/source-a630942de573322b7b1c.world.json').read_bytes())
        d=deepcopy(original);result=commercial_parcels(d)
        p={v['id']:v for v in d['props']};o={v['id']:v for v in original['props']}
        regions={v['id']:v for v in d['regions']}
        self.assertEqual(result['sites'],22)
        self.assertEqual(result['removed_detached_walks'],22)
        self.assertEqual(d['markers'],original['markers']);self.assertEqual(d['races'],original['races']);self.assertEqual(d['roads'],original['roads'])
        for key in result['site_ids']:
            stem=key.removeprefix('prop-ch-site-');lot='prop-ch-lot-'+stem
            self.assertEqual({x:v for x,v in o[lot].items() if x!='stallDirection'},{x:v for x,v in p[lot].items() if x!='stallDirection'});self.assertEqual(p[lot]['stallDirection'],'vertical');self.assertNotIn('prop-ch-walk-site-'+stem,p)
            # Real collider separated from paint by a narrow safe clearance.
            self.assertAlmostEqual(gap(shape(p[key]),shape(p[lot])),.85,delta=.002)
            self.assertTrue(separated(shape(p[key]),shape(p[lot]),.8))
            self.assertEqual({k:v for k,v in o[key].items() if k not in ('x','y')},{k:v for k,v in p[key].items() if k not in ('x','y')})
            region=regions['region-commercial-parcel-'+stem]
            self.assertEqual(region['biome'],'asphalt')
            poly=[(v['x'],v['y']) for v in region['points']]
            for corner in (*shape(p[key]),*shape(p[lot])):self.assertTrue(inside(poly,corner),(key,corner))
        for key in o.keys() & p.keys():
            if key not in result['site_ids'] and not key.startswith('prop-ch-lot-'):self.assertEqual(o[key],p[key])

if __name__=='__main__':unittest.main()
