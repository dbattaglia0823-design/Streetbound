"""Shared read-only active-source lookup and isolated generic feature fixtures.
No historical map or mutable active pointer is required for these tests.
"""
import copy, json, hashlib, sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))

def active_paths():
    manifest=json.loads((ROOT/'worlds/active-world.json').read_text())
    assert manifest['mode']=='published'
    source=ROOT/manifest['source'].removeprefix('res://')
    archive=ROOT/manifest['archive'].removeprefix('res://')
    assert source.parent==archive.parent==ROOT/'worlds/published'
    assert hashlib.sha256(source.read_bytes()).hexdigest()==manifest['source_sha256']
    assert hashlib.sha256(archive.read_bytes()).hexdigest().startswith(archive.stem[6:26])
    return source,archive

def active_source():
    return json.loads(active_paths()[0].read_text())

def active_archive():
    return json.loads(active_paths()[1].read_text())

def fixture_doc(width=6400,height=4800):
    return dict(format='gdt.racing-world',version=2,name='Synthetic QA geometry',
                customMap=True,world=dict(width=width,height=height,seed=1847,base='grass'),
                roads=[],regions=[],props=[],markers=[],assets=[],races=[])

def road(id,xy,**extra):
    return dict(dict(id=f'road-{id}',name=f'Fixture Road {id}',roadClass='city',
                surface='asphalt',width=12,lanes=2,shoulder=2,smooth=True,markings=True,
                points=[dict(x=x,y=y) for x,y in xy]),**extra)

def bake(doc):
    from build_custom_test_world import make_archive
    draft=copy.deepcopy(doc);draft['customMap']=True
    return make_archive(draft)
