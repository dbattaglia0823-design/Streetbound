class_name VehicleOwnership
extends RefCounted
## Persistent vehicle collection and funds. No player can equip an unowned car
## in the open world; purchases use one canonical catalog price and ID.
signal changed
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Progression = preload("res://scripts/vehicle/race_progression.gd")
const Parts = preload("res://scripts/vehicle/upgrade_parts.gd")
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const DrivingContracts=preload("res://scripts/world/driving_contract_rules.gd")
const OnlineRewards=preload("res://scripts/network/online_race_rewards.gd")
const DynamicBonus=preload("res://scripts/world/dynamic_event_bonus.gd")
const SAVE_PATH := "user://streetbound_vehicle_ownership.cfg"
const OLD_SELECTION_PATH := "user://streetbound_selected_vehicle.cfg"
# Legacy/default for old careers and non-persistent development fixtures.
const STARTER_ID := "audi-rs3"
const STARTER_CHOICES := ["ford-fiesta","mazda-rx-8","gmc-jimmy"]
const SelectionMeta=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
# Original fallback for legacy profiles and existing non-career fixtures.
const STARTING_CASH := 32000
const NEW_CAREER_STARTING_CASH := 0
const DEVELOPER_CASH := 100000000
const DEVELOPER_PART_COPIES := 2
const SETTINGS_PATH := "user://streetbound_pause_settings.cfg"

var balance := STARTING_CASH
var owned: Dictionary = {STARTER_ID: true}
var owned_garages: Dictionary = {}
var preferred_garages: Dictionary={}
const GARAGE_CREW_DISCOUNT={"starter":0,"street":5,"performance":10,"underground":15,"headquarters":20}
var active_id := STARTER_ID
var player_xp := 0
var car_xp: Dictionary = {}
var best_quarter_mile := 0.0
const MAX_SOLO_CLAIMS:=16384
var _claimed_races: Array[String] = []
var completed_events: Dictionary = {}
var multiplayer_claims: Dictionary = {} # session nonce -> highest paid race ID.
var driving_contract_claims: Dictionary = {} # run token -> paid once.
var dynamic_event_claims:Array[String]=[] # Bounded timed starts, consumed even on cancellation.
var dynamic_event_latest_slot:=0 # Monotonic high-water guard, including pruned older slots.
var completed_driving_contracts: Dictionary = {} # world + marker -> count.
var robbery_cooldowns: Dictionary = {} # world + target marker -> UTC expiry.
var underground_reputation := 0
var hired_crew: Dictionary = {}
var preferred_crew: Array[String] = []
var upgrade_inventory: Array[Dictionary] = []
var upgrade_loadouts: Dictionary = {}
var next_part_uid := 1
var persist_enabled := true
var _save_blocked:=false
var developer_mode := false
# Additive section. Missing keys in a pre-Workshop save leave stock visuals and services.
var workshop:Dictionary={"paint":{},"bays":{},"records":{},"visits":{},"escapes":{},"races":0,"jobs":0,"sales":0,"misses":0,"training":0}
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
const RESERVE_SIZE:=256
var inbox:=preload("res://scripts/vehicle/reward_inbox.gd").new()
var presets:Dictionary={}
const Series=preload("res://scripts/vehicle/overdrive_series.gd")
var tour:Dictionary={"active":"","progress":{},"wins":{},"titles":0,"parts":0,"legendary":0,"victories":0,"drift":{},"times":{},"grade":0}

var _revision:=""
var reserve:Array[Dictionary]=[]
signal parts_received(items:Array,held:int,unclaimed:int)
signal career_notice(message:String)
const PAINTS:=["Original","Glacier","Corsa","Jade","Solar","Iris","Copper","Midnight"]
const PAINT_LEVELS:=[1,1,2,4,7,12,18,25]
const PAINT_COST:=750
const MAX_FUNDS:=9223372036854775807

func _load_workshop(file:ConfigFile) -> void:
	for group in workshop:
		var data:Variant=file.get_value("workshop",group,workshop[group])
		if workshop[group] is int:
			if data is int:workshop[group]=clampi(data,0,100000000)
			continue
		if not data is Dictionary:continue
		for key in data:
			if not key is String or key.is_empty() or key.length()>210 or not data[key] is int:continue
			if group=="paint" and not owns(key):continue
			if workshop[group].size()>=4096:break
			var cap:=7 if group=="paint" else 3 if group=="bays" else 86400000
			if data[key]>0 and data[key]<=cap:workshop[group][key]=data[key]

func paint_index(car_id:String) -> int:
	return int(workshop.paint.get(car_id,0))

func respray(index:int) -> String:
	if not owns(active_id) or index<0 or index>=PAINTS.size():return "invalid"
	if player_level()<PAINT_LEVELS[index]:return "level_locked"
	if index==paint_index(active_id):return "unchanged"
	var cost:=0 if index==0 else PAINT_COST
	if balance<cost:return "insufficient_funds"
	var previous:Dictionary=workshop.paint.duplicate()
	balance-=cost
	workshop.paint[active_id]=index
	if not save():
		workshop.paint=previous
		balance+=cost
		return "save_failed"
	changed.emit()
	return "painted"

func bay_level(world:String,marker:Dictionary) -> int:
	return int(workshop.bays.get(garage_key(world,str(marker.get("id",""))),0))

func improve_bay(world:String,marker:Dictionary) -> String:
	if garage_status(world,marker)!="owned":return "unavailable"
	var key:=garage_key(world,str(marker.id))
	var tier:=bay_level(world,marker)+1
	if tier>=Progression.BAY_UPGRADES.size():return "max"
	if player_level()<Progression.BAY_LEVELS[tier]:return "level_locked"
	var cost:=int(Progression.BAY_UPGRADES[tier])
	if balance<cost:return "insufficient_funds"
	if workshop.bays.size()>=4096 and not workshop.bays.has(key):return "full"
	var old:Dictionary=workshop.bays.duplicate()
	workshop.bays[key]=tier
	balance-=cost
	if not save():
		workshop.bays=old
		balance+=cost
		return "save_failed"
	changed.emit()
	return "upgraded"

# Called only by the local world or a host-confirmed, bounded activity receipt.
func first_activity(group:String,key:String,tier:int) -> bool:
	if group not in ["visits","escapes"] or key.is_empty() or key.length()>210 or tier<1 or tier>5:return false
	if group=="escapes" and key!=str(tier):return false
	if workshop[group].has(key) or workshop[group].size()>=4096:return false
	var cash:=(450 if group=="visits" else 900)*tier
	if balance>MAX_FUNDS-cash:return false
	var previous:=player_xp
	workshop[group][key]=tier
	balance+=cash
	player_xp=mini(Progression.PLAYER_XP_STORAGE_CAP,player_xp+120*tier)
	if not save():
		player_xp=previous
		balance-=cash
		workshop[group].erase(key)
		return false
	changed.emit()
	career_notice.emit(("%s    +%s    +%d XP")%["DISCOVERY" if group=="visits" else "HEAT %d ESCAPE"%tier,dollars(cash),player_xp-previous])
	return true

func _save_finish(group:String,event:String="",ms:int=0) -> bool:
	var previous:Dictionary=workshop.records.duplicate()
	var best:bool=ms>0 and not event.is_empty() and event.length()<=210 and (workshop.records.has(event) or workshop.records.size()<4096) and ms<int(workshop.records.get(event,86400000))
	if best:workshop.records[event]=ms
	workshop[group]+=1
	if not save():
		workshop.records=previous
		workshop[group]-=1
		return false
	if best:career_notice.emit("PERSONAL BEST    %.3f s"%(ms*.001))
	return true



