"""Publish actual native road + house edits twice, keeping the prior release immutable."""
import json,sys,tempfile
from pathlib import Path
from unittest.mock import patch
from publication_fixture import ROOT,seeded_project,selected,snapshot
import map_editor_server as server

doc=json.loads((ROOT/'.runtime/basic-editor-test/source.json').read_text())
house=next(p for p in doc['props'] if p.get('scaleX')==.9 and p.get('scaleY')==1.1)
with tempfile.TemporaryDirectory(prefix='streetbound-basic-') as tmp:
    work=seeded_project(Path(tmp),art=True,current=True)
    manifest,baked,source,initial_doc=selected(work)
    original=snapshot(work)
    original_house=next((p for p in json.loads(baked.read_bytes())['props'] if p.get('authoring_id')==house['id']),None)
    assert original_house or house.get('sourceAppearance'),'Native fixture did not choose actual map scenery'
    base=house.get('assetSize') or (original_house or house['sourceAppearance']).get('editor_base_size') or house['sourceAppearance']['size']
    with patch.object(server,'ROOT',work):
        for repeat in range(2):
            response=server.transactional_rebuild(doc,server.digest(baked));assert response['ok']
            updated_manifest,baked,source,source_doc=selected(work)
            data=json.loads(baked.read_bytes())
            prop=next(p for p in data['props'] if p.get('authoring_id')==house['id'])
            assert prop['p']==[round(house['x'],3),round(house['y'],3)]
            assert prop['size']==[round(base[0]*house.get('scale',1)*.9,3),round(base[1]*house.get('scale',1)*1.1,3)]
            assert prop['editor_scale_x']==.9 and prop['editor_scale_y']==1.1
            assert data['roads'][0]['anchors']==[[p['x'],p['y']] for p in doc['roads'][0]['points']]
            assert abs(data['roads'][0]['width']-doc['roads'][0]['width'])<.001
            from published_map_fixture import authored_road_records
            assert len(authored_road_records(doc,data))==len(doc['roads'])
            assert updated_manifest['id']==manifest['id']
            assert all((work/path).read_bytes()==payload for path,payload in original.items() if path!='worlds/active-world.json')
            house['x']+=.5
    print('BASIC EDITOR SAVE: PASS (actual archived house, reshaped road, separate road, repeated immutable bake)')
