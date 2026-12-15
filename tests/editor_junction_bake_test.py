"""Production T-junction regression, in a separate copy of the map."""
import json,shutil,subprocess,sys,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from junction_bake import build_junctions, simple_polygon

def junction_fixture(kind='track', surface='ASPHALT', square=False, shallow=False):
    # Two separately authored roads share a named endpoint. Use the
    # actual production baker rather than a mock polygon implementation.
    points = [[0,0],[100,0],[200,10] if shallow else [100,100]]
    roads = [
        dict(id=0,name='Main',start='a',end='b',kind='local',surface='ASPHALT',width=12,lanes=2,points=points[:2]),
        dict(id=1,name='Branch',start='b',end='c',kind=kind,surface=surface,width=12,lanes=2,points=points[1:]),
    ]
    if square: roads[1]['junctionStyle']='square'
    nodes=dict(zip(('a','b','c'),points))
    segments=[dict(road=i,a=road['points'][0],b=road['points'][1]) for i,road in enumerate(roads)]
    junctions, connections, _ = build_junctions(roads,nodes,segments,{'1,0':[0,1]})
    assert (0,1) in connections and len(junctions)==1, (kind,junctions,connections)
    junction=junctions[0]
    assert simple_polygon(junction['polygon']), junction
    return junction

for mixed in (junction_fixture(), junction_fixture(shallow=True)):
    assert mixed['track_access']
    assert not mixed.get('continuous_bend', False)
    assert all(a['control']==('none' if a['road']==1 else 'yield') for a in mixed['approaches'])
assert junction_fixture('driveway')['street_access']
assert junction_fixture('driveway').get('corner_style')!='square'
assert max(map(len,junction_fixture('driveway')['curbs']))>=13
assert junction_fixture('driveway',square=True)['corner_style']=='square'
assert junction_fixture('gravel','GRAVEL')['roads']==[0,1]
# Closed circular road has two arms even where the sampled path closes.
loop=[[100,100],[160,100],[200,140],[160,180],[100,180],[100,100]]
branch=[[50,100],[100,100]]
roads=[dict(id=0,name='Loop',start='a',end='a',kind='local',surface='ASPHALT',width=10,lanes=2,points=loop),
       dict(id=1,name='Branch',start='b',end='a',kind='local',surface='ASPHALT',width=10,lanes=2,points=branch)]
segments=[dict(road=i,a=a,b=b) for i,r in enumerate(roads) for a,b in zip(r['points'],r['points'][1:])]
junctions,connections,_=build_junctions(roads,{'a':loop[0],'b':branch[0]},segments,{'1,1':list(range(len(segments)))})
assert len(junctions)==1 and len(junctions[0]['approaches'])==3,junctions
assert {a['side'] for a in junctions[0]['approaches'] if a['road']==0}=={-1,1}
assert any(a==0 for a,b in roads[0]['marking_gaps']) and any(b>200 for a,b in roads[0]['marking_gaps'])
mixed=junction_fixture('gravel','GRAVEL',shallow=True)
assert mixed['road_end_join'] and mixed['road_end_halves'][0][2:]==mixed['road_end_halves'][1][2:][::-1]
assert all(simple_polygon(half) for half in mixed['road_end_halves'])
print('ROUNDED MIXED ROAD CONNECTIONS AND CLOSED ROAD SEAMS: PASS')
doc=json.loads((ROOT/'.runtime/road-edit-audit/junction-source.json').read_text())
with tempfile.TemporaryDirectory(prefix='streetbound-junction-') as temporary:
    work=Path(temporary);shutil.copytree(ROOT/'tools',work/'tools',ignore=shutil.ignore_patterns('__pycache__'))
    # Race validation needs the complete live roster in the isolated builder.
    (work/'data').mkdir(exist_ok=True)
    for catalog in ('player_vehicle_catalog.json', 'player_vehicle_additions.json'):
        shutil.copy2(ROOT/'data'/catalog, work/'data'/catalog)
    path=work/'map-editor/maps/morrow-coast.edits.world.json';path.parent.mkdir(parents=True);(work/'worlds').mkdir()
    path.write_text(json.dumps(doc))
    for prop in doc['props']:
        if prop.get('assetPath'):
            target=work/'assets'/prop['assetPath'];target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(ROOT/'assets'/prop['assetPath'],target)
    result=subprocess.run([sys.executable,'-B',str(work/'tools/build_morrow_coast.py')],cwd=work,capture_output=True,text=True,timeout=240)
    assert result.returncode==0,result.stdout+result.stderr
    baked=json.loads((work/'worlds/morrow-coast.world.json').read_text())
    branch=baked['roads'][-1]['id']
    assert any(0 in j['roads'] and branch in j['roads'] and len(j['approaches'])>=3 for j in baked['junctions']), 'Missing saved T-junction'
    assert any(set(c)=={0,branch} for c in baked['road_connections']), 'Junction missing from navigation graph'
    print('EDITOR JUNCTION BAKE: PASS (mid-road connection, automatic junction and navigation)')
