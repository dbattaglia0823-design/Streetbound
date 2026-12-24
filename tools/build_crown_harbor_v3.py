"""Deterministically author the Crown Harbor V3 motorsport revision.

The exact guarded V2.1 release remains immutable. Only the north GP
and selected eastern development are replaced, never an editable player
copy, any other map, or the current normal Play selection.
"""
from __future__ import annotations
import argparse,hashlib,json
from pathlib import Path
from crown_harbor_silverstone import replace_northern_gp
from crown_harbor_suzuka import reclaim_east_for_suzuka

ROOT=Path(__file__).resolve().parents[1]
BASE=ROOT/'worlds/published/source-20dacf11747a0d0588e0.world.json'
BASE_SHA='383ac0026f0ce15fa9e4fe4e8fb10a46dbc58e6a05b5efaec8380b2071b30c74'
BASE_ARCHIVE_SHA='20dacf11747a0d0588e0a199a1602cfa4be4eab688c62d897a4bfbc7b1e2c6eb'


def build_v3(report=False):
    raw=BASE.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=BASE_SHA:raise ValueError('Immutable guarded Crown V2.1 source differs')
    before=json.loads(raw);world=replace_northern_gp(json.loads(raw))
    world=reclaim_east_for_suzuka(world)
    assert world['world']==before['world']
    assert [r['id'] for r in world['roads']]==[r['id'] for r in before['roads']]
    if report:
        for label,doc in [('Guarded V2.1',before),('V3',world)]:
            print(label,'roads',len(doc['roads']),'props',len(doc['props']),'regions',len(doc['regions']),
                  'buildings',sum(p['type'] in ('building','house') for p in doc['props']),
                  'lots',sum(p['type']=='parking' for p in doc['props']),'races',len(doc['races']),flush=True)
    return world


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--output',type=Path,default=ROOT/'map-editor/maps/crown-harbor.world.json')
    args=p.parse_args();world=build_v3(report=True)
    args.output.write_text(json.dumps(world,sort_keys=True,separators=(',',':'),allow_nan=False)+'\n')

if __name__=='__main__':main()
