extends Node
## Limited-time bonus rotation. The published authored race/contract remains
## the actual activity. Only host/offline authority may claim a rotation;
## clients can render validated snapshots but cannot select or claim one.
const WORLD_ID:="haven-reach.world.json"

const Bonus=preload("res://scripts/world/dynamic_event_bonus.gd")
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const ContractRules=preload("res://scripts/world/driving_contract_rules.gd")
const MarkerRules=preload("res://scripts/world/authored_marker_rules.gd")
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
const RobberySession=preload("res://scripts/robbery/robbery_session.gd")
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
signal rotation_changed
var enabled:=false
var world_id:=""
var authoritative:=true
var slot_seconds:=360
var minimum_window_seconds:=180
var maximum_window_seconds:=300
var catalog: Dictionary={}
var _race_keys: Array[String]=[]
var _robbery_keys: Array[String]=[]
var _economy: Object
var _current: Dictionary={}
var _highest_slot:=-1
var _last_slot:=-1
var _consumed_slot:=-1
var _deadline_ms:=0
var _poll_clock:=0.0
var _test_clock: Callable

static func robbery_key(contact_id:String,offer_id:String,site_id:String)->String:
	return contact_id+"/"+offer_id+"/"+site_id

static func _key(kind:String,target_id:String)->String:
	return kind+"|"+target_id

static func _integer(value:Variant,lo:int,hi:int)->bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value)) and float(value)>=float(lo) and float(value)<=float(hi)

static func _marker_position(marker:Dictionary)->Vector2:
	return Vector2(float(marker.get("x",INF)),float(marker.get("y",INF)))

func _rotation_id(slot:int,kind:String,target_id:String)->String:
	return "%s:%d:%s:%s"%[Bonus.claim_prefix(world_id),slot,kind,target_id]

func eligible_target(kind:String,target_id:String)->bool:
	return enabled and catalog.has(_key(kind,target_id))

# Online presentation may arrive after a newer snapshot or after expiry;
# the token must still be canonical for that immutable world and slot.
func valid_token(id:String,kind:String,target_id:String)->bool:
	if not eligible_target(kind,target_id) or not Bonus.matches_claim(id,world_id,kind,target_id):return false
	var canonical:=_candidate_for_slot(Bonus.claim_slot(id))
	return canonical.get("kind","")==kind and canonical.get("target_id","")==target_id

