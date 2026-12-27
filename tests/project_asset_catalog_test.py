import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'tools'))
from project_asset_catalog import catalog,asset_id,building_file
from authored_map_import import _authoring_props
import authored_map_import as importer
from vehicle_asset_coverage_test import VehicleAssetCoverage  # also run strict vehicle inventory in CI


class ProjectAssetTests(unittest.TestCase):
    def test_catalog_rescans_nested_files_and_skips_sidecars_and_broken_images(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            folder=root/'assets/Buildings/New Folder'
            folder.mkdir(parents=True)
            self.assertEqual(catalog(root),[])
            image=folder/'CornerShop.png'
            image.write_bytes(b'\x89PNG\r\n\x1a\n'+b'\x00'*8+struct.pack('>II',800,400))
            (folder/'CornerShop.png.import').write_text('ignored')
            (folder/'broken.png').write_text('broken')
            first=catalog(root)
            self.assertEqual(len(first),1)
            self.assertEqual(first[0]['name'],'Corner Shop')
            self.assertEqual(first[0]['width'],800)
            (folder/'NewHouse.svg').write_text('<svg viewBox="0 0 120 180"/>')
            self.assertEqual(len(catalog(root)),2)
            self.assertEqual(catalog(root)[0]['id'],first[0]['id'])
            image.unlink()
            self.assertEqual(len(catalog(root)),1)

    def test_baked_props_keep_file_artwork_and_matching_collision_size(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            image=root/'assets/Buildings/New Shop.svg'
            image.parent.mkdir(parents=True)
            image.write_text('<svg viewBox="0 0 200 100"/>')
            relative='Buildings/New Shop.svg'
            doc={'props':[dict(id='prop-1',name='New shop',type='building',x=500,y=500,
                scale=1.5,rotation=45,assetId=asset_id(relative),assetPath=relative,assetSize=[22,11])]}
            with patch.object(importer,'ROOT',root):
                result=_authoring_props(doc)[0]
                self.assertEqual(result['asset_path'],relative)
                self.assertEqual(result['size'],[33,16.5])
                self.assertTrue(result['solid'])
                image.unlink()
                with self.assertRaisesRegex(ValueError,'(?i)missing'):_authoring_props(doc)

    def test_vehicle_art_is_solid_and_parking_scales(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            image=root/'assets/Vehicles/Police/Patrol.svg'
            image.parent.mkdir(parents=True)
            image.write_text('<svg viewBox="0 0 100 200"/>')
            relative='Vehicles/Police/Patrol.svg'
            self.assertEqual(catalog(root)[0]['collision'],'solid')
            self.assertEqual(catalog(root)[0]['type'],'decorative_vehicle')
            doc={'props':[dict(id='prop-car',type='decorative_vehicle',x=500,y=500,scale=1,rotation=90,assetId=asset_id(relative),assetPath=relative,assetSize=[2,5],assetCollision='none',drawOrder=3),dict(id='prop-lot',type='parking',x=520,y=520,scale=2,scaleX=1.5,scaleY=.5,rotation=0,drawOrder=-2)]}
            with patch.object(importer,'ROOT',root):
                vehicle,lot=_authoring_props(doc)
                self.assertTrue(vehicle['solid'])
                self.assertEqual(vehicle['size'],[2,5])
                # A fresh placement is 1.2 uniform and another 1.2 on width.
                doc['props'][0].update(scale=1.2,scaleX=1.2)
                enlarged=_authoring_props(doc)[0]
                self.assertAlmostEqual(enlarged['size'][0],2*1.2*1.2)
                self.assertAlmostEqual(enlarged['size'][1],5*1.2)
                self.assertTrue(enlarged['solid'])
                doc['props'][0].update(scale=1,scaleX=1)
                self.assertEqual(vehicle['asset_collision'],'solid')
                self.assertEqual(vehicle['asset_path'],relative)
                self.assertEqual(vehicle['editor_draw_order'],3)
                self.assertEqual(lot['size'],[114,28])
                self.assertEqual(lot['stall_direction'],'auto')
                doc['props'][1]['stallDirection']='horizontal'
                self.assertEqual(_authoring_props(doc)[1]['stall_direction'],'horizontal')
                doc['props'][1]['stallDirection']='invalid'
                with self.assertRaisesRegex(ValueError,'Invalid parking stall direction'):
                    _authoring_props(doc)
                doc['props'][1]['stallDirection']='vertical'
                self.assertFalse(lot['solid'])
                self.assertTrue(lot['editor_clip_pavement'])
                self.assertEqual(lot['editor_draw_order'],-2)
                doc['props'][0]['assetCollision']='solid'
                self.assertTrue(_authoring_props(doc)[0]['solid'])

    def test_alley_crossing_does_not_turn_rounded_corner_into_intersection(self):
        from junction_bake import build_junctions
        def fixture(with_alley):
            rows=[('West', [10,100], [100,100], 'local'), ('North',[100,100],[100,10],'local')]
            if with_alley:rows.append(('Driveway',[70,130],[130,70],'alley'))
            roads=[]; nodes={}; segments=[]
            for i,(name,a,b,kind) in enumerate(rows):
                start,end=tuple(a),tuple(b)
                nodes[start]=a; nodes[end]=b
                roads.append(dict(id=i,name=name,start=start,end=end,points=[a,b],kind=kind,width=12 if kind=='local' else 5,lanes=2 if kind=='local' else 1,surface='ASPHALT'))
                segments.append(dict(road=i,a=a,b=b))
            grid={f'{x},{y}':list(range(len(segments))) for x in range(3) for y in range(3)}
            junctions,connections,_=build_junctions(roads,nodes,segments,grid,True)
            return roads,junctions,connections
        original,junctions,_=fixture(False)
        roads,joined,connections=fixture(True)
        corner=next(j for j in joined if not j.get('alley_access'))
        self.assertTrue(corner['continuous_bend'])
        self.assertEqual(corner['polygon'],junctions[0]['polygon'])
        self.assertEqual(roads[0]['marking_gaps'],original[0]['marking_gaps'])
        self.assertEqual(roads[1]['marking_gaps'],original[1]['marking_gaps'])
        self.assertTrue(any(j.get('alley_access') for j in joined))
        self.assertIn((0,2),connections)

    def test_short_connector_corner_setbacks_do_not_overlap(self):
        from junction_bake import build_junctions
        points=[([10,100],[110,100]),([110,100],[110,125]),([110,125],[210,125])]
        roads=[]; nodes={}; segments=[]
        for i,(a,b) in enumerate(points):
            start,end=tuple(a),tuple(b)
            nodes[start]=a; nodes[end]=b
            roads.append(dict(id=i,name='Corner',start=start,end=end,points=[a,b],kind='local',width=12,lanes=2,surface='ASPHALT'))
            segments.append(dict(road=i,a=a,b=b))
        grid={f'{x},{y}':list(range(len(segments))) for x in range(5) for y in range(5)}
        junctions,_,_=build_junctions(roads,nodes,segments,grid,True)
        self.assertEqual(sum(bool(j.get('continuous_bend')) for j in junctions),2)
        gaps=roads[1]['bend_gaps']
        self.assertEqual(len(gaps),2)
        self.assertGreater(gaps[1][0]-gaps[0][1],1.9)

    def test_paths_stay_inside_the_building_library(self):
        for path in ['../secret.png','Buildings/../secret.png','Buildings\\x.png',
            'Buildings/x.txt','Vehicles/../secret.png','Buildings/http://x.png']:
            with self.assertRaises(ValueError):building_file(path)


if __name__=='__main__':unittest.main()