func _init(enable_persistence: bool = true) -> void:
	inbox.persistent=enable_persistence
	persist_enabled = enable_persistence
	if not persist_enabled:
		return
	var file := ConfigFile.new()
	var result:=file.load(SAVE_PATH)
	# Preserve unreadable profiles and future saves even if gameplay is restarted.
	_save_blocked=result!=OK and FileAccess.file_exists(SAVE_PATH)
	if result == OK:
		var version:Variant=file.get_value("workshop","version",0)
		_save_blocked=not version is int or version<0 or version>2
		_revision=str(file.get_value("workshop","revision",""))
		if not inbox.restore(file.get_value("workshop","pages",{})):_save_blocked=true
		var saved:Variant=file.get_value("workshop","tour",{})
		if saved is Dictionary:
			if saved.get("active","") in Series.TEMPLATES:tour.active=saved.active
			for key in ["titles","parts","legendary","victories","grade"]:
				if saved.get(key) is int:tour[key]=clampi(saved[key],0,5 if key=="grade" else 100000000)
			for group in ["progress","wins","drift","times"]:
				if not saved.get(group) is Dictionary:continue
				for key in saved[group]:
					var value:Variant=saved[group][key]
					if tour[group].size()>=4096:break
					if not key is String or key.length()>256 or not value is int or value<0:continue
					if group in ["progress","wins"]:
						if key.begins_with("map/"):
							if group=="progress" and value>=16:continue
						elif not Series.TEMPLATES.has(key) or (group=="progress" and value>=Series.TEMPLATES[key].steps.size()):continue
					tour[group][key]=value
		var builds:Variant=file.get_value("workshop","presets",{})
		if builds is Dictionary:presets=builds
		balance = maxi(0, int(file.get_value("economy", "balance", STARTING_CASH)))
		owned.clear()
		for value in file.get_value("economy", "owned_ids", [STARTER_ID]):
			var id := str(value)
			if not Catalog.find_by_id(id).is_empty():
				owned[id] = true
		if owned.is_empty():
			owned[STARTER_ID] = true
		active_id = str(file.get_value("economy", "active_id", STARTER_ID))
		if not owns(active_id):
			active_id = str(owned.keys()[0])
		# Version 1 saves lack progression; all existing purchases are kept.
		player_xp = clampi(int(file.get_value("progression","player_xp",0)),
			0,Progression.PLAYER_XP_STORAGE_CAP)
		var loaded_car_xp: Variant = file.get_value("progression","car_xp",{})
		if loaded_car_xp is Dictionary:
			for key in loaded_car_xp:
				if owns(str(key)):
					car_xp[str(key)] = clampi(int(loaded_car_xp[key]),0,
						Progression.CAR_XP_STORAGE_CAP)
		best_quarter_mile = maxf(0.0,float(file.get_value(
			"progression","best_quarter_mile",0.0)))
		var loaded_claims:Variant=file.get_value("progression","claimed_races",[])
		var seen_claims:Dictionary={}
		if loaded_claims is Array:
			for token in loaded_claims:
				if _claimed_races.size()>=MAX_SOLO_CLAIMS:break
				if token is String and token.length()>=5 and token.length()<=150 and not seen_claims.has(token):
					seen_claims[token]=true
					_claimed_races.append(token)
		var history: Variant=file.get_value("progression","completed_events",{})
		if history is Dictionary:
			for id in history:
				if str(id).length()<=160 and int(history[id])>0:
					completed_events[str(id)]=clampi(int(history[id]),1,100000)
		# A durable per-session high-water mark prevents replay even after
		# relaunch, without retaining every historical multiplayer result token.
		var online_claims: Variant = file.get_value("progression","multiplayer_claims",{})
		if online_claims is Dictionary:
			for token in online_claims:
				var key := str(token)
				if _valid_multiplayer_session_id(key) and int(online_claims[token]) > 0 and multiplayer_claims.size() < 8192:
					multiplayer_claims[key] = maxi(0, int(online_claims[token]))
		var latest:Variant=file.get_value("progression","dynamic_event_latest_slot",0)
		if latest is int and latest>=0 and latest<=999999999999:dynamic_event_latest_slot=latest
		var timed_claims:Variant=file.get_value("progression","dynamic_event_claims",[])
		var timed_slots:Dictionary={}
		if timed_claims is Array:
			for id in timed_claims:
				if dynamic_event_claims.size()>=DynamicBonus.MAX_RECENT_CLAIMS:break
				if not id is String:continue
				var slot:=DynamicBonus.claim_slot(id)
				if slot<=0 or timed_slots.has(slot):continue
				timed_slots[slot]=true
				dynamic_event_latest_slot=maxi(dynamic_event_latest_slot,slot)
				dynamic_event_claims.append(id)
		var contract_claims: Variant = file.get_value("progression", "driving_contract_claims", {})
		if contract_claims is Dictionary:
			for token in contract_claims:
				var key := str(token)
				if key.length() >= 12 and key.length() <= 150 and bool(contract_claims[token]) and driving_contract_claims.size() < 4096:
					driving_contract_claims[key] = true
		var history_contracts: Variant = file.get_value("progression", "completed_driving_contracts", {})
		if history_contracts is Dictionary:
			for event_id in history_contracts:
				var key := str(event_id)
				if key.length() <= 160 and int(history_contracts[event_id]) > 0 and completed_driving_contracts.size() < 1024:
					completed_driving_contracts[key] = clampi(int(history_contracts[event_id]), 1, 100000)
		underground_reputation = clampi(int(file.get_value("progression", "underground_reputation", 0)), 0, 100000)
		_load_robbery_cooldowns(file)
		_load_crew(file)
		_load_upgrades(file)
		_load_garages(file)
		_load_workshop(file)
		workshop.misses=mini(Loot.MAX_MISSES,workshop.misses)
		var pending:Variant=file.get_value("workshop","reserve",[])
		var known:Dictionary={}
		for item in upgrade_inventory:known[item.uid]=true
		if pending is Array:
			for raw in pending:
				if not raw is Dictionary or reserve.size()>=RESERVE_SIZE:continue
				var part:=Parts.normalize_item(raw)
				var uid:=str(part.uid)
				if known.has(uid) or not uid.begins_with("up-") or not uid.substr(3).is_valid_int() or not Parts.all().has(part.template):continue
				known[uid]=true
				reserve.append(part)
				next_part_uid=maxi(next_part_uid,int(uid.substr(3))+1)
		_refill()
		return
	# Migration: previously all cars could be selected anywhere. Retain the
	# last driven car for existing players without granting every model.
	var old := ConfigFile.new()
	if old.load(OLD_SELECTION_PATH) == OK:
		var prior_id := str(old.get_value("vehicle", "selected_id", ""))
		if not Catalog.find_by_id(prior_id).is_empty():
			owned[prior_id] = true
			active_id = prior_id


## Existing profiles (including legacy selection and unreadable saves) must
## never be replaced by onboarding. A choice is committed before entering play.
static func needs_starter_choice() -> bool:
	return not FileAccess.file_exists(SAVE_PATH) and not FileAccess.file_exists(OLD_SELECTION_PATH)

static func starter_choices() -> Array[Dictionary]:
	var result:Array[Dictionary]=[]
	var kinds:Dictionary={}
	for id in STARTER_CHOICES:
		var entry:=Catalog.find_by_id(id)
		var kind:=str(entry.get("kind",""))
		if entry.is_empty() or kinds.has(kind) or SelectionMeta.stock_class(entry)!="E":continue
		result.append(entry)
		kinds[kind]=true
	return result

func choose_starter(id:String) -> bool:
	# The save file is the durable one-time receipt. No grants, purchases,
	# or replacing a garage on subsequent starts or stale UI callbacks.
	if not persist_enabled or developer_mode or _save_blocked or not needs_starter_choice():return false
	if balance!=STARTING_CASH or player_xp!=0 or owned.size()!=1 or not owned.has(STARTER_ID):return false
	var choices:=starter_choices()
	if choices.size()!=3 or not choices.any(func(entry):return str(entry.id)==id):return false
	var previous_owned:=owned.duplicate()
	var previous_id:=active_id
	var previous_balance:=balance
	owned={id:true}
	active_id=id
	balance=NEW_CAREER_STARTING_CASH
	if not save():
		owned=previous_owned
		active_id=previous_id
		balance=previous_balance
		return false
	changed.emit()
	return true


## Read the same preference used by Settings before the gameplay UI is built.
static func developer_mode_requested(path: String = SETTINGS_PATH) -> bool:
	var file := ConfigFile.new()
	if file.load(path)!=OK:return false
	var enabled: Variant=file.get_value("settings","developer_mode",false)
	return typeof(enabled)==TYPE_BOOL and bool(enabled)

## Only offline sessions can opt in. Load the ordinary career first so its
## active car and tuning are available, then isolate every subsequent write.
func enter_developer_mode(online: bool = false) -> bool:
	if online:return false
	if developer_mode:return true
	persist_enabled=false
	developer_mode=true
	balance=maxi(balance,DEVELOPER_CASH)
	player_xp=Progression.PLAYER_XP_STORAGE_CAP
	underground_reputation=100000
	for entry in Catalog.all():
		var id:=str(entry.id)
		owned[id]=true
		car_xp[id]=Progression.CAR_XP_STORAGE_CAP
	# Use actual inventory objects (not a UI-only unlock). Supply spare copies
	# even when the normal career already has a part installed on another car.
	var templates: Array=Parts.all().keys()+Parts.BLACK_MARKET.keys()
	templates.sort()
	for template_id in templates:
		for copy in DEVELOPER_PART_COPIES:
			upgrade_inventory.append(Parts.make_item(str(template_id),"up-%d"%next_part_uid,"developer-sandbox"))
			next_part_uid+=1
	changed.emit()
	return true


# Map-scoped stable marker IDs keep purchases independent between custom maps.
static func garage_key(world_id: String, marker_id: String) -> String:
	if world_id.is_empty() or marker_id.is_empty() or world_id.length()>160 or marker_id.length()>160:return ""
	return JSON.stringify([world_id,marker_id])


func _load_garages(file: ConfigFile) -> void:
	var preferences: Variant=file.get_value("properties","preferred_garages",{})
	if preferences is Dictionary:
		for world in preferences:
			if world is String and preferences[world] is String and not garage_key(world,preferences[world]).is_empty() and preferred_garages.size()<2048:preferred_garages[world]=preferences[world]
	var entries: Variant = file.get_value("properties","owned_garages",[])
	if not entries is Array:return
	for key in entries:
		if key is String and str(key).length()<=1024 and owned_garages.size()<2048:
			var pair: Variant = JSON.parse_string(str(key))
			if pair is Array and pair.size()==2 and pair[0] is String and pair[1] is String and garage_key(pair[0],pair[1])==key:
				owned_garages[key]=true


func owns_garage(world_id: String, marker_id: String) -> bool:
	var key := garage_key(world_id,marker_id)
	return not key.is_empty() and (developer_mode or owned_garages.has(key))


## Local career entitlement; the caller supplies a real map marker, not a UI price.
func garage_status(world_id: String,marker: Dictionary) -> String:
	var info: Dictionary=marker.get("properties",{})
	var identity:=str(marker.get("id",""))
	if garage_key(world_id,identity).is_empty() or str(marker.get("type",""))!="garage" or not bool(info.get("enabled",true)):return "unavailable"
	if bool(info.get("garage_default",false)):return "owned"
	var required:=str(info.get("required_race",""))
	if not required.is_empty() and completed_event_count(EventRules.event_key(world_id,required))<=0:return "locked"
	var level: Variant=info.get("garage_required_level",1)
	if typeof(level) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(level)) or float(level)!=floorf(float(level)) or float(level)<1 or float(level)>100:return "unavailable"
	if player_level()<int(level):return "level_locked"
	if not bool(info.get("garage_requires_purchase",false)) or owns_garage(world_id,identity):return "owned"
	var price: Variant=info.get("garage_price",0)
	if typeof(price) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(price)) or float(price)!=floorf(float(price)) or float(price)<1 or float(price)>1000000000:return "unavailable"
	return "insufficient_funds" if balance<int(price) else "available"

