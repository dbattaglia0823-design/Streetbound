"""Editor race definitions must reach the real game archive unchanged."""
import json,shutil,subprocess,sys,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from authored_races import authored_races, vehicle_ids, loot_fields
stage = dict(series_name="Night Shift", series_step=1, series_length=2)
assert loot_fields(stage) == stage
for change in (dict(series_step=0),dict(series_step=3),dict(series_step=True),dict(series_name=" "),dict(repeatable=False)):
    try:
        loot_fields({**stage, **change})
    except ValueError:
        continue
    raise AssertionError(change)
from authored_markers import validate_series
validate_series([stage, stage, {**stage, "series_step":2}])
for broken in ([stage], [stage, {**stage, "series_step":2, "series_length":3}]):
    try:
        validate_series(broken)
    except ValueError:
        continue
    raise AssertionError(broken)
doc=json.loads((ROOT/'.runtime/race-editor-test/source.json').read_text())
selected_index=next(i for i,r in enumerate(doc['races']) if r['name']=='Editor Fixture Circuit')
expected=doc['races'][selected_index]
expected.update(loot_focus="rally",competition="rally",rotation_enabled=False)
from published_map_fixture import bake
baked=bake(doc)
race=next(r for r in baked['editor_races'] if r['id']==expected['id'])
validated=authored_races(doc,doc['world']['width'],doc['world']['height'])[selected_index]
assert race==validated,(race,validated)
assert race['points']==expected['points'] and race['id']==expected['id']
assert race['signup']==expected['signup'] and race['signup']['radius']==5
assert race["required_player_level"]==18
assert any(m['category']=='RACE' and m['name']==expected['name'] and m['position']==[expected['signup']['x'],expected['signup']['y']] for m in baked['pois'])
(ROOT/'.runtime/race-editor-test/baked-races.json').write_text(json.dumps([race]))
print('RACE EDITOR BAKE: PASS (race title, circuit, laps, checkpoints and game archive)')
# Godot reload represents JSON whole numbers as floating point.
reloaded=json.loads(json.dumps(doc),parse_int=float)
reloaded_races=authored_races(reloaded,doc['world']['width'],doc['world']['height'])
assert reloaded_races==authored_races(doc,doc['world']['width'],doc['world']['height'])
assert type(reloaded_races[selected_index]['required_player_level']) is int
print('RACE RELOAD INTEGRAL PROGRESSION: PASS')
for patch in [{'required_player_level':True},{'required_player_level':'1'},{'points':[{'x':0,'y':0}]},{'laps':1.5},{'checkpoint_radius':float('nan')},
              {'mode':'invalid'},{'opponent_pool':['nonexistent-car']},
              {'opponent_pool':['audi-rs3','audi-rs3']},{'reward_cash':-1},
              {'reward_player_xp':100001},{'reward_car_xp':1.5},
              {'required_player_level':0},{'required_player_level':101},{'required_player_level':2.5},
              {'multiplayer_reward_custom':'true'},
              {'multiplayer_reward_cash':9007199254740992},
              {'multiplayer_reward_player_xp':9007199254740992},
              {'multiplayer_reward_car_xp':9007199254740992},
              {'multiplayer_reward_part_chance':101},
              {'multiplayer_reward_part_chance':-1},
              {'multiplayer_reward_cash':1.5}]:
    invalid=json.loads(json.dumps(doc));invalid['races'][selected_index].update(patch)
    try:authored_races(invalid,doc['world']['width'],doc['world']['height'])
    except ValueError:pass
    else:raise AssertionError('Invalid race was accepted: '+str(patch))
# The old arbitrary multiplayer caps must not apply during baking.
high=json.loads(json.dumps(doc))
high['races'][selected_index].update(multiplayer_reward_custom=True,
    multiplayer_reward_cash=250000000,
    multiplayer_reward_player_xp=2800000,
    multiplayer_reward_car_xp=1600000,
    multiplayer_reward_part_chance=25)
retained=authored_races(high,doc['world']['width'],doc['world']['height'])[selected_index]
assert retained['multiplayer_reward_cash']==250000000
assert retained['multiplayer_reward_player_xp']==2800000
assert retained['multiplayer_reward_car_xp']==1600000
print('RACE EDITOR HIGH-PAYOUT VALIDATION: PASS')
print('RACE EDITOR VALIDATION: PASS')

# The eligible catalog is independent of the ten physical grid slots.
full=json.loads(json.dumps(doc))
full['races'][selected_index]['opponent_pool']=sorted(vehicle_ids())
assert len(full['races'][selected_index]['opponent_pool'])>128
assert authored_races(full,doc['world']['width'],doc['world']['height'])[selected_index]['opponent_pool']==full['races'][selected_index]['opponent_pool']
print('RACE EDITOR FULL CATALOG POOL: PASS')

# Read the separate actual native ten-opponent editor save, not a synthetic
# replacement for the existing zero-opponent downstream career fixture.
ten_doc=json.loads((ROOT/'.runtime/race-editor-test/source-ten.json').read_text())
ten_source=next(r for r in ten_doc['races'] if r['name']=='Editor Fixture Circuit')
ten_baked=next(r for r in bake(ten_doc)['editor_races'] if r['id']==ten_source['id'])
assert len(ten_baked['enemy_starts'])==10
assert ten_baked['enemy_starts']==ten_source['enemy_starts']
assert ten_baked['player_start']==ten_source['player_start']
print('RACE EDITOR TEN AI BAKE: PASS (actual native editor source, 11 physical placements)')