func configure(data:Dictionary,economy: Object,is_authority:bool)->void:
	_economy=economy
	authoritative=is_authority
	world_id=str(data.get("editor_world_id",""))
	enabled=false
	catalog.clear()
	_race_keys.clear()
	_robbery_keys.clear()
	_current.clear()
	_highest_slot=-1
	_last_slot=-1
	_consumed_slot=-1
	_deadline_ms=0
	if not Bonus.valid_world(world_id) or not bool(data.get("editor_published_world",false)):return
	var config:Dictionary=Bonus.policy(world_id)
	if config.is_empty():return
	if not _integer(config.get("slot_seconds"),240,900) or not _integer(config.get("minimum_window_seconds"),60,300) or not _integer(config.get("maximum_window_seconds"),60,300):return
	slot_seconds=int(config.slot_seconds)
	minimum_window_seconds=int(config.minimum_window_seconds)
	maximum_window_seconds=int(config.maximum_window_seconds)
	if maximum_window_seconds<minimum_window_seconds or maximum_window_seconds>slot_seconds-30:return
	var race_ids: Variant=config.get("race_ids",[])
	var contact_ids: Variant=config.get("robbery_contact_ids",[])
	if not race_ids is Array or not contact_ids is Array or race_ids.size()>32 or contact_ids.size()>16:return
	var robbery_target_keys:Variant=config.get("robbery_target_keys",[])
	# Haven retains its exact historic contact-based policy. Every new map
	# must explicitly name each validated contact/offer/site combination.
	if world_id!=WORLD_ID and (not robbery_target_keys is Array or robbery_target_keys.is_empty() or robbery_target_keys.size()>64):return
	for race in data.get("editor_races",[]):
		if not race is Dictionary:continue
		var id:=str(race.get("id",""))
		if id not in race_ids or not EventRules.valid_event(race) or not Loot.valid(race):continue
		# Only deliberately selected surface street routes, standard
		# competitions and eligible one-part authored prizes. No tunnel,
		# circuit-only facility, drift, elimination or inaccessible coordinate.
		if str(race.get("competition","standard"))!="standard" or int(race.get("race_heat",0))>1 or not bool(race.get("repeatable",true)) or int(race.get("loot_max",1))==0:continue
		var points: Variant=race.get("points",[])
		if not points is Array or points.size()<2:continue
		var valid:=true
		for point in points:
			if not point is Dictionary or not _marker_position(point).is_finite() or ObjectiveLayer.point_layer(point)!=0:
				valid=false
				break
		var start: Variant=race.get("signup",race.get("player_start",{}))
		if start is Dictionary and ObjectiveLayer.point_layer(start)!=0:continue
		if not valid or not start is Dictionary or not _marker_position(start).is_finite():continue
		var key:=_key("race",id)
		var base_heat:=int(race.get("race_heat",0))
		catalog[key]={"kind":"race","target_id":id,"name":str(race.get("name",id)),"position_m":_marker_position(start),"layer":0,"heat":Bonus.heat(base_heat),"base_heat":base_heat}
		if not _race_keys.has(key):_race_keys.append(key)
	var markers: Dictionary={}
	for entry in data.get("editor_markers",[]):
		if not entry is Dictionary:continue
		var marker: Variant=entry.get("marker",entry)
		if marker is Dictionary and MarkerRules.valid(marker) and bool(marker.get("properties",{}).get("enabled",true)) and _marker_position(marker).is_finite():
			markers[str(marker.get("id",""))]=marker
	for contact_id in contact_ids:
		var contact: Dictionary=markers.get(str(contact_id),{})
		if contact.get("type","")!="contract_contact" or ObjectiveLayer.marker_layer(contact)!=0:continue
		for offer in contact.get("properties",{}).get("offers",[]):
			if not offer is Dictionary or offer.get("kind","")!="robbery" or not bool(offer.get("repeatable",true)) or not ContractRules.valid_offer(offer,contact,markers) or not RobberySession.supports(offer):continue
			var drop: Dictionary=markers.get(str(offer.get("destination_marker_id","")),{})
			if drop.get("type","")!="contract_dropoff" or ObjectiveLayer.marker_layer(drop)!=0:continue
			for site_id in ContractRules.robbery_target_ids(offer):
				var site: Dictionary=markers.get(site_id,{})
				if site.get("type","")!="robbery_target" or ObjectiveLayer.marker_layer(site)!=0:continue
				var selected:=ContractRules.with_robbery_target(offer,site_id)
				if selected.is_empty() or int(selected.get("loot_max",1))==0:continue
				var id:=robbery_key(str(contact_id),str(offer.get("id","")),str(site_id))
				if world_id!=WORLD_ID and id not in robbery_target_keys:continue
				var key:=_key("robbery",id)
				var standard_offer:=selected if ContractRules.robbery_profile(selected).is_empty() else ContractRules.with_robbery_risk(selected,"standard")
				var base_heat:=ContractRules.configured_wanted("robbery",standard_offer)
				catalog[key]={"kind":"robbery","target_id":id,"name":str(site.get("name",offer.get("title","Robbery"))),"position_m":_marker_position(contact),"target_position_m":_marker_position(site),"layer":0,"heat":Bonus.heat(base_heat),"base_heat":base_heat,"contact_id":str(contact_id),"offer_id":str(offer.get("id","")),"site_id":str(site_id),"contact_name":str(contact.get("name","Contact"))}
				if not _robbery_keys.has(key):_robbery_keys.append(key)
	_race_keys.sort()
	_robbery_keys.sort()
	enabled=not _race_keys.is_empty() or not _robbery_keys.is_empty()

func _ready()->void:
	name="DynamicEvents"
	add_to_group("dynamic_events")
	process_mode=Node.PROCESS_MODE_ALWAYS
	set_process(enabled and authoritative)

func _clock()->Array:
	if _test_clock.is_valid():return _test_clock.call()
	return [floori(Time.get_unix_time_from_system()*1000.0),Time.get_ticks_msec()]

## Unit and real-scene QA can choose an exact clock without altering system
## time. This is not available in live profiles or production exports.
func set_test_clock(clock:Callable)->bool:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if not OS.has_feature("debug") or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or not clock.is_valid() or _current.get("state","")=="claimed":return false
	_test_clock=clock
	_current.clear()
	_highest_slot=-1
	_last_slot=-1
	_deadline_ms=0
	return true

func _digest(slot:int,salt:String)->int:
	return ("%s|%d|%s|dynamic-v1"%[world_id,slot,salt]).sha256_text().left(12).hex_to_int()

func _candidate_for_slot(slot:int)->Dictionary:
	if not enabled:return {}
	# Alternate broad activities so both types regularly appear, randomly
	# select a canonical authored target inside that type with stable seed.
	# The slot never rerolls on reload, vehicle swap, host restart or rejoin.
	var keys: Array[String]=_race_keys if slot%2==0 else _robbery_keys
	if keys.is_empty():keys=_robbery_keys if slot%2==0 else _race_keys
	if keys.is_empty():return {}
	return catalog[keys[posmod(_digest(slot,"target"),keys.size())]].duplicate(true)

func _window_seconds(slot:int)->int:
	return minimum_window_seconds+posmod(_digest(slot,"window"),maximum_window_seconds-minimum_window_seconds+1)

func _process(dt:float)->void:
	_poll_clock+=dt
	if _poll_clock<0.5:return
	_poll_clock=0.0
	_refresh()