func set_preferred_garage(world_id: String,marker: Dictionary) -> bool:
	if garage_status(world_id,marker)!="owned":return false
	var previous: Dictionary=preferred_garages.duplicate()
	if preferred_garages.size()>=2048 and not preferred_garages.has(world_id):return false
	preferred_garages[world_id]=str(marker.id)
	if not save():preferred_garages=previous;return false
	changed.emit()
	return true

func preferred_garage(world_id: String,markers: Array) -> Dictionary:
	var identity:=str(preferred_garages.get(world_id,""))
	var starter: Dictionary={}
	for entry in markers:
		if not entry is Dictionary:continue
		var marker: Dictionary=entry.get("marker",entry)
		if str(marker.get("type",""))!="garage" or garage_status(world_id,marker)!="owned":continue
		if str(marker.id)==identity:return marker
		if bool(marker.get("properties",{}).get("garage_default",false)):starter=marker
	return starter

func garage_crew_discount(world_id: String,marker: Dictionary) -> int:
	if garage_status(world_id,marker)!="owned":return 0
	return int(GARAGE_CREW_DISCOUNT.get(str(marker.get("properties",{}).get("garage_tier","starter")),0))+5*bay_level(world_id,marker)

func crew_hire_fee(id: String,world_id: String="",marker: Dictionary={}) -> int:
	if not DrivingContracts.CREW.has(id):return 0
	return roundi(float(DrivingContracts.CREW[id]["fee"])*(1.0-float(garage_crew_discount(world_id,marker))/100.0))

func purchase_garage(world_id: String, marker: Dictionary) -> String:
	var status:=garage_status(world_id,marker)
	if status!="available":return status
	var info: Dictionary = marker.get("properties",{})
	var key := garage_key(world_id,str(marker.get("id","")))
	if key.is_empty() or str(marker.get("type",""))!="garage" or not bool(info.get("enabled",true)) or not bool(info.get("garage_requires_purchase",false)):return "unavailable"
	if owns_garage(world_id,str(marker.get("id",""))):return "owned"
	var required := str(info.get("required_race",""))
	if not required.is_empty() and completed_event_count(EventRules.event_key(world_id,required))<=0:return "locked"
	var raw_price: Variant = info.get("garage_price",0)
	if typeof(raw_price) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(raw_price)) or float(raw_price)!=floorf(float(raw_price)) or float(raw_price)<1 or float(raw_price)>1000000000:return "unavailable"
	var price := int(raw_price)
	if balance<price:return "insufficient_funds"
	if owned_garages.size()>=2048:return "unavailable"
	balance-=price
	owned_garages[key]=true
	if not save():
		balance+=price
		owned_garages.erase(key)
		return "save_failed"
	changed.emit()
	return "purchased"


func owns(id: String) -> bool:
	return bool(owned.get(id, false))


func owned_count() -> int:
	return owned.size()


func owned_cars() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in Catalog.all():
		if owns(str(entry.id)):
			result.append(entry)
	return result


func player_level() -> int:
	return Progression.player_level(player_xp)


func level_for_car(id: String) -> int:
	return Progression.car_level(int(car_xp.get(id,0)))


func active_car_level() -> int:
	return level_for_car(active_id)


func highest_upgrade_rarity(id: String) -> String:
	return Progression.highest_upgrade_rarity(level_for_car(id))


func can_use_upgrade(id: String, rarity: String) -> bool:
	return owns(id) and Progression.can_install_rarity(level_for_car(id),rarity)


func _load_upgrades(file: ConfigFile) -> void:
	# Prior saves do not contain this section. Never accept unknown template IDs
	# or equip items owned by no car; rolled items use validated deterministic seeds.
	next_part_uid = maxi(1,int(file.get_value("upgrades","next_uid",1)))
	var seen_ids: Dictionary = {}
	var raw_items: Variant = file.get_value("upgrades","inventory",[])
	if raw_items is Array:
		for raw in raw_items:
			if not raw is Dictionary or upgrade_inventory.size() >= 2500:
				continue
			var uid := str(raw.get("uid",""))
			var template_id := str(raw.get("template",""))
			if not uid.begins_with("up-") or not uid.substr(3).is_valid_int() or \
				seen_ids.has(uid) or Parts.get_part(template_id).is_empty():
				continue
			seen_ids[uid] = true
			upgrade_inventory.append(Parts.normalize_item(raw))
			next_part_uid = maxi(next_part_uid,int(uid.substr(3))+1)
	var assigned: Dictionary = {}
	var loadouts: Variant = file.get_value("upgrades","loadouts",{})
	if not loadouts is Dictionary:
		return
	for car_id in loadouts:
		if not owns(str(car_id)) or not loadouts[car_id] is Dictionary:
			continue
		var slots: Dictionary = {}
		for slot in loadouts[car_id]:
			var uid := str(loadouts[car_id][slot])
			var item := get_upgrade_item(uid)
			if Parts.all_slots().has(str(slot)) and not item.is_empty() and \
				not assigned.has(uid):
				var part := Parts.get_part(str(item.template))
				if str(part.slot) == str(slot) and _part_access(str(car_id),part):
					slots[str(slot)] = uid
					assigned[uid] = true
		if not slots.is_empty():
			upgrade_loadouts[str(car_id)] = slots


func get_upgrade_item(uid: String) -> Dictionary:
	if uid.is_empty():return {}
	for item in upgrade_inventory:
		if str(item.uid) == uid:
			return item
	return {}


func equipped_uid(car_id: String, slot: String) -> String:
	var slots: Dictionary = upgrade_loadouts.get(car_id,{})
	return str(slots.get(slot,""))


func equipped_by(uid: String) -> String:
	for car_id in upgrade_loadouts:
		var slots: Dictionary = upgrade_loadouts[car_id]
		if slots.values().has(uid):
			return str(car_id)
	return ""


func lobby_items(car_id:String)->Array:
	var items:Array=[]
	for slot in Parts.all_slots():
		var raw:=get_upgrade_item(equipped_uid(car_id,slot))
		if not raw.is_empty():items.append([raw.uid,raw.template,int(raw.get("roll_version",0)),int(raw.get("roll_seed",0))])
	return items

func grade_for(mode:String)->String:
	var cfg:=Catalog.make_configuration(Catalog.find_by_id(active_id))
	if mode=="current":apply_car_upgrades(cfg,active_id)
	return str(Parts.rating(cfg)["class"])

