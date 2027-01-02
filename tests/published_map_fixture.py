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

def authored_road_records(source,archive):
    """Verify every baked section retains one valid source identity; return
    one authoritative record per authored road (original anchors for split
    grades). Appended pieces are not extra authored roads."""
    rows=archive["roads"]
    groups={}
    for index,section in enumerate(rows):
        assert section["id"]==index
        origin=section.get("editor_grade_source_id",index)
        assert isinstance(origin,int) and 0<=origin<len(source["roads"])
        groups.setdefault(origin,[]).append(section)
    assert set(groups)==set(range(len(source["roads"])))
    records=[]
    for origin,road in enumerate(source["roads"]):
        sections=groups[origin]
        first=sections[0]
        assert first["id"]==origin
        anchors=first.get("editor_grade_source",{}).get("anchors",first["anchors"])
        expected=[[p["x"],p["y"]] for p in road["points"]]
        assert len(anchors)==len(expected) and all(abs(a-b)<.001 for axy,bxy in zip(anchors,expected) for a,b in zip(axy,bxy)),(road["id"],anchors,expected)
        for a,b in zip(sections,sections[1:]):
            assert a["end"]==b["start"] and all(abs(p-q)<.005 for p,q in zip(a["points"][-1],b["points"][0])),(road["id"],a["id"],b["id"])
        records.append(first)
    return records