func _refresh()->void:
	if not enabled or not authoritative:return
	var clock:=_clock()
	var unix_ms:=int(clock[0])
	var now_ms:=int(clock[1])
	if unix_ms<=0:return
	# Once legitimately started, the run owns its frozen claim even after
	# the advertised window. Directors complete/cancel it after real play.
	if _current.get("state","")=="claimed":return
	var slot:=floori(float(unix_ms)/float(slot_seconds*1000))
	if slot<_highest_slot:
		if not _current.is_empty():
			_current.clear()
			rotation_changed.emit()
		return
	_highest_slot=maxi(_highest_slot,slot)
	if _last_slot==slot:
		if not _current.is_empty() and now_ms>=_deadline_ms:
			_current.clear()
			rotation_changed.emit()
		return
	_last_slot=slot
	var prior:=str(_current.get("id",""))
	_current.clear()
	var candidate:=_candidate_for_slot(slot)
	var available_ms:=slot*slot_seconds*1000+_window_seconds(slot)*1000-unix_ms
	if available_ms>0 and slot!=_consumed_slot and not candidate.is_empty():
		var id:=_rotation_id(slot,str(candidate.kind),str(candidate.target_id))
		if is_instance_valid(_economy) and _economy.has_method("has_dynamic_event_claim") and not bool(_economy.call("has_dynamic_event_claim",id)):
			candidate.id=id
			candidate.slot=slot
			candidate.state="available"
			_deadline_ms=now_ms+available_ms
			_current=candidate
	if str(_current.get("id",""))!=str(prior):rotation_changed.emit()

func snapshot()->Dictionary:
	_refresh()
	if not enabled or _current.is_empty():return {}
	var now:=int(_clock()[1])
	var remaining:=maxi(0,_deadline_ms-now)
	if remaining==0 and _current.get("state","")!="claimed":return {}
	var view:=_current.duplicate(true)
	view.remaining_ms=remaining
	view.expires_at_ms=_deadline_ms
	return view

func active_for(kind:String,target_id:String)->Dictionary:
	var view:=snapshot()
	if view.get("state","")!="available" or view.get("kind","")!=kind or view.get("target_id","")!=target_id:return {}
	return view

func active_robbery_for_offer(contact_id:String,offer_id:String)->Dictionary:
	var view:=snapshot()
	if view.get("state","")!="available" or view.get("kind","")!="robbery" or view.get("contact_id","")!=contact_id or view.get("offer_id","")!=offer_id:return {}
	return view

func claim(id:String,kind:String,target_id:String)->bool:
	if not authoritative or not enabled:return false
	var view:=active_for(kind,target_id)
	if view.is_empty() or str(view.id)!=id or not is_instance_valid(_economy) or not _economy.has_method("reserve_dynamic_event"):return false
	# Atomically consume this time-slot before a legitimately verified
	# start. This prevents scene/reset farming and stale bonus claims.
	if not bool(_economy.call("reserve_dynamic_event",id)):return false
	_current.state="claimed"
	_consumed_slot=int(_current.slot)
	rotation_changed.emit()
	return true

func complete(id:String)->bool:
	if not authoritative or _current.get("state","")!="claimed" or _current.get("id","")!=id:return false
	_current.clear()
	rotation_changed.emit()
	_refresh()
	return true

func cancel(id:String)->bool:
	return complete(id)

## Called only by the network's host-authority RPC. A guest cannot create
## claims; even presentation is re-derived from its matched world catalog.
## Use remaining milliseconds and a local monotonic deadline, never host ticks.
func apply_snapshot(payload:Dictionary)->bool:
	if authoritative or not enabled:return false
	if payload.is_empty():
		if not _current.is_empty():
			_consumed_slot=maxi(_consumed_slot,int(_current.get("slot",-1)))
			_current.clear()
			rotation_changed.emit()
		return true
	var kind:=str(payload.get("kind",""))
	var target_id:=str(payload.get("target_id",""))
	var slot: Variant=payload.get("slot",-1)
	var state:=str(payload.get("state",""))
	var remaining: Variant=payload.get("remaining_ms",-1)
	if not _integer(slot,1,1000000000) or not _integer(remaining,0,maximum_window_seconds*1000) or state not in ["available","claimed"]:return false
	var id:=_rotation_id(int(slot),kind,target_id)
	if payload.get("id","")!=id or int(slot)<_highest_slot or int(slot)<=_consumed_slot:return false
	var canonical:=_candidate_for_slot(int(slot))
	if canonical.is_empty() or canonical.get("kind","")!=kind or canonical.get("target_id","")!=target_id:return false
	if int(remaining)==0 and state=="available":return false
	# Never permit a delayed available snapshot to undo a claimed state.
	if _current.get("id","")==id and _current.get("state","")=="claimed" and state=="available":return false
	_highest_slot=maxi(_highest_slot,int(slot))
	var changed: bool=_current.get("id","")!=id or _current.get("state","")!=state
	canonical.id=id
	canonical.slot=int(slot)
	canonical.state=state
	_current=canonical
	_deadline_ms=int(_clock()[1])+int(remaining)
	if changed:rotation_changed.emit()
	return true