func installed_templates(car_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not owns(car_id):
		return result
	for slot in Parts.all_slots():
		var item := get_upgrade_item(equipped_uid(car_id,slot))
		if not item.is_empty():
			var template := Parts.resolve_item(item)
			if not template.is_empty():
				result.append(template)
	return result


func apply_car_upgrades(config: VehicleConfig, car_id: String) -> void:
	Parts.apply_to_config(config,installed_templates(car_id))


func _part_access(car_id: String, template: Dictionary) -> bool:
	if Parts.is_black_market(template):
		return owns(car_id) and underground_reputation >= int(template.get("required_rep",100001))
	return can_use_upgrade(car_id,str(template.get("rarity","")))

func black_market_purchase_status(template_id: String) -> String:
	var part := Parts.get_part(template_id)
	if not Parts.is_black_market(part):
		return "unknown_part"
	if underground_reputation < int(part.required_rep):
		return "rep_locked"
	if upgrade_inventory.size() >= 2500:
		return "inventory_full"
	if balance < int(part.price_usd):
		return "insufficient_funds"
	return "ready"

func purchase_black_market(template_id: String) -> String:
	var status := black_market_purchase_status(template_id)
	if status != "ready":
		return status
	var part := Parts.get_part(template_id)
	var old_balance := balance
	var old_uid := next_part_uid
	balance -= int(part.price_usd)
	upgrade_inventory.append({"uid":"up-%d" % next_part_uid,"template":template_id})
	Parts.stamp(upgrade_inventory.back(),"market",active_car_level())
	next_part_uid += 1
	if not save():
		balance = old_balance
		next_part_uid = old_uid
		upgrade_inventory.pop_back()
		return "save_failed"
	changed.emit()
	return "purchased"


## Protect a specific owned copy, including rolls equipped on another car.
## Keep lock changes transactional like the other inventory operations.
func set_part_locked(uid: String, locked: bool) -> String:
	var item := get_upgrade_item(uid)
	if item.is_empty():
		return "unknown_part"
	var was_locked := bool(item.get("locked",false))
	if was_locked == locked:
		return "locked" if locked else "unlocked"
	if locked:
		item["locked"] = true
	else:
		item.erase("locked")
	if not save():
		if was_locked:
			item["locked"] = true
		else:
			item.erase("locked")
		return "save_failed"
	changed.emit()
	return "locked" if locked else "unlocked"


## Every unlocked, non-favorited, unequipped canonical owned UID has
## an explicit resale quote, including the last copy of its template.
func part_sale_price(uid:String)->int:
	var item:=get_upgrade_item(uid)
	if item.is_empty() or bool(item.get("locked",false)) or bool(item.get("favorite",false)) or not equipped_by(uid).is_empty():return 0
	var part:=Parts.get_part(str(item.template))
	if part.is_empty():return 0
	return Parts.value(Parts.resolve_item(item))

# Legacy call names remain compatible with old tools.
func duplicate_sale_price(uid:String)->int:
	return part_sale_price(uid)


func toggle_favorite(uid:String) -> bool:
	var item:=get_upgrade_item(uid)
	if item.is_empty():return false
	var old:=bool(item.get("favorite",false))
	if old:item.erase("favorite")
	else:item.favorite=true
	if not save():
		if old:item.favorite=true
		else:item.erase("favorite")
		return false
	changed.emit()
	return true

# Validate the entire batch against one snapshot. No duplicate, unknown,
# protected or installed UID can be sold.
func sale_quote(ids:Array) -> int:
	if ids.is_empty() or ids.size()>upgrade_inventory.size():return 0
	var target:Dictionary={}
	for uid in ids:
		if not uid is String or target.has(uid):return 0
		target[uid]=true
	var equipped:Dictionary={}
	for slots in upgrade_loadouts.values():
		for uid in slots.values():equipped[uid]=true
	var amount:=0
	for item in upgrade_inventory:
		if not target.has(item.uid):continue
		if item.get("locked",false) or item.get("favorite",false) or equipped.has(item.uid):return 0
		var price:=Parts.value(Parts.resolve_item(item))
		if price<=0:return 0
		amount+=price
		target.erase(item.uid)
	return amount if target.is_empty() else 0

func sell_parts(ids:Array) -> String:
	var price:=sale_quote(ids)
	if price<=0:return "not_sellable"
	if balance>MAX_FUNDS-price:return "balance_overflow"
	var previous:=upgrade_inventory
	var selected:Dictionary={}
	for uid in ids:selected[uid]=true
	upgrade_inventory=[]
	for item in previous:
		if not selected.has(item.uid):upgrade_inventory.append(item)
	balance+=price
	workshop.sales+=ids.size()
	var old_reserve:=reserve.duplicate()
	_refill()
	if not save():
		reserve=old_reserve
		upgrade_inventory=previous
		workshop.sales-=ids.size()
		balance-=price
		return "save_failed"
	changed.emit()
	return "sold"

func sell_spares(ids:Array)->String:
	return sell_parts(ids)

func sell_duplicate_part(uid:String) -> String:
	return sell_parts([uid])


func can_install_part(car_id: String, uid: String) -> String:
	if not owns(car_id):
		return "not_owned"
	var item := get_upgrade_item(uid)
	if item.is_empty():
		return "unknown_part"
	var template := Parts.get_part(str(item.template))
	if template.is_empty():
		return "unknown_part"
	if not Parts.compatible_with_vehicle(template,Catalog.find_by_id(car_id)):
		return "incompatible"
	if not _part_access(car_id,template):
		return "rep_locked" if Parts.is_black_market(template) else "level_locked"
	var in_car := equipped_by(uid)
	if not in_car.is_empty() and in_car != car_id:
		return "equipped_elsewhere"
	return "ready"


func install_part(car_id: String, uid: String) -> String:
	var allowed := can_install_part(car_id,uid)
	if allowed != "ready":
		return allowed
	var part := Parts.get_part(str(get_upgrade_item(uid).template))
	var slot := str(part.slot)
	if equipped_uid(car_id,slot) == uid:
		return "already_installed"
	var original: Dictionary = upgrade_loadouts.get(car_id,{}).duplicate(true)
	var equipped := original.duplicate(true)
	# Exactly one part in each slot, never two.
	for key in equipped.keys():
		if str(equipped[key]) == uid:
			equipped.erase(key)
	equipped[slot] = uid
	upgrade_loadouts[car_id] = equipped
	if not save():
		if original.is_empty():
			upgrade_loadouts.erase(car_id)
		else:
			upgrade_loadouts[car_id] = original
		return "save_failed"
	changed.emit()
	return "installed"


func unequip_part(car_id: String, slot: String) -> String:
	if not owns(car_id) or not Parts.all_slots().has(slot):
		return "not_owned"
	var original: Dictionary = upgrade_loadouts.get(car_id,{}).duplicate(true)
	if not original.has(slot):
		return "empty"
	var reduced := original.duplicate(true)
	reduced.erase(slot)
	if reduced.is_empty():
		upgrade_loadouts.erase(car_id)
	else:
		upgrade_loadouts[car_id] = reduced
	if not save():
		upgrade_loadouts[car_id] = original
		return "save_failed"
	changed.emit()
	return "removed"


func claim_pending(key:String,ids:Array)->String:
	if not inbox.pages.has(key):return "stale"
	if ids.is_empty() or ids.size()>inbox.PAGE:return "invalid"
	if ids.size()>2500-upgrade_inventory.size()+RESERVE_SIZE-reserve.size():return "make_space"
	var rows:=inbox.read_page(key)
	var keep:Array=[]
	var take:Array=[]
	var seen:Dictionary={}
	for row in rows:
		if row.uid not in ids:
			keep.append(row)
			continue
		if seen.has(row.uid) or not get_upgrade_item(row.uid).is_empty():return "invalid"
		for held in reserve:
			if held.uid==row.uid:return "invalid"
		seen[row.uid]=true
		take.append(row)
	if take.size()!=ids.size():return "stale"
	var old:=inbox.pages.duplicate()
	var size_before:=upgrade_inventory.size()
	var held_before:=reserve.size()
	if not inbox.replace_page(key,keep):return "save_failed"
	for row in take:
		if upgrade_inventory.size()<2500:upgrade_inventory.append(row)
		else:reserve.append(row)
	if not save():
		upgrade_inventory.resize(size_before)
		reserve.resize(held_before)
		inbox.pages=old
		inbox.count+=take.size()
		return "save_failed"
	inbox.retire(old)
	changed.emit()
	return "claimed"

func preset_limit()->int:
	var highest:=0
	for tier in workshop.bays.values():highest=maxi(highest,tier)
	return 3+2*highest

func save_build(title:String)->String:
	title=title.strip_edges()
	if title.is_empty() or title.length()>24 or not owns(active_id):return "invalid"
	var before:=presets.duplicate(true)
	var builds:Dictionary=presets.get(active_id,{})
	if not builds.has(title) and builds.size()>=preset_limit():return "upgrade_bay"
	builds[title]=upgrade_loadouts.get(active_id,{}).duplicate()
	presets[active_id]=builds
	if not save():
		presets=before
		return "save_failed"
	return "saved"

func build_preview(title:String)->Dictionary:
	var slots:Variant=presets.get(active_id,{}).get(title)
	if not slots is Dictionary:return {"result":"missing"}
	var parts:Array[Dictionary]=[]
	for slot in Parts.all_slots():
		if not slots.has(slot):continue
		var uid:=str(slots[slot])
		var status:=can_install_part(active_id,uid)
		if status!="ready":return {"result":status,"detail":str(slot)+" "+uid+" "+equipped_by(uid)}
		var item:=Parts.resolve_item(get_upgrade_item(uid))
		if item.slot!=slot:return {"result":"invalid"}
		parts.append(item)
	var cfg:=Catalog.make_configuration(Catalog.find_by_id(active_id))
	Parts.apply_to_config(cfg,parts)
	return {"result":"ready","rating":Parts.rating(cfg),"parts":parts}

func apply_build(title:String)->String:
	var status:=build_preview(title)
	if status.result!="ready":return status.result
	var old:=upgrade_loadouts.duplicate(true)
	upgrade_loadouts[active_id]=presets[active_id][title].duplicate()
	if not save():
		upgrade_loadouts=old
		return "save_failed"
	changed.emit()
	return "installed"

func _refill()->void:
	while upgrade_inventory.size()<2500 and not reserve.is_empty():
		upgrade_inventory.append(reserve.pop_front())

func select_series(title:String)->bool:
	if not title.is_empty() and (not Series.TEMPLATES.has(title) or player_level()<Series.TEMPLATES[title].level):return false
	var prior:String=tour.active
	tour.active=title
	if save():return true
	tour.active=prior
	return false

func _event_draw(token:String,rule:Dictionary,level:int,family:String,source:String,bonus:float,activity:String,info:Dictionary,identity:String,ms:int,car:String,paid:=true,points:=0,online_world:="")->Dictionary:
	var previous:=tour.duplicate(true)
	var mode:=str(info.get("competition",source))
	var message:=Series.advance(tour,player_level(),rule,activity,mode,paid)
	var world:=online_world if not online_world.is_empty() else identity.get_slice("::",0)
	var authored:=Series.authored(tour,world,info,rule,paid)
	if not authored.is_empty():message+=("\n" if not message.is_empty() else "")+authored
	var batch:=_bundle(token,rule,level,family,source,bonus)
	batch.before=previous
	batch.message=message
	if activity=="race" and rule.place==1:tour.victories+=1
	if ms>0 and identity.length()<=210:
		var key:=identity+"@"+car
		if tour.times.has(key) or tour.times.size()<4096:tour.times[key]=mini(ms,tour.times.get(key,7200001))
		if points>0 and (tour.drift.has(key) or tour.drift.size()<4096):tour.drift[key]=maxi(points,tour.drift.get(key,0))
	tour.parts+=batch.items.size()
	for part in batch.items:
		if part.rarity=="Legendary":tour.legendary+=1
	tour.grade=maxi(tour.grade,Loot.GRADES.find(grade_for("current")))
	return batch

func _bundle(token:String,rule:Dictionary,level:int,family:String,source:String,bonus:float=0.0)->Dictionary:
	var old:=int(workshop.misses)
	var overflow:Array=[]
	var batch:={"pages":inbox.pages.duplicate(),"count":inbox.count,"prior":old,"held":reserve.size(),"items":[],"excess":0,"first":{}}
	if rule.chance==0:return batch
	var tiers:=Loot.draw(rule,token,old,bonus)
	for i in tiers.size():
		# The same existing rarity table applies to the very first award.
		var tier:=int(tiers[i])
		var raw:=Loot.item(tier,rule.quality,token+"/"+str(i),"up-%d"%next_part_uid,family,rule.get("focus","balanced"))
		if raw.is_empty():continue
		next_part_uid+=1
		Parts.stamp(raw,source,level)
		raw.bundle=true
		if upgrade_inventory.size()<2500:upgrade_inventory.append(raw)
		elif reserve.size()<RESERVE_SIZE:reserve.append(raw)
		else:overflow.append(raw)
		batch.items.append(Parts.resolve_item(raw))
	batch.excess=overflow.size()
	inbox.persistent=persist_enabled and not developer_mode
	batch.stored=not batch.items.is_empty() and inbox.enqueue(overflow)
	if not batch.items.is_empty():
		batch.first=batch.items[0]
		workshop.misses=0

	return batch

func _undo_draw(batch:Dictionary)->void:
	tour=batch.before
	workshop.misses=batch.prior
	reserve.resize(batch.held)
	inbox.pages=batch.pages
	inbox.count=batch.count

func _present(batch:Dictionary)->void:
	inbox.retire(batch.pages)
	if not batch.message.is_empty():career_notice.emit(batch.message)
	if not batch.items.is_empty() or batch.excess>0:
		parts_received.emit(batch.items,reserve.size(),batch.excess)

func required_player_level(entry: Dictionary) -> int:
	return clampi(int(entry.get("required_player_level",1)),1,100)


func can_buy_at_level(entry: Dictionary) -> bool:
	return player_level() >= required_player_level(entry)


func can_afford(entry: Dictionary) -> bool:
	return balance >= int(entry.get("price_usd", 0)) and int(entry.get("price_usd", 0)) > 0


func purchase(id: String) -> String:
	var entry: Dictionary = Catalog.find_by_id(id)
	if entry.is_empty():
		return "unknown"
	if owns(id):
		return "owned"
	if not can_buy_at_level(entry):
		return "level_locked"
	var price := int(entry.get("price_usd", 0))
	if price <= 0:
		return "unavailable"
	if price > balance:
		return "insufficient"
	# Save atomically at the data-model level: rollback if storage fails.
	balance -= price
	owned[id] = true
	car_xp[id] = 0
	if not save():
		balance += price
		owned.erase(id)
		car_xp.erase(id)
		return "save_failed"
	changed.emit()
	return "purchased"


func equip(id: String) -> bool:
	if not owns(id) or Catalog.find_by_id(id).is_empty():
		return false
	var previous := active_id
	active_id = id
	if not save():
		active_id = previous
		return false
	changed.emit()
	return true


## No migration needed: career rank and access are derived from the existing saved rep.
func _load_robbery_cooldowns(file: ConfigFile, now_seconds: int = -1) -> void:
	var now := int(Time.get_unix_time_from_system()) if now_seconds<0 else now_seconds
	robbery_cooldowns.clear()
	var raw: Variant = file.get_value("contracts","robbery_cooldowns",{})
	if not raw is Dictionary:
		return
	for key in raw:
		if robbery_cooldowns.size()>=DrivingContracts.MAX_SAVED_LOCATIONS:
			break
		if not key is String or key.length()>160 or key.split("::").size()!=2 or key.get_slice("::",0).is_empty() or key.get_slice("::",1).is_empty():
			continue
		var expiry: Variant = raw[key]
		if typeof(expiry) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(expiry)) or float(expiry)!=floorf(float(expiry)) or float(expiry)<=float(now):
			continue
		# Bound invalid/future values (including clock rollback).
		robbery_cooldowns[key] = int(minf(float(expiry),float(now+DrivingContracts.MAX_LOCATION_COOLDOWN)))

