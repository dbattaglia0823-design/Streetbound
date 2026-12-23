"""Bake the native interaction-test draft using the real builder in a copy.

Run tests/native_editor_interaction_test.gd first. No playable files are modified.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from authored_races import authored_races
def run():
    source=ROOT/'.runtime/native-editor-audit/source.json'
    doc=json.loads(source.read_text(encoding='utf-8'))
    # Fast schema validation before copying the builder or baking the world.
    races=authored_races(doc,doc['world']['width'],doc['world']['height'])
    linked=next(r for r in races if r['name']=='Native linked sprint')
    assert type(linked['required_player_level']) is int and linked['required_player_level']==17
    print('NATIVE EDITOR RACE SOURCE SCHEMA: PASS',flush=True)
    from published_map_fixture import bake
    baked=bake(doc)
    expected=[[p['x'],p['y']] for p in doc['roads'][-1]['points']]
    assert any(road['anchors']==expected for road in baked['roads']), 'Native road anchors changed during bake'
    region=doc['regions'][-1]
    expected_region=[[p['x'],p['y']] for p in region['points']]
    assert any(t['kind']==region['biome'] and t['points']==expected_region for t in baked['terrain']), 'Native terrain missing'
    assert any(m['type']=='traffic_spawn' and [m['x'],m['y']]==[1050,1050] for m in baked['editor_game_markers']), 'Native standalone marker missing'
    race=next(r for r in doc['races'] if r['name']=='Native linked sprint')
    assert len(race['points'])==3, 'Native linked race must contain start, checkpoint and finish'
    markers=[m for m in baked['pois'] if m['category']=='RACE' and m['name']==race['name']]
    assert len(markers)==1, 'Expected exactly one playable race start'
    assert markers[0]['position']==[race['points'][0]['x'],race['points'][0]['y']], 'Race start marker moved during bake'
    baked_race=next(r for r in baked['editor_races'] if r['id']==race['id'])
    assert baked_race['points']==race['points'], 'Linked route gates changed during bake'
    assert baked_race['required_player_level']==17, 'Recovered driver-level lock lost during bake'
    assert not any(m.get('properties',{}).get('race_id')==race['id'] for m in doc['markers']), 'Duplicate standalone race gates'
    assert baked['chunks'] and baked['road_connections']
    print('NATIVE EDITOR PRODUCTION BAKE: PASS (road, chosen terrain, standalone marker, linked race, streaming and connections)')

if __name__=='__main__':run()
