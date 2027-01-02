"""Production split regression; never overwrites the playable map."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
ROOT=Path(__file__).resolve().parents[1]
doc=json.loads((ROOT/'.runtime/road-edit-audit/source.json').read_text())
from published_map_fixture import active_archive
original=active_archive()['roads'][0]
from published_map_fixture import bake
data=bake(doc)
a,b=data['roads'][0],data['roads'][len(doc['roads'])-1]
assert a['anchors'][0]==original['anchors'][0] and b['anchors'][-1]==original['anchors'][-1]
assert a['anchors'][-1]==b['anchors'][0] and a['end']==b['start']
assert data['nodes'][b['end']]==original['anchors'][-1], 'Splitting moved the former shared endpoint'
print('ROAD SPLIT PRODUCTION BAKE: PASS (endpoints, new road, shared join and graph)')