func robbery_availability(world_id: String, offer: Dictionary, now_seconds: int = -1, rotation_seconds: int = -1) -> Dictionary:
	var now := int(Time.get_unix_time_from_system()) if now_seconds<0 else now_seconds
	var rotation := DrivingContracts.rotation_state(offer,now if rotation_seconds<0 else rotation_seconds)
	var key := DrivingContracts.location_key(world_id,offer)
	var wait := 0
	if not key.is_empty():
		wait = clampi(int(robbery_cooldowns.get(key,0))-now,0,DrivingContracts.MAX_LOCATION_COOLDOWN)
	return {"available":bool(rotation.available) and wait==0,"rotation_open":bool(rotation.available),
		"rotation_seconds":int(rotation.seconds),"rotating":bool(rotation.rotating),"cooldown":wait}

## Reserve only after a fully validated route has been accepted. Persist the
## location timestamp immediately, so restart/abandon cannot reset the clock.
func reserve_robbery_location(world_id: String, offer: Dictionary, now_seconds: int = -1, rotation_seconds: int = -1) -> String:
	if DrivingContracts.location_cooldown(offer)<=0:
		return "ready"
	var key := DrivingContracts.location_key(world_id,offer)
	if key.is_empty() or not DrivingContracts.valid_robbery_profile("robbery",offer):
		return "invalid_location"
	var now := int(Time.get_unix_time_from_system()) if now_seconds<0 else now_seconds
	var availability := robbery_availability(world_id,offer,now,rotation_seconds)
	if not bool(availability.available):
		return "unavailable"
	var previous := robbery_cooldowns.duplicate()
	for location in robbery_cooldowns.keys():
		if int(robbery_cooldowns[location])<=now:
			robbery_cooldowns.erase(location)
	if robbery_cooldowns.size()>=DrivingContracts.MAX_SAVED_LOCATIONS:
		robbery_cooldowns = previous
		return "location_limit"
	robbery_cooldowns[key] = now+DrivingContracts.location_cooldown(offer)
	if not save():
		robbery_cooldowns = previous
		return "save_failed"
	return "ready"

func _load_crew(file: ConfigFile) -> void:
	var raw: Variant = file.get_value("crew","hired",{})
	if raw is Dictionary:
		for id in DrivingContracts.CREW_ORDER:
			if raw.has(id) and underground_access(str(DrivingContracts.CREW[id]["gate"])):
				var value: Variant = raw[id]
				if typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_finite(float(value)):
					hired_crew[id] = clampi(int(value),0,DrivingContracts.CREW_MAX_XP)
	var selected: Variant = file.get_value("crew","preferred",[])
	if selected is Array:
		for id in selected:
			if id is String and hired_crew.has(id) and not preferred_crew.has(id) and preferred_crew.size()<DrivingContracts.CREW_MAX_ACTIVE:
				preferred_crew.append(id)

func crew_hire_status(id: String,world_id: String="",marker: Dictionary={}) -> String:
	if not DrivingContracts.CREW.has(id):
		return "unknown_member"
	if hired_crew.has(id):
		return "already_hired"
	var member: Dictionary = DrivingContracts.CREW[id]
	if not underground_access(str(member.gate)):
		return "rep_locked"
	if balance < crew_hire_fee(id,world_id,marker):
		return "insufficient_funds"
	return "ready"

func hire_crew(id: String,world_id: String="",marker: Dictionary={}) -> String:
	var status := crew_hire_status(id,world_id,marker)
	if status != "ready":
		return status
	var fee := crew_hire_fee(id,world_id,marker)
	balance -= fee
	hired_crew[id] = 0
	if not save():
		hired_crew.erase(id)
		balance += fee
		return "save_failed"
	changed.emit()
	return "hired"

func toggle_preferred_crew(id: String) -> String:
	if not hired_crew.has(id):
		return "not_hired"
	var previous: Array[String] = preferred_crew.duplicate()
	var result := "assigned"
	if preferred_crew.has(id):
		preferred_crew.erase(id)
		result = "unassigned"
	elif preferred_crew.size() >= DrivingContracts.CREW_MAX_ACTIVE:
		return "crew_full"
	else:
		preferred_crew.append(id)
	if not save():
		preferred_crew = previous
		return "save_failed"
	changed.emit()
	return result

