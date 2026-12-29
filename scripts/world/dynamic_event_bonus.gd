extends RefCounted
## Game-owned, deterministic, explicitly opted-in map event policy. No arbitrary author or
## network multipliers. Controllers verify the timed claim and escape first.
# Keep the original Haven public API/claim namespace and deterministic seed.
const WORLD_ID:="haven-reach.world.json"
const CROWN_WORLD_ID:="crown-harbor.world.json"
const TESTING_WORLD_ID:="map-1795996713-455-1496614044.world.json"
const POLICIES={
	WORLD_ID:{"prefix":"haven-dynamic","config":"res://data/dynamic_events.json"},
	CROWN_WORLD_ID:{"prefix":"crown-dynamic","config":"res://data/crown_harbor_dynamic_events.json"},
	TESTING_WORLD_ID:{"prefix":"testing-dynamic","config":"res://data/testing_map_dynamic_events.json"}
}

static func claim_prefix(world_id:String)->String:
	return str(POLICIES.get(world_id,{}).get("prefix",""))

# Game-authored, read-only resources. Cache both valid and rejected policy
# lookups; frequent HUD/receipt checks never reparse JSON. Return copies from
# the public accessor so callers cannot mutate the shared accepted policy.
static var _policy_cache:Dictionary={}

static func _whole_number(value:Variant,lo:int,hi:int)->bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value)) and float(value)>=lo and float(value)<=hi

static func _safe_id(value:Variant)->bool:
	if not value is String or value.is_empty() or value.length()>96:return false
	for c in value:
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.".contains(c):return false
	return true

static func _id_list(value:Variant,prefix:String,limit:int)->bool:
	if not value is Array or value.size()>limit:return false
	var seen:Dictionary={}
	for id in value:
		if not _safe_id(id) or not str(id).begins_with(prefix) or seen.has(id):return false
		seen[id]=true
	return true

static func validate_policy(world_id:String,parsed:Variant)->bool:
	if not POLICIES.has(world_id) or not parsed is Dictionary or parsed.get("version",0)!=1 or parsed.get("world_id","")!=world_id:return false
	# Cross-map anti-farming relies on one global UTC slot length.
	if not _whole_number(parsed.get("slot_seconds"),360,360):return false
	var shortest:Variant=parsed.get("minimum_window_seconds")
	var longest:Variant=parsed.get("maximum_window_seconds")
	if not _whole_number(shortest,60,300) or not _whole_number(longest,60,300) or float(longest)<float(shortest):return false
	var races:Variant=parsed.get("race_ids")
	var contacts:Variant=parsed.get("robbery_contact_ids")
	if not _id_list(races,"race-",32) or not _id_list(contacts,"marker-",16) or (races.is_empty() and contacts.is_empty()):return false
	if world_id==WORLD_ID:return true # Original Haven contact-based policy.
	var targets:Variant=parsed.get("robbery_target_keys")
	if not targets is Array or targets.is_empty() or targets.size()>64:return false
	var seen:Dictionary={}
	for target in targets:
		if not target is String or target.length()>130 or seen.has(target):return false
		var parts:PackedStringArray=target.split("/",true)
		if parts.size()!=3 or not _safe_id(parts[0]) or not _safe_id(parts[1]) or not _safe_id(parts[2]) or parts[0] not in contacts or not parts[2].begins_with("marker-"):return false
		seen[target]=true
	return true

static func _policy(world_id:String)->Dictionary:
	if not POLICIES.has(world_id):return {}
	if _policy_cache.has(world_id):return _policy_cache[world_id]
	var path:=str(POLICIES[world_id].config)
	var parsed:Variant=JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	_policy_cache[world_id]=parsed if validate_policy(world_id,parsed) else {}
	return _policy_cache[world_id]

static func policy(world_id:String)->Dictionary:
	return _policy(world_id).duplicate(true)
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
	return not _policy(world_id).is_empty()

static func valid_event_key(key:String)->bool:
	var world_id:=key.get_slice("::",0)
	return valid_world(world_id) and key.begins_with(world_id+"::") and key.length()>world_id.length()+2

# Haven's established internal receipt contract is preserved. New-world
# receipt entry points must also recognize the exact authored event/site.
static func valid_race_receipt(world_id:String,event_id:String)->bool:
	if not valid_world(world_id):return false
	return world_id==WORLD_ID or event_id in _policy(world_id).get("race_ids",[])

static func valid_robbery_receipt(event_key:String,offer:Dictionary)->bool:
	if not valid_event_key(event_key):return false
	var world_id:=event_key.get_slice("::",0)
	if world_id==WORLD_ID:return true
	for target in _policy(world_id).get("robbery_target_keys",[]):
		var fields:PackedStringArray=str(target).split("/")
		if event_key==world_id+"::"+fields[0]+"_"+fields[1] and str(offer.get("id",""))==fields[1] and str(offer.get("robbery_marker_id",""))==fields[2]:return true
	return false

static func valid_claim_id(id:String)->bool:
	if id.length()>150:return false
	var fields:=id.split(":",true)
	if fields.size()!=4 or fields[0] not in ["haven-dynamic","crown-dynamic","testing-dynamic"] or fields[2] not in ["race","robbery"]:return false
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
