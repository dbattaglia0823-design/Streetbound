"""Deterministically author Crown Harbor V2, no publication or activation.

The immutable V1 exact source is deliberately retained. The first version
can still be regenerated with build_crown_harbor.py, and the current V2 is
composed from that verified source. The builder never modifies player drafts.
"""
from __future__ import annotations
import argparse,hashlib,json
from pathlib import Path
from crown_harbor_city_v2 import improve_city
from crown_harbor_east_v2 import improve_east
from crown_harbor_ring import add_ring
from crown_harbor_commercial import commercial_parcels

ROOT=Path(__file__).resolve().parents[1]
BASE=ROOT/'worlds/published/source-a630942de573322b7b1c.world.json'
BASE_SHA='14177732716a87e300c39b980e7762ba5356e8eeb62131088cc1bda8ed299aaa'


def build_v2(report=False):
    raw=BASE.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=BASE_SHA:raise ValueError('Immutable Crown V1 source differs')
    d=json.loads(raw)
    for edit in (improve_city,improve_east,add_ring):
        old=len(d['roads']);d=edit(d)
        # Keep IDs stable and consistent with native indexed road arrays.
        for i,r in enumerate(d['roads'][old:],old):r['id']=f'road-{i}'
        if report:print(edit.__name__,len(d['roads']),len(d['props']),len(d['regions']),flush=True)
    commercial= commercial_parcels(d)
    # The native authored compiler supports 220 regions. East has a grass
    # base already, so shed only redundant new decorative grass patches
    # if needed; retain their palms and every old region, road and lot.
    excess=max(0,len(d['regions'])-220)
    optional=[r for r in d['regions'] if r.get('name')=='Seabreeze private garden']
    if excess>len(optional):raise ValueError('Crown V2 region budget exceeded')
    if excess:
        drop={r['id'] for r in sorted(optional,key=lambda r:r['id'])[:excess]}
        d['regions']=[r for r in d['regions'] if r['id'] not in drop]
        if report:print('Redundant East grass-on-grass patches omitted',excess,flush=True)
    if report:print('commercial_properties',commercial,flush=True)
    assert d['world']==json.loads(raw)['world']
    return d


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--output',type=Path,default=ROOT/'map-editor/maps/crown-harbor.world.json')
    args=p.parse_args()
    world=build_v2(report=True)
    args.output.write_text(json.dumps(world,sort_keys=True,separators=(',',':'),allow_nan=False)+'\n')

if __name__=='__main__':main()