func crew_for_offer(offer: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	var seats := DrivingContracts.robbery_payload(offer).x
	for id in preferred_crew:
		if ids.size() >= seats:
			break
		if hired_crew.has(id) and DrivingContracts.CREW.has(id) and underground_access(str(DrivingContracts.CREW[id]["gate"])):
			ids.append(id)
	return ids

func quote_crew(offer: Dictionary, ids: Array) -> Dictionary:
	if ids.is_empty() or not DrivingContracts.crew_ids_valid(offer,ids,hired_crew,underground_reputation):
		return {}
	return DrivingContracts.crew_quote(offer,ids,hired_crew)

func underground_career() -> Dictionary:
	return DrivingContracts.career_state(underground_reputation)

func underground_access(key: String) -> bool:
	return DrivingContracts.has_career_access(key,underground_reputation)

func record_completed_race(race_id: String, elapsed_seconds: float) -> Dictionary:
	# The race coordinator calls this only after a timed, completed 1/4-mile
	# run. Race tokens are saved to prevent double payout, even on restart.
	if race_id.length() < 5 or race_id.length()>150 or _claimed_races.has(race_id) or \
		is_nan(elapsed_seconds) or is_inf(elapsed_seconds) or elapsed_seconds < 7.0 or \
		elapsed_seconds > 180.0 or not owns(active_id):
		return {"result":"invalid_or_duplicate"}
	if _claimed_races.size()>=MAX_SOLO_CLAIMS:return {"result":"claim_history_full"}
	var old_player_level := player_level()
	var old_car_level := active_car_level()
	var prior_player_xp := player_xp
	var had_car_xp := car_xp.has(active_id)
	var prior_car_xp := int(car_xp.get(active_id,0))
	var prior_balance := balance
	var prior_rep := underground_reputation
	var prior_best := best_quarter_mile
	var prior_serial := next_part_uid
	var prior_inventory_size := upgrade_inventory.size()
	var prior_claims: Array[String] = _claimed_races.duplicate()
	var rewards: Dictionary = Progression.race_rewards(elapsed_seconds)
	if balance>MAX_FUNDS-int(rewards.cash):return {"result":"balance_overflow"}
	player_xp = mini(Progression.PLAYER_XP_STORAGE_CAP,
		player_xp + int(rewards.player_xp))
	car_xp[active_id] = mini(Progression.CAR_XP_STORAGE_CAP,
		prior_car_xp + int(rewards.car_xp))
	balance += int(rewards.cash)
	underground_reputation = mini(100000,underground_reputation + DrivingContracts.RACE_REPUTATION)
	if best_quarter_mile <= 0.0 or elapsed_seconds < best_quarter_mile:
		best_quarter_mile = elapsed_seconds
	var batch:=_event_draw(race_id,Loot.settings({},"drag",true),active_car_level(),"","drag",0.0,"race",{},"quarter",roundi(elapsed_seconds*1000),active_id)
	var earned_part:Dictionary=batch.first
	_claimed_races.append(race_id)
	if not batch.get("stored",true) or not _save_finish("races","quarter",roundi(elapsed_seconds*1000.0)):
		_undo_draw(batch)
		player_xp = prior_player_xp
		car_xp[active_id] = prior_car_xp
		if not had_car_xp:
			car_xp.erase(active_id)
		balance = prior_balance
		underground_reputation = prior_rep
		best_quarter_mile = prior_best
		_claimed_races = prior_claims
		upgrade_inventory.resize(prior_inventory_size)
		next_part_uid = prior_serial
		return {"result":"save_failed"}
	changed.emit()
	_present(batch)
	return {"result":"completed","player_xp":int(rewards.player_xp),
		"car_xp":int(rewards.car_xp),"cash":int(rewards.cash),
		"player_level_before":old_player_level,"player_level_after":player_level(),
		"car_level_before":old_car_level,"car_level_after":active_car_level(),
		"car_id":active_id,"seconds":elapsed_seconds,
		"underground_rep":underground_reputation-prior_rep,
		"rank_up":DrivingContracts.promotion_text(prior_rep,underground_reputation),
		"parts":batch.items,"part":earned_part,"part_uid":"up-%d" % prior_serial if not earned_part.is_empty() else ""}


## A verified timed start consumes its deterministic slot even if later
## abandoned. No client-provided ID or arbitrary multiplier is authoritative.
func has_dynamic_event_claim(event_id:String)->bool:
	var slot:=DynamicBonus.claim_slot(event_id)
	# A claimed UTC slot is consumed regardless of target/kind. Old clock
	# rollback cannot resurrect a pruned event after many legitimate starts.
	return slot<=0 or slot<=dynamic_event_latest_slot

func reserve_dynamic_event(event_id:String)->bool:
	if has_dynamic_event_claim(event_id):return false
	var previous:=dynamic_event_claims.duplicate()
	var previous_slot:=dynamic_event_latest_slot
	dynamic_event_latest_slot=DynamicBonus.claim_slot(event_id)
	dynamic_event_claims.append(event_id)
	if dynamic_event_claims.size()>DynamicBonus.MAX_RECENT_CLAIMS:dynamic_event_claims.pop_front()
	if not save():
		dynamic_event_claims=previous
		dynamic_event_latest_slot=previous_slot
		return false
	return true


## Career completion is keyed by stable map+event ID, not by run token.
## Each valid completed run may pay repeat rewards. First-win extras are
## atomically committed exactly once, even across restart and retry.
func completed_event_count(event_key: String) -> int:
	return int(completed_events.get(event_key,0))

func record_authored_race(run_id: String,elapsed_seconds: float,awards: Dictionary,
		event_key: String="", police_cleared: bool=false,drift_points:int=0,place:int=1,dynamic:bool=false) -> Dictionary:
	if run_id.length()<8 or run_id.length()>150 or _claimed_races.has(run_id) or \
			not is_finite(elapsed_seconds) or elapsed_seconds<0.1 or elapsed_seconds>7200.0 or not owns(active_id):
		return {"result":"invalid_or_duplicate"}
	if _claimed_races.size()>=MAX_SOLO_CLAIMS:return {"result":"claim_history_full"}
	if not EventRules.valid_event(awards) or not Loot.valid(awards):
		return {"result":"invalid_event"}
	if dynamic:
		var dynamic_world:=event_key.get_slice("::",0)
		if not DynamicBonus.valid_event_key(event_key) or not DynamicBonus.valid_race_receipt(dynamic_world,str(awards.get("id",""))) or (dynamic_world!=DynamicBonus.WORLD_ID and event_key!=dynamic_world+"::"+str(awards.get("id",""))):return {"result":"invalid_dynamic"}
	var placed:=place>1
	if place<1 or (placed and (awards.get("competition")!="elimination" or place>1+awards.get("enemy_starts",[]).size())):
		return {"result":"invalid_placement"}
	if awards.get("competition")=="drift" and drift_points<int(awards.get("drift_goal",500)):
		return {"result":"target_missed"}
	if (dynamic or int(awards.get("race_heat",0))>0) and not police_cleared:
		return {"result":"escape_required"}
	if event_key.is_empty():event_key="morrow-coast::"+str(awards.get("id","legacy"))
	var reason: String=EventRules.lock_reason(awards,self,
		event_key.get_slice("::",0)) if event_key.contains("::") else ""
	if not reason.is_empty():return {"result":"locked","reason":reason}
	var first_win:=not placed and completed_event_count(event_key)==0
	var values: Array[int]=[]
	for field in ["reward_cash","reward_player_xp","reward_car_xp"]:
		var amount: Variant=awards.get(field,0)
		var max_reward:=1000000 if field=="reward_cash" else 100000
		if typeof(amount) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(amount)) or \
				float(amount)!=floorf(float(amount)) or float(amount)<0 or float(amount)>max_reward:
			return {"result":"invalid_reward"}
		var extra_field: String="first_win_"+field
		var extra: Variant=awards.get(extra_field,0) if first_win else 0
		var total:=int(amount)+int(extra)
		values.append(total)
	if placed:
		# Use the same placement curves as the online grid. Larger solo
		# grids share the fourth-place floor. No win, unlock or time record.
		var scale:=OnlineRewards.payouts("street",mini(4,place),{
			"multiplayer_reward_custom":true,"multiplayer_reward_cash":values[0],
			"multiplayer_reward_player_xp":values[1],"multiplayer_reward_car_xp":values[2],
			"multiplayer_reward_part_chance":100})
		values.assign([int(scale.cash),int(scale.player_xp),int(scale.car_xp)])
	var boosted:=dynamic and not placed
	if boosted:
		values[0]=DynamicBonus.payout_bonus(values[0],EventRules.MAX_CASH*3)
		values[1]=DynamicBonus.payout_bonus(values[1],EventRules.MAX_XP*3)
		values[2]=DynamicBonus.payout_bonus(values[2],EventRules.MAX_XP*3)
	var cash:=values[0]
	if balance>MAX_FUNDS-cash:return {"result":"balance_overflow"}
	var driver_xp:=values[1]
	var vehicle_xp:=values[2]
	var previous_balance:=balance
	var previous_player_xp:=player_xp
	var had_car_xp := car_xp.has(active_id)
	var previous_car_xp:=int(car_xp.get(active_id,0))
	var previous_claims: Array[String]=_claimed_races.duplicate()
	var previous_events: Dictionary=completed_events.duplicate()
	var previous_rep:=underground_reputation
	var previous_inventory_count:=upgrade_inventory.size()
	var previous_part_uid:=next_part_uid
	# A completed race builds driver recognition; underground author rewards
	# remain the stronger configured reward and still require evading heat.
	var street_rep:=maxi(DrivingContracts.RACE_REPUTATION,int(awards.get("underground_rep_reward",0)))
	if placed:street_rep=0
	if boosted:street_rep=DynamicBonus.payout_bonus(street_rep,45)
	underground_reputation=mini(100000,underground_reputation+street_rep)
	balance+=cash
	player_xp=mini(Progression.PLAYER_XP_STORAGE_CAP,player_xp+driver_xp)
	car_xp[active_id]=mini(Progression.CAR_XP_STORAGE_CAP,previous_car_xp+vehicle_xp)
	_claimed_races.append(run_id)
	if not placed:completed_events[event_key]=completed_event_count(event_key)+1
	# First wins and subsequent completed runs use the same bounded inventory
	# and atomic payout contract; use actual authored mode, not race title.
	var family := "circuit" if str(awards.get("mode",""))=="circuit" else "sprint"
	var bonus:=0.0 # Legacy quantity bonus no longer applies.
	var rule:=Loot.settings(awards,family,not placed,place,0 if placed else -1)
	if boosted:rule=DynamicBonus.loot_rule(rule)
	var batch:=_event_draw(run_id,rule,active_car_level(),family,family,bonus,"race",awards,event_key,0 if placed else roundi(elapsed_seconds*1000),active_id,not placed,drift_points)
	var earned_part:Dictionary=batch.first
	if not batch.get("stored",true) or not (save() if placed else _save_finish("races",event_key,roundi(elapsed_seconds*1000.0))):
		_undo_draw(batch)
		balance=previous_balance
		player_xp=previous_player_xp
		car_xp[active_id]=previous_car_xp
		if not had_car_xp:
			car_xp.erase(active_id)
		_claimed_races=previous_claims
		completed_events=previous_events
		upgrade_inventory.resize(previous_inventory_count)
		next_part_uid=previous_part_uid
		underground_reputation=previous_rep
		return {"result":"save_failed"}
	changed.emit()
	_present(batch)
	return {"result":"completed","cash":cash,"player_xp":driver_xp,
		"car_xp":vehicle_xp,"first_win":first_win,"win_count":completed_event_count(event_key),"dynamic":boosted,
		"parts":batch.items,"part":earned_part,"part_uid":"up-%d"%previous_part_uid if not earned_part.is_empty() else "",
		"underground_rep":underground_reputation-previous_rep,
		"rank_up":DrivingContracts.promotion_text(previous_rep,underground_reputation)}

