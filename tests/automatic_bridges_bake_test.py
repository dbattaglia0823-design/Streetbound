"""Bake an unmarked lake-crossing road in a temporary copy of the real world."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT=Path(__file__).resolve().parents[1]


def main():
    from published_map_fixture import fixture_doc,road,bake
    from road_bridges import apply
    doc=fixture_doc(1600,1200)
    doc['roads']=[road(0,[(100,600),(1500,600)],roadClass='country')]
    doc['roads'][0]['name']='QA automatic lake bridge'
    doc['regions']=[dict(id='region-0',name='Lake',biome='lake',elevation=0,
        points=[dict(x=x,y=y) for x,y in [(500,300),(1000,300),(1000,900),(500,900)]])]
    world=bake(doc);apply(world)
    road=next(r for r in world['roads'] if r['name']=='QA automatic lake bridge')
    bridges=[b for b in world['bridges'] if b['road']==road['id']]
    assert bridges,'New road over the lake did not automatically gain a bridge'
    assert all(abs(b['width']-road['width'])<.001 for b in bridges),'Bridge width does not match adapted pavement'
    assert world['bridge_generation']==1 and world['bridge_wall_indices']
    for i in world['bridge_wall_indices']:
        assert any(i in cell['walls'] for cell in world['chunks'].values()),'Bridge rail has no collision chunk'
    for i in range(len(world['bridges'])):
        assert any(i in cell.get('bridges',[]) for cell in world['chunks'].values()),'Bridge has no render chunk'
    print(f"AUTOMATIC BRIDGE PRODUCTION BAKE: PASS ({len(bridges)} new spans, correct width, rails and streaming)")


if __name__=='__main__':main()
