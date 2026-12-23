"""Verify identities and gates from independent registries, including runtime-only bindings."""
import ast,re,json,sys,unittest
from pathlib import Path
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'art-source/skyline'))
sys.path.insert(0,str(ROOT/'tools'))
from project_asset_catalog import catalog
from master import master,editor_previews,queue,metrics,HERE,read,tracked,EXTENSIONS

class Inventory(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data=master()
        cls.rows={a['id']:a for a in cls.data['assets']}

    def test_scanned(self):
        self.assertEqual(set(self.data['resources']),{p for p in tracked() if Path(p).suffix.lower() in EXTENSIONS})
        self.assertFalse(self.data['unresolved'])
        self.assertEqual(len(self.rows),len(self.data['assets']))
        self.assertTrue(self.data['maps'][self.data['active']]['references']>0)
        self.assertEqual(len(self.data['builtins']),8)
        self.assertEqual(len(self.data['builtins']['game-tree']),2)
        self.assertEqual((HERE/'queue.csv').read_text(),queue(self.data))

    def test_previews(self):
        self.assertEqual((HERE/'previews.json').read_text(),editor_previews(self.data))
        previews=read(HERE/'previews.json')
        self.assertEqual({a['path']:a['preview'] for a in catalog(reviewed_preview=True) if 'preview' in a},previews)
        self.assertEqual(len([v for v in previews.values() if v.startswith('iso-')]),8)
        for relative,key in previews.items():
            self.assertTrue((ROOT/'assets'/relative).is_file())
            self.assertTrue((ROOT/'assets/Skyline'/(key+'.webp')).is_file())

    def test_vehicles(self):
        ids=[]
        for src in ['player_vehicle_catalog','player_vehicle_additions']:
            for v in read(ROOT/f'data/{src}.json')['vehicles']:
                r=self.rows[v['id']]
                self.assertEqual(r['path'],v['texture'][6:])
                self.assertEqual(r['category'],'Playable')
                self.assertIn(r['grade'],list('EDCBAS'))
                self.assertEqual(r['wheelbase_m'],v['wheelbase_m'])
                ids.append(v['id'])
        self.assertCountEqual(ids,read(HERE/'stock.json').keys())
        self.assertEqual({a['site'] for a in self.rows.values() if 'site' in a},{v['id'] for v in self.data['shops']})

    def test_slots_and_aliases(self):
        all_templates=[k for r in self.rows.values() for k in r.get('templates',[])]
        for p in read(ROOT/'data/upgrade_parts.json')['parts']:
            self.assertEqual(all_templates.count(p['id']),1)
        self.assertIn('bm-chassis-reinforced',all_templates)
        boxes=[v for k,v in self.data['resources'].items() if '/Shipping Containers/' in k]
        self.assertEqual(len(boxes),8)
        self.assertEqual(len(set(boxes)),1)
        self.assertEqual(self.data['resources']['assets/player_car.png'],self.data['resources']['Top-Down Porsche GT3 RS Blueprint.png'])
        self.assertEqual(len(set(self.data['paletteIndex'].values())),len({a['id'] for a in self.rows.values() if a.get('paletteId','').startswith('project-')}))
        self.assertEqual(set(self.data['templateIndex']),set(all_templates))

    def test_fleet_routes(self):
        code=(ROOT/'scripts/visual/skyline_assets.gd').read_text()
        mapping=json.loads(re.search(r'const FLEET := (\{[^}]+\})',code)[1])
        approved={a['path'].removeprefix('assets/'):k for k,a in self.rows.items()
                  if a.get('source','').endswith('fleet.py') and a['approved']}
        self.assertEqual(mapping,approved)
        for key in approved.values():
            self.assertTrue(self.rows[key]['rig'])
            self.assertIn('"'+key+'"',(ROOT/'tests/fleet_rig.gd').read_text())

    def test_fleet_geometry(self):
        from fleet_review import extract
        code=ast.parse((HERE/'fleet_bodies.py').read_text())
        data={a.targets[0].id:ast.literal_eval(a.value) for a in code.body if isinstance(a,ast.Assign)
              and isinstance(a.targets[0],ast.Name) and a.targets[0].id in {'STATIONS','TRAFFIC','CABINS'}}
        self.assertEqual(data['STATIONS'].keys(),data['CABINS'].keys())
        for key,points in data['STATIONS'].items():
            self.assertIn(key,self.rows)
            self.assertTrue(all(b[0]>a[0] for a,b in zip(points,points[1:])),key)
            self.assertTrue(all(0<width<=1.02 and z>0 for _,width,z in points),key)
            _,radius,front,back,rh,fh,sill,high,_,_=data['CABINS'][key]
            self.assertTrue(back<rh<fh<sill and radius*2<high,key)
            row=self.rows[key]
            if key in data['TRAFFIC']:
                _,length,wheelbase=data['TRAFFIC'][key]
                self.assertEqual(row['category'],'Traffic')
            else:
                length,wheelbase=row['length_m'],row['wheelbase_m']
            self.assertLess(front*length+radius,length*.5,key)
            self.assertGreater(front*length-wheelbase-radius,-length*.5,key)
        self.assertEqual(set(data['TRAFFIC'])|{'traffic-06','traffic-09'},
                         {k for k,row in self.rows.items() if row['category']=='Traffic'})
        record='RIG trial (50.0, 100.0) 20.0 90.0 []'
        self.assertEqual(extract([record,record])[1]['trial'][:2],(50,100))
        with self.assertRaises(ValueError):extract([record,record.replace('90.0','91.0')])

    def test_acceptance(self):
        for a in self.rows.values():
            if a['source']:self.assertTrue((ROOT/a['source']).is_file(),a['source'])
            if 'receipt' in a:
                self.assertTrue(a['validated'] and a['approved'] and a['integrated'],a['name'])
                self.assertEqual(a['validated'],all(a['receipt'].get(k) for k in ('game','geometry','tests')),a['name'])
                for p in a['aliases']:
                    if not p.startswith('assets/Skyline/'):continue
                    with Image.open(ROOT/p) as im:
                        self.assertLessEqual(max(im.size),768)
                        self.assertEqual(im.getchannel('A').getextrema(),(0,255))
            if a.get('option') and not a.get('receipt'):self.assertFalse(a['validated'])
        self.assertEqual(self.data['total']['remaining'],sum(a['suitable'] and not a['validated'] for a in self.rows.values()))
        self.assertEqual(self.data['total']['validated'],sum(len([r for r in self.rows.values() if r['validated'] and r['category']==cat]) for cat in self.data['groups']))

if __name__=='__main__':unittest.main()
