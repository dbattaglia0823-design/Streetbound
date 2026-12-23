"""Bake the native editor's actual shaped roads in an isolated Morrow copy."""
import json
import math
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
native = json.loads((ROOT/'.runtime/road-shapes/source.json').read_text())
from published_map_fixture import fixture_doc
doc=fixture_doc()
first = len(doc['roads'])
for index, road in enumerate(native['roads']):
    road['id'] = f'road-{first+index}'
    road['name'] = f'Shape tool regression {index}'
    doc['roads'].append(road)

from published_map_fixture import bake
archive=bake(doc)
shaped = [next(r for r in archive['roads'] if r['name'] == source['name']) for source in native['roads']]
for index, source in enumerate(native['roads']):
    baked = shaped[index]
    expected = [[p['x'], p['y']] for p in source['points']]
    assert baked['anchors'] == expected, (index, baked['anchors'], expected)
    assert any(any(archive['segments'][s]['road'] == baked['id'] for s in c['segments']) for c in archive['chunks'].values()), 'Road missing from chunk index'
circle = shaped[2]
assert circle['start'] == circle['end'], 'Circular road must have a continuous traffic seam'
assert circle['points'][0] == circle['points'][-1]
assert max(abs(math.dist(p, (1400, 950))-80) for p in circle['points']) < .02
initial = [circle['points'][1][k]-circle['points'][0][k] for k in (0, 1)]
final = [circle['points'][-1][k]-circle['points'][-2][k] for k in (0, 1)]
assert sum(a*b for a, b in zip(initial, final))/math.hypot(*initial)/math.hypot(*final) > .99
assert any(circle['id'] in j['roads'] and shaped[3]['id'] in j['roads'] for j in archive['junctions']), 'Roundabout entry lacks a junction'
print('ROAD SHAPE BAKE: PASS (curves, circle radius, smooth seam, junction and streamed chunks)')
