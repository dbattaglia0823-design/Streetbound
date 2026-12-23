"""Mountain source validation and two real production saves in isolation."""
import copy
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from mountain_barriers import validate_polygon,validate_barriers


class MountainBarrierTests(unittest.TestCase):
    def test_unsafe_geometry_and_roads_are_rejected(self):
        with self.assertRaises(ValueError):validate_polygon([[0,0],[100,100],[0,100],[100,0]])
        region=dict(kind='mountain',barrier=True,elevation=80,points=[[0,0],[100,0],[100,100],[0,100]])
        with self.assertRaisesRegex(ValueError,'blocks Test road'):
            validate_barriers([dict(points=[[-100,50],[200,50]],width=10,name='Test road')],[region],[],dict(position=[200,200]))
        with self.assertRaisesRegex(ValueError,'player start'):
            validate_barriers([],[region],[],dict(position=[50,50]))
        validate_barriers([dict(points=[[-100,150],[200,150]],width=10,name='Test road')],[region],[],dict(position=[200,200]))

    def test_two_saved_bakes_preserve_solid_height_outline_and_sparse_id(self):
        from published_map_fixture import fixture_doc,road,bake
        doc=fixture_doc()
        doc['roads']=[road(0,[(500,500),(1000,500)])]
        doc['regions'].append(dict(id='region-200',name='Mountain boundary',biome='mountain',elevation=110,barrier=True,
            points=[dict(x=0,y=2800),dict(x=170,y=2800),dict(x=210,y=3150),dict(x=160,y=3600),dict(x=0,y=3600)]))
        def check(world):
            index=next(i for i,t in enumerate(world['terrain']) if t.get('editor_name')=='Mountain boundary')
            mountain=world['terrain'][index]
            self.assertTrue(mountain['barrier']);self.assertEqual(mountain['elevation'],110)
            self.assertEqual(mountain['points'],[[p['x'],p['y']] for p in doc['regions'][-1]['points']])
            self.assertGreater(sum(any(t.get('source_index')==index and t.get('barrier') for t in cell['terrain']) for cell in world['chunks'].values()),4)
            self.assertTrue(any(t.get('barrier') for cell in world['chunks'].values() for t in cell['terrain']))
        first=bake(doc);check(first)
        second=bake(json.loads(json.dumps(doc)));check(second)
        self.assertEqual(first['roads'],second['roads']);self.assertEqual(first['terrain'],second['terrain'])

if __name__=='__main__':unittest.main()
