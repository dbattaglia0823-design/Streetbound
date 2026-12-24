extends RefCounted
## Game-owned, deterministic, explicitly opted-in map event policy. No arbitrary author or
## network multipliers. Controllers verify the timed claim and escape first.
# Keep the original Haven public API/claim namespace and deterministic seed.
const WORLD_ID:="haven-reach.world.json"
const CROWN_WORLD_ID:="crown-harbor.world.json"
const POLICIES={
	WORLD_ID:{"prefix":"haven-dynamic","config":"res://data/dynamic_events.json"},
	CROWN_WORLD_ID:{"prefix":"crown-dynamic","config":"res://data/crown_harbor_dynamic_events.json"}
}

static func claim_prefix(world_id:String)->String:
	return str(POLICIES.get(world_id,{}).get("prefix",""))

static func policy(world_id:String)->Dictionary:
	var path:=str(POLICIES.get(world_id,{}).get("config",""))
	if path.is_empty() or not FileAccess.file_exists(path):return {}
	var parsed:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or parsed.get("version",0)!=1 or parsed.get("world_id","")!=world_id:return {}
	# All opted-in maps share the same slot length / global anti-farming
	# high-water, so switching maps cannot create a second bonus.
	if parsed.get("slot_seconds",0)!=360:return {}
	return parsed
const CASH_MULTIPLIER:=1.5
const DRIVER_XP_MULTIPLIER:=1.5
const CAR_XP_MULTIPLIER:=1.5
const REP_MULTIPLIER:=1.5
const HEAT_BONUS:=2
const MAX_HEAT:=5
const MAX_RECENT_CLAIMS:=64
# Additional limited improvement even above the existing top quality row.
# Common 7%, Uncommon 16%, Rare 31%, Epic 30%, Legendary 16%.
const TOP_WEIGHTS:=[70,160,310,300,160]

static func heat(base:int)->int:
	return mini(MAX_HEAT,clampi(base,0,MAX_HEAT)+HEAT_BONUS)

static func payout_bonus(base:int,ceiling:int)->int:
	# Exact integer round-half-up 3/2; adding only available room avoids
	# overflow even at the native integer or JSON-safe reward ceiling.
	if base<=0 or ceiling<=0:return 0
	var bounded:=mini(base,ceiling)
	@warning_ignore("integer_division")
	var extra:int=bounded/2+bounded%2
	return bounded+mini(ceiling-bounded,extra)

static func loot_rule(normal:Dictionary)->Dictionary:
	var result:=normal.duplicate(true)
	var quality:=clampi(int(normal.get("quality",0)),0,4)
	# Change rarity odds only: original quality still controls rolled item
	# potency. Explicit Parts off and the one-part quantity remain intact.
	result["dynamic_quality"]=mini(4,quality+1)
	result["dynamic_top"]=quality==4
	return result

static func summary()->String:
	return "1.5× CASH / DRIVER XP / CAR XP / REP   •   BETTER PART ODDS   •   +2 HEAT (MAX 5)"

static func valid_world(world_id:String)->bool:
	return POLICIES.has(world_id) and FileAccess.file_exists(str(POLICIES[world_id].config))

static func valid_event_key(key:String)->bool:
	var world_id:=key.get_slice("::",0)
	return valid_world(world_id) and key.begins_with(world_id+"::") and key.length()>world_id.length()+2

static func valid_claim_id(id:String)->bool:
	if id.length()>150:return false
	var fields:=id.split(":",true)
	if fields.size()!=4 or fields[0] not in ["haven-dynamic","crown-dynamic"] or fields[2] not in ["race","robbery"]:return false
	var slot:=str(fields[1])
	if slot.is_empty() or slot.length()>12 or not slot.is_valid_int() or int(slot)<=0 or str(int(slot))!=slot:return false
	var target:=str(fields[3])
	if target.is_empty():return false
	for c in target:
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_./".contains(c):return false
	return true

static func matches_claim(id:String,world_id:String,kind:String,target:String)->bool:
	if not valid_world(world_id) or not valid_claim_id(id):return false
	var fields:=id.split(":",true)
	return fields[0]==claim_prefix(world_id) and fields[2]==kind and fields[3]==target

static func claim_slot(id:String)->int:
	return int(id.get_slice(":",1)) if valid_claim_id(id) else -1