## A player may earn career rewards only for a completed, host-verified
## multiplayer finish. The network layer validates the final standings and
## supplies only the place, duration and staged car; amounts/templates are
## calculated exclusively here from bundled, bounded rules.
static func _valid_multiplayer_session_id(value: String) -> bool:
	if value.length() != 48:
		return false
	for c in value:
		if not "0123456789abcdef".contains(c):
			return false
	return true

func record_multiplayer_race(session_id: String, race_id: int, place: int,
		elapsed_ms: int, kind: String, car_id: String,
		race_settings: Dictionary = {},drift_points:int=0,world_key:String="online",cut:bool=false,dynamic:bool=false) -> Dictionary:
	if not Loot.valid(race_settings) or not _valid_multiplayer_session_id(session_id) or race_id < 1 or \
			race_id > 1000000000 or elapsed_ms < 1200 or elapsed_ms > 7200000 or \
			not owns(car_id) or Catalog.find_by_id(car_id).is_empty():
		return {"result":"invalid"}
	if dynamic and not DynamicBonus.valid_race_receipt(world_key,str(race_settings.get("id",""))):return {"result":"invalid_dynamic"}
	if race_settings.get("competition")=="drift" and drift_points<int(race_settings.get("drift_goal",500)):
		return {"result":"target_missed"}
	if cut and (race_settings.get("competition")!="elimination" or place<2 or elapsed_ms<1000*int(race_settings.get("cut_seconds",30))):
		return {"result":"invalid_placement"}
	var previous_race: int = int(multiplayer_claims.get(session_id,0))
	if race_id <= previous_race:
		return {"result":"already_claimed"}
	if multiplayer_claims.size() >= 8192 and not multiplayer_claims.has(session_id):
		return {"result":"claim_history_full"}
	# Reward configuration comes from the locally loaded, SHA-256-matched
	# published world, not an RPC amount supplied by another player.
	var payout: Dictionary = OnlineRewards.payouts(kind,place,race_settings)
	if payout.is_empty():
		return {"result":"invalid"}
	var boosted:=dynamic and not cut
	if boosted:
		for field in ["cash","player_xp","car_xp"]:
			payout[field]=DynamicBonus.payout_bonus(int(payout[field]),OnlineRewards.MAX_EXACT_REWARD)
	# Even without gameplay payout caps, never wrap the native 64-bit
	# balance if an extremely large authored prize is earned repeatedly.
	if balance > 9223372036854775807 - int(payout.cash):
		return {"result":"balance_overflow"}
	var prior_balance := balance
	var prior_player_xp := player_xp
	var prior_car_xp: int = int(car_xp.get(car_id,0))
	var previous_inventory_count := upgrade_inventory.size()
	var previous_part_uid := next_part_uid
	var old_claims := multiplayer_claims.duplicate()
	var prior_car_level := level_for_car(car_id)
	var prior_rep := underground_reputation
	if not cut:
		var street_rep:=DynamicBonus.payout_bonus(DrivingContracts.RACE_REPUTATION,45) if boosted else DrivingContracts.RACE_REPUTATION
		underground_reputation=mini(100000,underground_reputation+street_rep)
	balance += int(payout.cash)
	player_xp = mini(Progression.PLAYER_XP_STORAGE_CAP,
		player_xp + int(payout.player_xp))
	car_xp[car_id] = mini(Progression.CAR_XP_STORAGE_CAP,
		prior_car_xp + int(payout.car_xp))
	var key:="%s/%d/%s"%[session_id,race_id,car_id]
	var chance:=0 if cut else OnlineRewards.part_chance(place,race_settings)
	var rule:=Loot.settings(race_settings,kind,place==1,place,chance)
	if boosted:rule=DynamicBonus.loot_rule(rule)
	var batch:=_event_draw(key,rule,level_for_car(car_id),kind,kind,.08 if place==1 else 0.0,"race",race_settings,"online/"+world_key+"/"+str(race_settings.get("id",kind)),0 if cut else elapsed_ms,car_id,not cut,drift_points,world_key)
	var part:Dictionary=batch.first
	var part_uid:=str(part.get("item_uid",""))
	multiplayer_claims[session_id] = race_id
	if not batch.get("stored",true) or not (save() if cut else _save_finish("races")):
		_undo_draw(batch)
		balance = prior_balance
		player_xp = prior_player_xp
		car_xp[car_id] = prior_car_xp
		upgrade_inventory.resize(previous_inventory_count)
		next_part_uid = previous_part_uid
		multiplayer_claims = old_claims
		underground_reputation = prior_rep
		return {"result":"save_failed"}
	changed.emit()
	_present(batch)
	return {"result":"completed", "cash":int(payout.cash),"dynamic":boosted,
		"player_xp":int(payout.player_xp), "car_xp":int(payout.car_xp),
		"car_id":car_id, "car_level_before":prior_car_level,
		"car_level_after":level_for_car(car_id),
		"parts":batch.items,"part":part, "part_uid":part_uid,"underground_rep":underground_reputation-prior_rep}

## Fixed game-authored cash/XP/underground reputation, saved with a unique run token.
## A map marker cannot alter payouts or claim a run twice.
## Called only for a host-confirmed participant by the online robbery director.
## Recompute bounded rewards locally; never accept arbitrary cash from RPCs.
func record_coop_robbery(session_id: String, job_id: int, tier: String, risk: String, team_size: int, car_id: String, loot_fraction: float=1.0,world_id:String="morrow-coast",dynamic:bool=false) -> Dictionary:
	if dynamic and (world_id!=DynamicBonus.WORLD_ID or not DynamicBonus.valid_world(world_id)):return {"result":"invalid_dynamic"}
	if not is_finite(loot_fraction) or loot_fraction<=0.0 or loot_fraction>1.0:
		return {"result":"invalid_reward"}
	if not _valid_multiplayer_session_id(session_id) or job_id<1 or job_id>1000000000 or team_size<2 or team_size>4 or car_id!=active_id or not owns(car_id):
		return {"result":"invalid"}
	var offer := DrivingContracts.with_robbery_risk(DrivingContracts.make_robbery_offer(tier,"marker-campaign-robbery-"+tier,"marker-campaign-robbery-dropoff"),risk)
	if offer.is_empty():
		return {"result":"invalid"}
	return record_driving_contract("coop-"+session_id+"-"+str(job_id),world_id+"::coop_"+tier,"robbery",offer,[],team_size,loot_fraction,dynamic)

## Caller resolves the authored offer from the verified local world, never RPC reward fields.
func record_coop_authored_robbery(session_id: String,job_id: int,world_id: String,contact_id: String,offer: Dictionary,team_size: int,car_id: String,loot_fraction: float,dynamic:bool=false) -> Dictionary:
	if not _valid_multiplayer_session_id(session_id) or job_id<1 or job_id>1000000000 or team_size<2 or team_size>4 or car_id!=active_id or not owns(car_id) or str(offer.get("kind",""))!="robbery":
		return {"result":"invalid"}
	if dynamic and not DynamicBonus.valid_world(world_id):return {"result":"invalid_dynamic"}
	if underground_reputation<DrivingContracts.required_rep(offer) or player_level()<int(offer.get("required_player_level",1)):
		return {"result":"locked"}
	var prerequisite:=str(offer.get("required_race_id",""))
	if not prerequisite.is_empty() and completed_event_count(world_id+"::"+prerequisite)<=0:return {"result":"locked"}
	return record_driving_contract("coop-"+session_id+"-"+str(job_id),world_id+"::"+contact_id+"_"+str(offer.get("id","")),"robbery",offer,[],team_size,loot_fraction,dynamic)

