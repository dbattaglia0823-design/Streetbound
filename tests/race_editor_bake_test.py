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
expected=doc['races'][0]
expected.update(loot_focus="rally",competition="rally",rotation_enabled=False)
with tempfile.TemporaryDirectory(prefix='streetbound-race-') as tmp:
    work=Path(tmp);shutil.copytree(ROOT/'tools',work/'tools',ignore=shutil.ignore_patterns('__pycache__'))
    # Race validation needs the complete live roster in the isolated builder.
    (work/'data').mkdir(exist_ok=True)
    for catalog in ('player_vehicle_catalog.json', 'player_vehicle_additions.json'):
        shutil.copy2(ROOT/'data'/catalog, work/'data'/catalog)
    path=work/'map-editor/maps/morrow-coast.edits.world.json';path.parent.mkdir(parents=True);(work/'worlds').mkdir()
    path.write_text(json.dumps(doc))
    for prop in doc['props']:
        if prop.get('assetPath'):
            target=work/'assets'/prop['assetPath'];target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(ROOT/'assets'/prop['assetPath'],target)
    result=subprocess.run([sys.executable,'-B',str(work/'tools/build_morrow_coast.py')],cwd=work,capture_output=True,text=True,timeout=240)
    assert result.returncode==0,result.stdout+result.stderr
    baked=json.loads((work/'worlds/morrow-coast.world.json').read_text())
    race=next(r for r in baked['editor_races'] if r['id']==expected['id'])
    assert race==expected,(race,expected)
    assert race["required_player_level"]==18
    assert any(m.get('race',{}).get('id')==expected['id'] for m in baked['editor_markers'])
    (ROOT/'.runtime/race-editor-test/baked-races.json').write_text(json.dumps(baked['editor_races']))
    print('RACE EDITOR BAKE: PASS (race title, circuit, laps, checkpoints and game archive)')
# Godot reload represents JSON whole numbers as floating point.
reloaded=json.loads(json.dumps(doc),parse_int=float)
reloaded_races=authored_races(reloaded,doc['world']['width'],doc['world']['height'])
assert reloaded_races==authored_races(doc,doc['world']['width'],doc['world']['height'])
assert type(reloaded_races[0]['required_player_level']) is int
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
    invalid=json.loads(json.dumps(doc));invalid['races'][0].update(patch)
    try:authored_races(invalid,doc['world']['width'],doc['world']['height'])
    except ValueError:pass
    else:raise AssertionError('Invalid race was accepted: '+str(patch))
# The old arbitrary multiplayer caps must not apply during baking.
high=json.loads(json.dumps(doc))
high['races'][0].update(multiplayer_reward_custom=True,
    multiplayer_reward_cash=250000000,
    multiplayer_reward_player_xp=2800000,
    multiplayer_reward_car_xp=1600000,
    multiplayer_reward_part_chance=25)
retained=authored_races(high,doc['world']['width'],doc['world']['height'])[0]
assert retained['multiplayer_reward_cash']==250000000
assert retained['multiplayer_reward_player_xp']==2800000
assert retained['multiplayer_reward_car_xp']==1600000
print('RACE EDITOR HIGH-PAYOUT VALIDATION: PASS')
print('RACE EDITOR VALIDATION: PASS')

# The eligible catalog is independent of the six physical grid slots.
full=json.loads(json.dumps(doc))
full['races'][0]['opponent_pool']=sorted(vehicle_ids())
assert len(full['races'][0]['opponent_pool'])>128
assert authored_races(full,doc['world']['width'],doc['world']['height'])[0]['opponent_pool']==full['races'][0]['opponent_pool']
print('RACE EDITOR FULL CATALOG POOL: PASS')
