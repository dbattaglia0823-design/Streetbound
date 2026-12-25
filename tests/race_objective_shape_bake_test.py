"""Cross-language shape fixtures and actual production baked trigger roundtrip."""
import json
import sys
from pathlib import Path
from published_map_fixture import fixture_doc, road, bake
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from authored_races import authored_races, race_shape

cases=json.loads((ROOT/'tests/fixtures/race-objective-shapes.json').read_text())
for row in cases:
    center,world=row['center'],row['world']
    try:
        result=race_shape(row['shape'],center['x'],center['y'],world['width'],world['height'])
    except ValueError:
        assert not row['valid'],row['name']
    else:
        assert row['valid'] and result==row['shape'],row['name']

for bad_number in (float('nan'),float('inf'),float('-inf'),10**1000):
    try:race_shape([[bad_number,-4],[8,-4],[8,4],[-8,4]],100,100,600,600)
    except ValueError:pass
    else:raise AssertionError('Nonfinite shape accepted')

doc=fixture_doc(600,600)
doc['roads']=[road(0,[(50,100),(450,100)])]
doc['races']=[dict(id='race-shape-fixture',name='Shape trial',mode='sprint',
                   points=[dict(x=100,y=100,shape=cases[0]['shape']),
                           dict(x=200,y=100,shape=cases[2]['shape']),
                           dict(x=300,y=100)],
                   player_start=dict(x=100,y=90,rotation=0),enemy_starts=[])]
archive=bake(doc)
baked=archive['editor_races'][0]
assert baked['points']==doc['races'][0]['points'],baked
assert 'shape' not in baked['points'][2]
assert baked['player_start']==doc['races'][0]['player_start']
assert authored_races(json.loads(json.dumps(doc)),600,600)==archive['editor_races']
for bad in (None,[],[[0,0],[2,0],[0,2]]):
    corrupt=json.loads(json.dumps(doc))
    corrupt['races'][0]['points'][0]['shape']=bad
    try:authored_races(corrupt,600,600)
    except ValueError:pass
    else:raise AssertionError('Invalid explicit shape silently accepted')
print(f'RACE OBJECTIVE SHAPE BAKE: PASS ({len(cases)} shared cases, exact polygon and legacy circle roundtrip)')
