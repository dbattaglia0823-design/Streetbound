"""Crown Harbor V2.1 water-edge safety rail authoring, no publication.

Apply only explicit editable native guardrail paths to the exact, retained
V2 release. Every former map record, gameplay event and lot is preserved.
"""
from __future__ import annotations
import argparse,hashlib,json
from pathlib import Path
from crown_harbor_ring_guardrails import add_ring_guardrails

ROOT=Path(__file__).resolve().parents[1]
BASE=ROOT/'worlds/published/source-abb4f54d0225dae55be7.world.json'
BASE_SHA='386c6d65cf6a3ce82f0733c44fddc1650135098becc225d38c37baa5004f8f0e'
BASE_ARCHIVE_SHA='abb4f54d0225dae55be784808ece974816804b491fbeaf42967fa724fcf59062'


def build_guarded(report=False):
    raw=BASE.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=BASE_SHA:raise ValueError('Immutable Crown V2 source differs')
    d=json.loads(raw);old_count=len(d['props'])
    result=add_ring_guardrails(d)
    if isinstance(result,dict) and 'props' in result:d=result
    if report:print('Crown V2.1 added guardrail paths',len(d['props'])-old_count,flush=True)
    return d


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--output',type=Path,default=ROOT/'map-editor/maps/crown-harbor.world.json')
    args=p.parse_args();world=build_guarded(report=True)
    args.output.write_text(json.dumps(world,sort_keys=True,separators=(',',':'),allow_nan=False)+'\n')

if __name__=='__main__':main()
