"""Preserve the selected authored house's artwork and nonuniform transforms."""
import json
from pathlib import Path
from published_map_fixture import active_archive,bake
ROOT=Path(__file__).resolve().parents[1]
doc=json.loads((ROOT/'.runtime/road-edit-audit/asset-source.json').read_text())
edited=next(p for p in doc['props'] if p.get('scaleX')==.8 and p.get('scaleY')==.6)
original=next(p for p in active_archive()['props'] if p.get('authoring_id')==edited['id'])
baked=bake(doc)
prop=next(p for p in baked['props'] if p.get('authoring_id')==edited['id'])
assert prop['kind']==original['kind'] and prop['seed']==original['seed']
assert prop.get('asset_kind')==original.get('asset_kind')
assert prop.get('asset_path')==original.get('asset_path')
base=edited.get('assetSize') or original['editor_base_size']
for actual,unit,axis in zip(prop['size'],base,[.8,.6]):
    assert abs(actual-unit*edited.get('scale',1)*axis)<.0011,(actual,unit,axis)
assert prop['editor_scale_x']==.8 and prop['editor_scale_y']==.6
assert prop['editor_type']==edited['type']
print('EDITOR ASSET BAKE: PASS (exact existing artwork, XY dimensions and reload metadata)')
