"""Actual current authored source -> two independent custom compiler passes.
Tests edited road widths, new geometry, marker and asset IDs without mutating release data.
"""
import copy,json,unittest
from published_map_fixture import ROOT,active_source,active_paths,bake,road

class RebuildStability(unittest.TestCase):
    def test_published_source_repeated_bakes(self):
        files=[ROOT/'worlds/active-world.json',*active_paths()]
        before={p:p.read_bytes() for p in files}
        doc=active_source()
        doc['roads'][0]['name']='QA Main Edit'
        doc['roads'][0]['width']=14.25
        doc['roads'].append(road(999,[(150,100),(300,100)],name='QA Added Road'))
        doc['markers'].append(dict(id='marker-qa-checkpoint',type='checkpoint',name='QA checkpoint',x=200,y=100,rotation=0,properties={}))
        extra=copy.deepcopy(next(p for p in doc['props'] if p.get('assetPath') and p['type']=='building'))
        extra.update(id='prop-qa-building',name='QA new building',x=100,y=100)
        doc['props'].append(extra)
        first=bake(doc)
        reopened=json.loads(json.dumps(doc))
        second=bake(reopened)
        for key in ('roads','nodes','segments','terrain','props','editor_markers','road_connections','junctions','chunks'):
            self.assertEqual(first[key],second[key],key)
        self.assertEqual(second['roads'][0]['width'],14.25)
        self.assertEqual(sum(r['name']=='QA Added Road' for r in second['roads']),1)
        self.assertTrue(any(m['name']=='QA checkpoint' for m in second['editor_markers']))
        asset=next(p for p in second['props'] if p.get('authoring_id')=='prop-qa-building')
        self.assertEqual(asset['asset_path'],extra['assetPath'])
        self.assertTrue(asset['solid'])
        self.assertEqual(before,{p:p.read_bytes() for p in files})
if __name__=='__main__':unittest.main()