func record_driving_contract(run_id: String, event_key: String, kind: String, offer: Dictionary = {}, crew_ids: Array = [], team_size: int = 1, loot_fraction: float = 1.0,dynamic:bool=false) -> Dictionary:
	if dynamic and (kind!="robbery" or not DynamicBonus.valid_robbery_receipt(event_key,offer)):return {"result":"invalid_dynamic"}
	if not is_finite(loot_fraction) or loot_fraction<=0.0 or loot_fraction>1.0 or (kind!="robbery" and loot_fraction!=1.0):
		return {"result":"invalid_reward"}
	if run_id.length() < 12 or run_id.length() > 150:
		return {"result":"invalid_or_duplicate"}
	if event_key.length() < 5 or event_key.length() > 160:
		return {"result":"invalid_or_duplicate"}
	if driving_contract_claims.has(run_id) or not owns(active_id):
		return {"result":"invalid_or_duplicate"}
	if not DrivingContracts.valid_kind(kind) or driving_contract_claims.size() >= 4096:
		return {"result":"invalid_or_duplicate"}
	if not Loot.valid(offer) or not DrivingContracts.valid_robbery_profile(kind,offer):
		return {"result":"invalid_reward"}
	if not DrivingContracts.robbery_profile(offer).is_empty() and underground_reputation < DrivingContracts.required_rep(offer):
		return {"result":"locked"}
	# Never trust arbitrary map JSON reward amounts: reject out-of-range values
	# even when a caller bypasses the editor's schema validation.
	for field in DrivingContracts.REWARD_LIMITS:
		if not offer.has(field):
			continue
		var amount: Variant = offer[field]
		if typeof(amount) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(amount)) or \
				float(amount) != floorf(float(amount)) or int(amount) < 0 or \
				int(amount) > int(DrivingContracts.REWARD_LIMITS[field]):
			return {"result":"invalid_reward"}
	if offer.has("repeatable") and typeof(offer.repeatable) != TYPE_BOOL:
		return {"result":"invalid_offer"}
	if not bool(offer.get("repeatable",true)) and int(completed_driving_contracts.get(event_key,0)) > 0:
		return {"result":"already_completed"}
	if not DrivingContracts.crew_ids_valid(offer,crew_ids,hired_crew,underground_reputation) or (not crew_ids.is_empty() and kind!="robbery"):
		return {"result":"invalid_crew"}
	if team_size<1 or team_size>4 or (team_size>1 and (kind!="robbery" or not crew_ids.is_empty())):
		return {"result":"invalid_team"}
	var rewards: Dictionary = DrivingContracts.configured_reward(kind,offer)
	var cash: int = floori(float(rewards.get("cash",0))/float(team_size))
	var driver_xp: int = int(rewards.get("player_xp",0))
	var vehicle_xp: int = int(rewards.get("car_xp",0))
	var reputation: int = int(rewards.get("underground_rep",0))
	var crew_cut := 0
	var crew_xp := 0
	var previous_crew: Dictionary = hired_crew.duplicate(true)
	if not crew_ids.is_empty():
		var quote := quote_crew(offer,crew_ids)
		cash = int(quote.cash)
		crew_cut = int(quote.cut)
		reputation = int(quote.underground_rep)
		crew_xp = DrivingContracts.crew_xp_reward(offer)
	# Apply the earned fraction after the normal risk, team and crew quote.
	# Default 1.0 preserves all other contract and multiplayer callers.
	cash = floori(float(cash)*loot_fraction)
	crew_cut = floori(float(crew_cut)*loot_fraction)
	driver_xp=DrivingContracts.earned_progress(driver_xp,loot_fraction)
	vehicle_xp=DrivingContracts.earned_progress(vehicle_xp,loot_fraction)
	reputation=DrivingContracts.earned_progress(reputation,loot_fraction)
	crew_xp=DrivingContracts.earned_progress(crew_xp,loot_fraction)
	if dynamic:
		var max_cash:=DynamicBonus.payout_bonus(DrivingContracts.MAX_PROFILE_CASH if not DrivingContracts.robbery_profile(offer).is_empty() else int(DrivingContracts.REWARD_LIMITS["cash"]),MAX_FUNDS)
		cash=DynamicBonus.payout_bonus(cash,max_cash)
		crew_cut=DynamicBonus.payout_bonus(crew_cut,max_cash)
		driver_xp=DynamicBonus.payout_bonus(driver_xp,2250)
		vehicle_xp=DynamicBonus.payout_bonus(vehicle_xp,1800)
		reputation=DynamicBonus.payout_bonus(reputation,45)
	var prior_balance := balance
	var prior_player_xp := player_xp
	var had_car_xp := car_xp.has(active_id)
	var prior_car_xp := int(car_xp.get(active_id,0))
	var prior_rep := underground_reputation
	if balance>MAX_FUNDS-cash:return {"result":"balance_overflow"}
	if not completed_driving_contracts.has(event_key) and completed_driving_contracts.size()>=1024:return {"result":"history_full"}
	var prior_completed := int(completed_driving_contracts.get(event_key,0))
	balance += cash
	player_xp = mini(Progression.PLAYER_XP_STORAGE_CAP, player_xp + driver_xp)
	car_xp[active_id] = mini(Progression.CAR_XP_STORAGE_CAP, prior_car_xp + vehicle_xp)
	underground_reputation = mini(100000, underground_reputation + reputation)
	for id in crew_ids:
		hired_crew[id] = mini(DrivingContracts.CREW_MAX_XP,int(hired_crew[id])+crew_xp)
	driving_contract_claims[run_id] = true
	completed_driving_contracts[event_key] = mini(100000, prior_completed + 1)
	var count_before:=upgrade_inventory.size()
	var serial_before:=next_part_uid
	# The first four paid jobs train the starter career to Common eligibility.
	# No repeated bonus on switching vehicles or on an old high-level profile.
	var prior_training:=int(workshop.training)
	if cash>0 and prior_training<4 and prior_car_xp<Progression.car_threshold(10) and workshop.jobs<4 and (kind!="robbery" or loot_fraction>=0.5):
		workshop.training+=1
		var ideal_floor:=floori(float(Progression.car_threshold(10))*int(workshop.training)/4.0)
		# A partial heist cannot receive a full training-floor bonus.
		var floor_xp:=prior_car_xp+DrivingContracts.earned_progress(maxi(0,ideal_floor-prior_car_xp),loot_fraction)
		if floor_xp>int(car_xp[active_id]):
			car_xp[active_id]=floor_xp
			vehicle_xp=floor_xp-prior_car_xp
	var rule:=Loot.settings(offer,kind)
	if dynamic:rule=DynamicBonus.loot_rule(rule)
	var bonus:=0.0 # Risk still affects mission cash/time and authored rarity band.
	var batch:=_event_draw(run_id,rule,active_car_level(),"street" if kind=="getaway" else "",kind,bonus,"job",offer,event_key,0,active_id,cash>0)
	var part:Dictionary=batch.first
	if not batch.get("stored",true) or not _save_finish("jobs"):
		_undo_draw(batch)
		workshop.training=prior_training
		upgrade_inventory.resize(count_before)
		next_part_uid=serial_before
		balance = prior_balance
		player_xp = prior_player_xp
		car_xp[active_id] = prior_car_xp
		if not had_car_xp:
			car_xp.erase(active_id)
		underground_reputation = prior_rep
		hired_crew = previous_crew
		driving_contract_claims.erase(run_id)
		if prior_completed == 0:
			completed_driving_contracts.erase(event_key)
		else:
			completed_driving_contracts[event_key] = prior_completed
		return {"result":"save_failed"}
	changed.emit()
	_present(batch)
	return {"result":"completed","parts":batch.items,"part":part,"cash":cash,"player_xp":driver_xp,"dynamic":dynamic,
		"car_xp":vehicle_xp,"underground_rep":underground_reputation-prior_rep,
		"crew_cut":crew_cut,"crew_xp":crew_xp,"crew_count":crew_ids.size(),
		"rank_up":DrivingContracts.promotion_text(prior_rep,underground_reputation)}

# Entry fee is paid once when a validated race is staged, after the grid
# has been prepared. Loss, false start, quit or arrest does not refund it.
func pay_race_entry(awards: Dictionary) -> bool:
	if not EventRules.valid_event(awards) or not Loot.valid(awards):return false
	var fee:=int(awards.get("entry_fee",0))
	if fee==0:return true
	if fee>balance:return false
	balance-=fee
	if not save():
		balance+=fee
		return false
	changed.emit()
	return true

func credit(amount: int) -> bool:
	if amount <= 0:
		return false
	balance += amount
	if not save():
		balance -= amount
		return false
	changed.emit()
	return true


func save() -> bool:
	if developer_mode or not persist_enabled:
		return true
	if _save_blocked:return false
	if FileAccess.file_exists(SAVE_PATH):
		var current:=ConfigFile.new()
		if current.load(SAVE_PATH)!=OK or str(current.get_value("workshop","revision",""))!=_revision:return false
	var file := ConfigFile.new()
	file.set_value("economy", "balance", balance)
	file.set_value("economy", "owned_ids", owned.keys())
	file.set_value("economy", "active_id", active_id)
	file.set_value("properties","owned_garages",owned_garages.keys())
	file.set_value("properties","preferred_garages",preferred_garages)
	file.set_value("progression","player_xp",player_xp)
	file.set_value("progression","car_xp",car_xp)
	file.set_value("progression","best_quarter_mile",best_quarter_mile)
	file.set_value("progression","claimed_races",_claimed_races)
	file.set_value("progression","completed_events",completed_events)
	file.set_value("progression","multiplayer_claims",multiplayer_claims)
	file.set_value("progression","driving_contract_claims",driving_contract_claims)
	file.set_value("progression","dynamic_event_claims",dynamic_event_claims)
	file.set_value("progression","dynamic_event_latest_slot",dynamic_event_latest_slot)
	file.set_value("progression","completed_driving_contracts",completed_driving_contracts)
	file.set_value("progression","underground_reputation",underground_reputation)
	file.set_value("contracts","robbery_cooldowns",robbery_cooldowns)
	file.set_value("crew","hired",hired_crew)
	file.set_value("crew","preferred",preferred_crew)
	file.set_value("upgrades","inventory",upgrade_inventory)
	file.set_value("upgrades","loadouts",upgrade_loadouts)
	file.set_value("upgrades","next_uid",next_part_uid)
	file.set_value("workshop","version",2)
	var revision:=Crypto.new().generate_random_bytes(16).hex_encode()
	file.set_value("workshop","revision",revision)
	file.set_value("workshop","pages",inbox.pages)
	file.set_value("workshop","presets",presets)
	file.set_value("workshop","tour",tour)
	file.set_value("workshop","reserve",reserve)
	for group in workshop:file.set_value("workshop",group,workshop[group])
	# Never open the working career for truncation. Check the completed sibling file first.
	var target:=ProjectSettings.globalize_path(SAVE_PATH)
	var staged:=target+".writing"
	var data:=file.encode_to_text().to_utf8_buffer()
	var handle:=FileAccess.open(staged,FileAccess.WRITE)
	if handle==null:return false
	handle.store_buffer(data)
	handle.close()
	if FileAccess.get_file_as_bytes(staged)==data and DirAccess.rename_absolute(staged,target)==OK:
		_revision=revision
		return true
	DirAccess.remove_absolute(staged)
	return false


static func dollars(value: int) -> String:
	var digits := str(absi(value))
	var formatted := ""
	while digits.length() > 3:
		formatted = "," + digits.substr(digits.length() - 3) + formatted
		digits = digits.substr(0, digits.length() - 3)
	return ("-$" if value < 0 else "$") + digits + formatted
