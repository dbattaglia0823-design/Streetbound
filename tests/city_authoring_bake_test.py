"""Bake sidewalks in an isolated world and verify streamed assignments."""
import json,math,shutil,subprocess,sys,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from building_footprints import overlaps
a={'kind':'house','p':[0,0],'size':[10,20],'angle':0,'radius':12}
b={**a,'p':[10,0]}
assert not overlaps(a,b),'Touching building walls must be allowed'
assert overlaps(a,{**b,'p':[9,0]}),'Penetrating building footprints must be rejected'
assert not overlaps({**a,'angle':math.pi/2},{**b,'angle':math.pi/2,'p':[0,10]})
doc=json.loads((ROOT/'.runtime/road-edit-audit/city-source.json').read_text())
from published_map_fixture import bake
baked=bake(doc)
authored=doc['props'][-1]
assert authored['type']=='sidewalk'
index=next(i for i,p in enumerate(baked['props']) if p['authoring_id']==authored['id'])
p=baked['props'][index]
assert p['sidewalk_width']==3 and len(p['sidewalk_points'])==3 and not p['solid']
assert p['size']==[303,203]
for x,y in [(900,900),(1200,900),(1200,1100)]:
    assert index in baked['chunks'][f'{int(x//192)},{int(y//192)}']['props'],'Sidewalk missing from crossed chunk'
(ROOT/'.runtime/road-edit-audit/city-bake.world.json').write_text(json.dumps(baked))
print('CITY AUTHORING BAKE: PASS (wall clearance, full path, traffic isolation and streamed cells)')
