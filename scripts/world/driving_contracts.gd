extends Node2D
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
## Vehicle-only world contracts. No player avatars or building interiors.
## Uses authoritative map markers, the existing police pursuit, shared car
## collection and real road-route planner, rather than custom teleport jobs.
const Rules = preload("res://scripts/world/driving_contract_rules.gd")
const PPM := 20.0
const MarkerAreas=preload("res://scripts/world/authored_marker_rules.gd")
const RobberySession=preload("res://scripts/robbery/robbery_session.gd")
const RobberyPopup=preload("res://scripts/robbery/robbery_popup.gd")
var robbery_popup: CanvasLayer
var loot_fraction:=1.0
const HudStyle = preload("res://scripts/ui/driving_hud.gd")
const DynamicBonus=preload("res://scripts/world/dynamic_event_bonus.gd")
var player: VehicleController2D
var world: Node2D
var economy: Object
var police: Node2D
var marker_source: Node2D
var map_hud: CanvasLayer
var active: Dictionary = {}
var destination: Dictionary = {}
var robbery_target: Dictionary = {}
var offer_settings: Dictionary = {}
var mission_crew: Array = []

func _crew_quote(offer: Dictionary) -> Dictionary:
	return economy.call("quote_crew",offer,mission_crew) if is_instance_valid(economy) and economy.has_method("quote_crew") else {}

func _robbery_hold(offer: Dictionary) -> float:
	return maxf(3.0,Rules.configured_robbery_hold(offer)*float(_crew_quote(offer).get("hold_factor",1.0)))

func _completed_lower(offer: Dictionary, progress: float) -> String:
	return Rules.completed_lower_risk(offer,progress,float(_crew_quote(offer).get("hold_factor",1.0)))

func _robbery_cash(offer: Dictionary) -> int:
	return int(_crew_quote(offer).get("cash",Rules.configured_reward("robbery",offer).cash))
var stage := "delivery"
var robbery_progress := 0.0
var early_finish_requested := false
var robbery_meter: ProgressBar
var robbery_status: Label
var early_finish_button: Button
var remaining_seconds := 0.0
var started_car_id := ""
var run_token := ""
var dynamic_claim_id := ""
var _dynamic_pursuit_started:=false
var _dynamic_clean_escape:=false
var _run_sequence := 0
var notice := "NO ACTIVE CONTRACT"
var notice_seconds := 0.0
var hud_layer: CanvasLayer
var readout: Label
var status_host: VBoxContainer
var contract_panel: PanelContainer
var contract_title: Label
var deadline_bar: ProgressBar
var initial_seconds := 0.0
var abandon_button: Button

func _ready() -> void:
	name = "DrivingContracts"
	add_to_group("streetbound_contracts")
	if not is_instance_valid(player) or not is_instance_valid(economy):
		return
	player.vehicle_reset.connect(_on_vehicle_reset)
	if is_instance_valid(police):
		police.connect("busted",Callable(self,"_on_police_busted"))
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 4
	add_child(hud_layer)
	var parent: Node = status_host if is_instance_valid(status_host) else hud_layer
	contract_panel = HudStyle.status_card(parent,Color("#63d6da"))
	if not is_instance_valid(status_host):
		contract_panel.position = Vector2(16,140)
	var column := VBoxContainer.new()
	contract_panel.add_child(column)
	contract_title = HudStyle.status_text(column,"CONTRACT",11,Color("#63d6da"))
	readout = HudStyle.status_text(column,"",14,Color("#eaf2e8"))
	deadline_bar = HudStyle.status_bar(column,Color("#63d6da"))
	robbery_status = HudStyle.status_text(column,"",12,Color("#f2bd78"))
	robbery_status.hide()
	robbery_meter = HudStyle.status_bar(column,Color("#f2bd78"))
	robbery_meter.hide()
	early_finish_button = Button.new()
	early_finish_button.text = "FINISH LOWER REWARD"
	early_finish_button.visible = false
	early_finish_button.pressed.connect(_request_early_finish)
	column.add_child(early_finish_button)
	abandon_button = Button.new()
	abandon_button.text = "ABANDON CONTRACT"
	abandon_button.pressed.connect(abandon)
	abandon_button.visible = false
	column.add_child(abandon_button)
	readout.text = ""

func _find_dropoff(id: String) -> Dictionary:
	if not is_instance_valid(marker_source):
		return {}
	for marker in marker_source.get("markers"):
		if str(marker.get("id","")) == id and str(marker.get("type","")) == "contract_dropoff":
			if marker_source.has_method("_enabled") and not bool(marker_source.call("_enabled", marker)):
				return {}
			return marker
	return {}

func _find_robbery_target(id: String) -> Dictionary:
	if not is_instance_valid(marker_source):
		return {}
	for item in marker_source.get("markers"):
		if str(item.get("id","")) == id and str(item.get("type","")) == "robbery_target":
			if marker_source.has_method("_enabled") and not bool(marker_source.call("_enabled",item)):
				return {}
			return item
	return {}

func available_collection_kg()->int:
	if not is_instance_valid(player) or player.config==null:return 0
	return RobberySession.free_capacity_kg(player.config.cargo_capacity_kg,player.mission_cargo_kg)

func projected_payload_mass(offer: Dictionary) -> float:
	var payload := Rules.robbery_payload(offer)
	var factor := 1.0
	if is_instance_valid(player) and player.config != null:
		factor = player.config.mission_cargo_mass_factor
	return float(payload.x)*75.0 + float(available_collection_kg() if RobberySession.supports(offer) else payload.y)*clampf(factor,0.8,1.0)

func vehicle_requirement(offer: Dictionary) -> String:
	if Rules.robbery_payload(offer) == Vector2i.ZERO and not RobberySession.supports(offer):
		return ""
	if not is_instance_valid(player) or player.config == null:
		return "VEHICLE UNAVAILABLE"
	return Rules.capacity_reason(offer,player.config.seating_capacity,player.config.cargo_capacity_kg,player.mission_cargo_kg)

func _rotation_clock() -> int:
	return int(world.call("rotation_clock")) if is_instance_valid(world) and world.has_method("rotation_clock") else -1

func robbery_availability(offer: Dictionary) -> Dictionary:
	if not is_instance_valid(economy) or not is_instance_valid(marker_source):
		return {}
	var best: Dictionary={}
	for id in Rules.robbery_target_ids(offer):
		if _find_robbery_target(id).is_empty():continue
		var candidate: Dictionary=economy.call("robbery_availability",str(marker_source.get("world_id")),Rules.with_robbery_target(offer,id),-1,_rotation_clock())
		if bool(candidate.get("available",false)):return candidate
		if best.is_empty() or int(candidate.get("cooldown",0))<int(best.get("cooldown",0)):best=candidate
	return best if not best.is_empty() else {"available":false,"rotation_seconds":0}

func offer_lock_reason(contact: Dictionary, offer: Dictionary) -> String:
	if not is_instance_valid(economy):
		return "CONTRACTS UNAVAILABLE"
	if int(economy.call("player_level")) < int(offer.get("required_player_level",1)):
		return "REQUIRES DRIVER LEVEL %d" % int(offer.get("required_player_level",1))
	if int(economy.get("underground_reputation")) < Rules.required_rep(offer):
		return "REQUIRES REP %d / %d MORE" % [Rules.required_rep(offer),Rules.required_rep(offer)-int(economy.get("underground_reputation"))]
	var prerequisite:=str(offer.get("required_race_id",""))
	if not prerequisite.is_empty():
		var event_key:=str(marker_source.get("world_id"))+"::"+prerequisite
		if int(economy.call("completed_event_count",event_key))<=0:
			var race_title:=prerequisite
			for race in marker_source.get("races"):
				if is_instance_valid(race) and race.get("definition") is Dictionary and str(race.get("definition").get("id",""))==prerequisite:
					race_title=str(race.get("race_title"));break
			return "WIN "+race_title.to_upper()+" FIRST"
	var key := str(marker_source.get("world_id"))+"::"+str(contact.get("id",""))+"_"+str(offer.get("id",""))
	if not bool(offer.get("repeatable",true)) and int(economy.get("completed_driving_contracts").get(key,0)) > 0:
		return "CONTRACT COMPLETED"
	return Rules.availability_text(robbery_availability(offer)) if Rules.location_cooldown(offer)>0 else ""

func _dynamic_director() -> Node:
	return get_tree().get_first_node_in_group("dynamic_events") if is_inside_tree() else null

func dynamic_offer(contact:Dictionary,offer:Dictionary) -> Dictionary:
	var director:=_dynamic_director()
	if not is_instance_valid(director) or not is_instance_valid(police) or not is_instance_valid(economy) or not is_instance_valid(marker_source) or not police.has_signal("clean_escape"):return {}
	if not DynamicBonus.valid_world(str(marker_source.get("world_id"))):return {}
	if str(offer.get("kind",""))!="robbery" or not RobberySession.supports(offer) or not offer_lock_reason(contact,offer).is_empty():return {}
	var row:Dictionary=director.call("active_robbery_for_offer",str(contact.get("id","")),str(offer.get("id","")))
	if row.is_empty():return {}
	var site:=str(row.get("site_id",""))
	if not Rules.robbery_target_ids(offer).has(site) or _find_robbery_target(site).is_empty():return {}
	var pinned:=Rules.with_robbery_target(offer,site)
	if pinned.is_empty() or not bool(robbery_availability(pinned).get("available",false)):return {}
	return row

func dynamic_offer_notice(contact:Dictionary,offer:Dictionary) -> String:
	var row:=dynamic_offer(contact,offer)
	if row.is_empty():return ""
	var seconds:=ceili(float(row.get("remaining_ms",0))/1000.0)
	return "%s / %d:%02d LEFT / +50%% CASH / DRIVER XP / CAR XP / REP / BETTER PART ODDS / HEAT %d/5"%[str(row.get("name","LIVE EVENT")),seconds/60,seconds%60,DynamicBonus.heat(Rules.configured_wanted("robbery",offer))]

func _dynamic_unavailable() -> Dictionary:
	return {"result":"dynamic_unavailable","message":"LIVE EVENT UNAVAILABLE / REFRESH AND CHOOSE AGAIN"}

func _effective_heat(kind:String,offer:Dictionary) -> int:
	var base:=Rules.configured_wanted(kind,offer)
	return DynamicBonus.heat(base) if not dynamic_claim_id.is_empty() and kind=="robbery" else base

func _on_dynamic_clean_escape(heat:int) -> void:
	if not dynamic_claim_id.is_empty() and _dynamic_pursuit_started and heat>0:_dynamic_clean_escape=true

func _end_dynamic(success:bool) -> void:
	if dynamic_claim_id.is_empty():return
	if is_instance_valid(police) and police.is_connected("clean_escape",_on_dynamic_clean_escape):police.disconnect("clean_escape",_on_dynamic_clean_escape)
	_dynamic_pursuit_started=false
	_dynamic_clean_escape=false
	var director:=_dynamic_director()
	if is_instance_valid(director):director.call("complete" if success else "cancel",dynamic_claim_id)
	dynamic_claim_id=""

func _prepare_offer(contact: Dictionary, selected: Dictionary, risk: String, use_hired_crew: bool, dynamic_token:String) -> Dictionary:
	if not is_instance_valid(marker_source) or str(contact.get("type","")) != "contract_contact":
		return {"result":"invalid"}
	if not bool(marker_source.call("_enabled",contact)):
		return {"result":"locked","message":"This contact is unavailable"}
	var offered: bool = false
	for option in contact.get("properties",{}).get("offers",[]):
		if option is Dictionary and option == selected:
			offered = true
			break
	if not offered:
		return {"result":"invalid","message":"This contact does not offer that job"}
	var map_entries: Dictionary = {}
	for marker in marker_source.get("markers"):
		map_entries[str(marker.get("id",""))] = marker
	if not Rules.valid_offer(selected,contact,map_entries):
		return {"result":"invalid","message":"The contract needs valid targets and configured rewards"}
	var lock := offer_lock_reason(contact,selected)
	if not lock.is_empty():
		return {"result":"locked","message":lock}
	var props := {
		"contract_kind":str(selected.get("kind","courier")),
		"destination_marker_id":str(selected.get("destination_marker_id","")),
		"radius_m":clampf(float(contact.get("properties",{}).get("radius_m",12.0)),4.0,50.0),
		"road_layer":ObjectiveLayer.marker_layer(contact)
	}
	for field in ["interaction_shape","interaction_points"]:
		if contact.get("properties",{}).has(field):props[field]=contact.properties[field]
	if str(selected.get("kind","")) == "robbery":
		var ids:=Rules.robbery_target_ids(selected)
		props["robbery_marker_id"]=ids[0]
		if ids.size()>1:props["robbery_marker_ids"]=ids
	var source := {"id":str(contact.get("id",""))+"_"+str(selected.get("id","")),
		"name":str(selected.get("title","Driving job")),
		"type":"contract","x":float(contact.get("x",0)),
		"y":float(contact.get("y",0)),"properties":props}
	var chosen := selected.duplicate(true)
	if not Rules.robbery_profile(selected).is_empty():
		chosen = Rules.with_robbery_risk(selected,risk)
		if chosen.is_empty():
			return {"result":"invalid","message":"Invalid robbery risk selection"}
	elif risk != "standard":
		return {"result":"invalid","message":"This contract does not support risk selection"}
	var capacity_lock := vehicle_requirement(chosen)
	if not capacity_lock.is_empty():
		return {"result":"vehicle_capacity","message":capacity_lock}
	var dynamic_row:Dictionary={}
	if not dynamic_token.is_empty():
		dynamic_row=dynamic_offer(contact,chosen)
		if str(dynamic_row.get("id",""))!=dynamic_token:return _dynamic_unavailable()
		# Pin the actual displayed target, never substitute a random alternative.
		source.properties.erase("robbery_marker_ids")
		source.properties["robbery_marker_id"]=str(dynamic_row.site_id)
	var ids: Array = economy.call("crew_for_offer",chosen) if use_hired_crew and not Rules.robbery_profile(chosen).is_empty() else []
	return {"result":"ready","source":source,"offer":chosen,"crew":ids,"dynamic":dynamic_row}

func try_start_offer(contact:Dictionary,selected:Dictionary,risk:String="standard",use_hired_crew:bool=false,dynamic_token:String="")->Dictionary:
	var prepared:=_prepare_offer(contact,selected,risk,use_hired_crew,dynamic_token)
	if prepared.result!="ready":return prepared
	return try_start(prepared.source,prepared.offer,prepared.crew,prepared.dynamic)

## No claim, reservation, route change or random draw is made when the
## contact board checks eligibility. Actual acceptance revalidates it.
func offer_start_reason(contact:Dictionary,selected:Dictionary,risk:String="standard",use_hired_crew:bool=false,dynamic_token:String="")->String:
	var prepared:=_prepare_offer(contact,selected,risk,use_hired_crew,dynamic_token)
	if prepared.result!="ready":
		return str(prepared.get("message","CONTRACT UNAVAILABLE"))
	var plan:=_plan_start(prepared.source,prepared.offer,prepared.crew,false)
	return "" if plan.result=="ready" else str(plan.get("message","CONTRACT UNAVAILABLE"))

## Career navigation uses the real active contact, not a fabricated waypoint.
func career_contact() -> Dictionary:
	if not is_instance_valid(marker_source):
		return {}
	var map_markers:Variant=marker_source.get("markers")
	if not map_markers is Array:return {}
	for item in map_markers:
		if str(item.get("id","")) == "marker-campaign-robbery-contact" and str(item.get("type","")) == "contract_contact" and bool(marker_source.call("_enabled",item)):
			return item.duplicate(true)
	# Crown's actual Market Dispatch replaces neither the stock contact nor
	# any career rules. Only direct players to the authored local fixer when
	# it actually exists, is enabled, and has a valid linked robbery offer.
	var indexed:Dictionary={}
	for item in map_markers:
		if item is Dictionary:indexed[str(item.get("id",""))]=item
	var candidates:Array=map_markers.duplicate()
	# Prefer Crown’s existing fixer, then look for a valid authored contact
	# on any other playable map (including the Testing Map’s Shady Guy).
	if indexed.has("marker-crown-market-contact"):
		candidates.erase(indexed["marker-crown-market-contact"]);candidates.push_front(indexed["marker-crown-market-contact"])
	for contact in candidates:
		if not contact is Dictionary or contact.get("type","")!="contract_contact" or not bool(marker_source.call("_enabled",contact)):continue
		for offer in contact.get("properties",{}).get("offers",[]):
			if not offer is Dictionary or offer.get("kind","")!="robbery" or not Rules.valid_offer(offer,contact,indexed) or not RobberySession.supports(offer):continue
			var drop:=_find_dropoff(str(offer.get("destination_marker_id","")))
			if drop.is_empty():continue
			for site in Rules.robbery_target_ids(offer):
				if not _find_robbery_target(site).is_empty():return contact.duplicate(true)
	return {}

func _waypoints() -> Node:
	if not is_instance_valid(map_hud):
		return null
	var candidate: Node = map_hud.get("waypoints")
	return candidate if is_instance_valid(candidate) else null

func _road_accessible(position_m: Vector2, layer: int=0) -> bool:
	return layer==0 or ObjectiveLayer.supported(world,position_m,layer)

func _plan_start(source:Dictionary,authored_offer:Dictionary,crew_ids:Array,choose_random:bool)->Dictionary:
	if not is_instance_valid(player) or not is_instance_valid(economy) or not is_instance_valid(police):
		return {"result":"unavailable","message":"CONTRACT SERVICES UNAVAILABLE"}
	if not active.is_empty():
		return {"result":"busy","message":"Finish or abandon your active driving contract"}
	for race in get_tree().get_nodes_in_group("streetbound_race"):
		if str(race.get("state")) in ["countdown","running"]:
			return {"result":"busy","message":"Finish the active race first"}
	if int(police.get("wanted_level")) > 0:
		return {"result":"wanted","message":"Lose police before accepting another job"}
	if player.linear_velocity.length() > Rules.MAX_ARRIVAL_SPEED_MPS:
		return {"result":"moving","message":"Stop your car before accepting the contract. Close the board to brake."}
	if not is_instance_valid(marker_source) or not bool(marker_source.call("_enabled", source)):
		return {"result":"locked","message":"This contract is currently unavailable"}
	var props: Dictionary = source.get("properties",{})
	var target: Dictionary = _find_dropoff(str(props.get("destination_marker_id","")))
	if not Rules.valid_link(source, target):
		return {"result":"unlinked","message":"Place and link a valid dropoff marker within 15 km"}
	var source_pos := Vector2(float(source.x),float(source.y))
	if not ObjectiveLayer.matches(player,ObjectiveLayer.marker_layer(source)) or not MarkerAreas.contains_interaction(source,player.global_position/PPM,clampf(float(props.get("radius_m",12.0)),4.0,50.0)):
		return {"result":"out_of_range","message":"Stop inside the contact interaction area on the correct road level."}
	var kind := str(props.get("contract_kind","courier"))
	if not Rules.valid_robbery_profile(kind,authored_offer):
		return {"result":"invalid","message":"Invalid robbery profile or risk"}
	if not Rules.robbery_profile(authored_offer).is_empty() and int(economy.get("underground_reputation")) < Rules.required_rep(authored_offer):
		return {"result":"locked","message":"Insufficient underground reputation"}
	if not crew_ids.is_empty() and (kind!="robbery" or (economy.call("quote_crew",authored_offer,crew_ids) as Dictionary).is_empty()):
		return {"result":"invalid_crew","message":"Selected crew is unavailable"}
	var capacity_offer:=authored_offer.duplicate(true)
	if kind=="robbery":capacity_offer["kind"]="robbery"
	var capacity_lock := vehicle_requirement(capacity_offer)
	if not capacity_lock.is_empty():
		return {"result":"vehicle_capacity","message":capacity_lock}
	var robbery: Dictionary = {}
	if kind == "robbery":
		var target_ids:=Rules.robbery_target_ids(props)
		if target_ids.size()>1:
			var pool_guide:=_waypoints()
			var pool_planner: RefCounted=pool_guide.get("planner") if is_instance_valid(pool_guide) else null
			if pool_planner==null:return {"result":"navigation_unavailable","message":"NAVIGATION UNAVAILABLE"}
			if choose_random:target_ids.shuffle()
			for id in target_ids:
				var candidate:=_find_robbery_target(id)
				if candidate.is_empty():continue
				var point:=Vector2(float(candidate.x),float(candidate.y))
				var layer:=ObjectiveLayer.marker_layer(candidate)
				if not _road_accessible(point,layer):continue
				if not Rules.leg_available(pool_planner,player.global_position/PPM,point,Vector2.UP.rotated(player.rotation),player.road_layer,layer):continue
				if not Rules.leg_available(pool_planner,point,Vector2(float(target.x),float(target.y)),Vector2.UP,layer,ObjectiveLayer.marker_layer(target)):continue
				var chosen:=authored_offer.duplicate(true)
				chosen["kind"]="robbery";chosen.erase("robbery_marker_ids");chosen["robbery_marker_id"]=id
				if not bool(robbery_availability(chosen).get("available",false)):continue
				robbery=candidate
				break
		elif target_ids.size()==1:
			robbery=_find_robbery_target(target_ids[0])
		if not robbery.is_empty() and not Rules.robbery_target_ids(authored_offer).is_empty():
			authored_offer=Rules.with_robbery_target(authored_offer,str(robbery.id))
		if robbery.is_empty():
			return {"result":"unlinked","message":"No available connected robbery location. Check the target and drop-off links."}
		authored_offer=authored_offer.duplicate(true)
		authored_offer["kind"]="robbery"
		if not authored_offer.has("robbery_marker_id"):authored_offer["robbery_marker_id"]=str(robbery.id)
		if Rules.location_cooldown(authored_offer)>0:
			if str(robbery.get("id","")) != str(authored_offer.get("robbery_marker_id","")):
				return {"result":"invalid","message":"Robbery target mismatch"}
			var availability := robbery_availability(authored_offer)
			if not bool(availability.get("available",false)):
				return {"result":"unavailable","message":Rules.availability_text(availability)}
	var next_stop: Dictionary = robbery if kind == "robbery" else target
	var target_pos := Vector2(float(next_stop.x),float(next_stop.y))
	if not is_instance_valid(world):
		return {"result":"navigation_unavailable","message":"World navigation unavailable."}
	var extent:=Vector2(float(world.data.size[0]),float(world.data.size[1]))
	var bounds:=Rect2(Vector2.ZERO,extent)
	if not bounds.has_point(target_pos) or not bounds.has_point(Vector2(float(target.x),float(target.y))):
		return {"result":"unreachable","message":"Contract target or drop-off is outside the playable map."}
	if not _road_accessible(source_pos,ObjectiveLayer.marker_layer(source)) or not _road_accessible(target_pos,ObjectiveLayer.marker_layer(next_stop)) or \
			(kind=="robbery" and not _road_accessible(Vector2(float(target.x),float(target.y)),ObjectiveLayer.marker_layer(target))):
		return {"result":"offroad","message":"An elevated objective needs a supporting road"}
	var guide := _waypoints()
	if not is_instance_valid(guide):
		return {"result":"navigation_unavailable","message":"NAVIGATION UNAVAILABLE"}
	# A disconnected destination cannot be accepted as a completable job.
	var planner: RefCounted = guide.get("planner")
	if planner == null:
		return {"result":"navigation_unavailable","message":"NAVIGATION UNAVAILABLE"}
	if not Rules.leg_available(planner,player.global_position/PPM,target_pos,Vector2.UP.rotated(player.rotation),player.road_layer,ObjectiveLayer.marker_layer(next_stop)):
		return {"result":"unreachable","message":"No connected road route to that dropoff"}
	if not Rules.valid_kind(kind):
		return {"result":"invalid","message":"Invalid contract configuration."}
	if kind=="robbery":
		if not Rules.leg_available(planner,target_pos,Vector2(float(target.x),float(target.y)),Vector2.UP,ObjectiveLayer.marker_layer(robbery),ObjectiveLayer.marker_layer(target)):
			return {"result":"unreachable","message":"Robbery drop-off is disconnected from the target"}
	return {"result":"ready","target":target,"robbery":robbery,"offer":authored_offer,
		"kind":kind,"guide":guide,"next_stop":next_stop,"target_pos":target_pos}

func try_start(source:Dictionary,authored_offer:Dictionary={},crew_ids:Array=[],dynamic_row:Dictionary={})->Dictionary:
	var plan:=_plan_start(source,authored_offer,crew_ids,true)
	if plan.result!="ready":return plan
	var target:Dictionary=plan.target
	var robbery:Dictionary=plan.robbery
	authored_offer=plan.offer
	var kind:String=plan.kind
	var guide:Node=plan.guide
	var target_pos:Vector2=plan.target_pos
	var next_stop:Dictionary=plan.next_stop
	var heat:int=Rules.configured_wanted(kind,authored_offer)
	if not bool(guide.call("set_destination",target_pos,str(next_stop.get("name","Contract destination")),ObjectiveLayer.marker_layer(next_stop))):
		return {"result":"navigation_unavailable"}
	if heat > 0 and kind != "robbery" and not bool(police.call("start_pursuit",heat)):
		guide.call("clear_destination")
		return {"result":"police_unavailable","message":"Unable to begin getaway pursuit on this road"}
	if not dynamic_row.is_empty():
		var director:=_dynamic_director()
		var identity:=str(dynamic_row.get("id",""))
		var contact_id:=str(dynamic_row.get("contact_id",""))
		var offer_id:=str(dynamic_row.get("offer_id",""))
		var site_id:=str(dynamic_row.get("site_id",""))
		var key:=contact_id+"/"+offer_id+"/"+site_id
		if kind!="robbery" or str(source.get("id",""))!=contact_id+"_"+offer_id or str(authored_offer.get("id",""))!=offer_id or str(robbery.get("id",""))!=site_id or str(dynamic_row.get("target_id",""))!=key or not is_instance_valid(director) or not bool(director.call("claim",identity,"robbery",key)):
			guide.call("clear_destination")
			return _dynamic_unavailable()
		dynamic_claim_id=identity
		_dynamic_pursuit_started=false;_dynamic_clean_escape=false
		if not police.is_connected("clean_escape",_on_dynamic_clean_escape):police.connect("clean_escape",_on_dynamic_clean_escape)
	if kind=="robbery" and Rules.location_cooldown(authored_offer)>0:
		var reservation: String = economy.call("reserve_robbery_location",str(marker_source.get("world_id")),authored_offer,-1,_rotation_clock())
		if reservation != "ready":
			_end_dynamic(false)
			guide.call("clear_destination")
			return {"result":reservation,"message":"LOCATION UNAVAILABLE / "+reservation.to_upper().replace("_"," ")}
	_run_sequence += 1
	run_token = "job-%d-%d-%d" % [
		int(Time.get_unix_time_from_system()), Time.get_ticks_usec(), _run_sequence]
	active = source.duplicate(true)
	destination = target.duplicate(true)
	robbery_target = robbery.duplicate(true)
	offer_settings = authored_offer.duplicate(true)
	# Legacy direct markers lack an offer kind; preserve their reward fields.
	if kind=="robbery":offer_settings["kind"]="robbery"
	mission_crew = crew_ids.duplicate()
	stage = "robbery" if kind == "robbery" else "delivery"
	loot_fraction=1.0
	robbery_progress = 0.0
	early_finish_requested = false
	started_car_id = str(economy.active_id)
	remaining_seconds = Rules.configured_time(kind,authored_offer)*float(_crew_quote(authored_offer).get("time_factor",1.0))
	initial_seconds = remaining_seconds
	notice = ("LIVE EVENT / " if not dynamic_claim_id.is_empty() else "")+"DRIVE TO " + str(next_stop.get("name","DESTINATION")).to_upper()
	notice_seconds = 4.0
	return {"result":"started","kind":kind,"destination":str(target.get("name","Destination")),"dynamic":not dynamic_claim_id.is_empty()}

func _clear_route() -> void:
	var guide := _waypoints()
	if not is_instance_valid(guide) or destination.is_empty():
		return
	if bool(guide.get("active")) and str(guide.get("destination_name")) in [
			str(destination.get("name","Contract destination")),
			str(robbery_target.get("name","Robbery target"))]:
		guide.call("clear_destination")

func _end(message: String) -> void:
	_end_dynamic(false)
	if is_instance_valid(robbery_popup):
		robbery_popup.call("cancel")
		robbery_popup=null
	loot_fraction=1.0
	if is_instance_valid(player):
		player.clear_mission_payload()
	_clear_route()
	active.clear()
	destination.clear()
	robbery_target.clear()
	offer_settings.clear()
	mission_crew.clear()
	stage = "delivery"
	robbery_progress = 0.0
	early_finish_requested = false
	remaining_seconds = 0.0
	initial_seconds = 0.0
	started_car_id = ""
	run_token = ""
	notice = message
	notice_seconds = 5.0

func _on_vehicle_reset() -> void:
	if not active.is_empty():
		_end("CONTRACT FAILED / VEHICLE RESET")

func _on_police_busted(_reason: String) -> void:
	if not active.is_empty():
		_end("CONTRACT FAILED / BUSTED")

func abandon() -> void:
	if not active.is_empty():
		_end("CONTRACT ABANDONED")

func _exit_tree() -> void:
	_end_dynamic(false)
	if is_instance_valid(robbery_popup):robbery_popup.call("cancel")
	if is_instance_valid(player) and not active.is_empty():
		player.clear_mission_payload()

func _request_early_finish() -> void:
	if not active.is_empty() and stage == "robbery":
		early_finish_requested = true

func _complete() -> void:
	if active.is_empty() or destination.is_empty() or stage != "delivery":
		return
	if not dynamic_claim_id.is_empty() and (not _dynamic_clean_escape or not is_instance_valid(police) or int(police.get("wanted_level"))>0 or float(police.get("bust_timer"))>0.0):
		return
	var kind := str(active.get("properties",{}).get("contract_kind","courier"))
	var event_key := str(marker_source.get("world_id")) + "::" + str(active.get("id",""))
	var payout: Dictionary = economy.call("record_driving_contract",run_token, event_key, kind, offer_settings,mission_crew,1,loot_fraction,not dynamic_claim_id.is_empty())
	if str(payout.get("result","")) == "completed":
		var was_dynamic:=not dynamic_claim_id.is_empty()
		_end_dynamic(true)
		var result_text := ("LIVE EVENT / " if was_dynamic else "")+"JOB COMPLETE / +%s / +%d DRIVER XP / +%d STREET REP" % [
			economy.dollars(int(payout.get("cash",0))), int(payout.get("player_xp",0)),
			int(payout.get("underground_rep",0))]
		if int(payout.get("crew_count",0))>0:
			result_text += "\nCREW CUT %s / +%d XP EACH" % [economy.dollars(int(payout.crew_cut)),int(payout.crew_xp)]
		var promotion := str(payout.get("rank_up",""))
		if not promotion.is_empty():
			result_text += "\n"+promotion
		_end(result_text)
	else:
		_end("JOB NOT PAID / " + str(payout.get("result","save_failed")))

func _open_robbery() -> void:
	if is_instance_valid(robbery_popup):return
	var popup: CanvasLayer=RobberyPopup.new()
	robbery_popup=popup
	add_child(popup)
	popup.connect("finished",Callable(self,"_finish_robbery"))
	var crew_factor:=float(_crew_quote(offer_settings).get("hold_factor",1.0))
	if not bool(popup.call("start",offer_settings,_robbery_cash(offer_settings),hash(run_token),crew_factor,str(robbery_target.get("name","Robbery")),true,available_collection_kg())):
		_end("ROBBERY FAILED / MINIGAME UNAVAILABLE")
		return
	stage="minigame"

func _finish_robbery(fraction: float, elapsed: float) -> void:
	var collected_kg:int=robbery_popup.session.used() if is_instance_valid(robbery_popup) else 0
	robbery_popup=null
	if active.is_empty() or stage!="minigame":return
	remaining_seconds-=maxf(0.0,elapsed)
	if remaining_seconds<=0.0:
		_end("CONTRACT FAILED / TIME EXPIRED")
		return
	if fraction<=0.0 or collected_kg<=0:
		_end("ROBBERY FAILED / NO LOOT")
		return
	loot_fraction=clampf(fraction,0.0,1.0)
	_begin_robbery_delivery(collected_kg)

func _begin_robbery_delivery(collected_kg:int=-1) -> void:
	var payload:=Rules.robbery_payload(offer_settings)
	var cargo:float=float(payload.y) if collected_kg<0 else player.mission_cargo_kg+float(collected_kg)
	if (payload!=Vector2i.ZERO or collected_kg>=0) and not player.load_mission_payload(payload.x,cargo):
		_end("ROBBERY FAILED / VEHICLE CAPACITY")
		return
	var next_heat:=_effective_heat("robbery",offer_settings)
	if next_heat>0 and not bool(police.call("start_pursuit",next_heat)):
		_end("ROBBERY FAILED / NO POLICE ROUTE")
		return
	if not dynamic_claim_id.is_empty():_dynamic_pursuit_started=true
	stage="delivery"
	var guide:=_waypoints()
	if is_instance_valid(guide):
		guide.call("set_destination",Vector2(float(destination.x),float(destination.y)),
			str(destination.get("name","Getaway dropoff")),ObjectiveLayer.marker_layer(destination))
	notice="LOOT %s / EVADE POLICE"%economy.dollars(floori(float(_robbery_cash(offer_settings))*loot_fraction))
	notice_seconds=4.0

func _physics_process(dt: float) -> void:
	if active.is_empty() or not is_instance_valid(player):
		return
	if dt <= 0.0:
		return
	if str(economy.active_id) != started_car_id:
		_end("CONTRACT FAILED / VEHICLE CHANGED")
		return
	if player.damage_drive_fraction <= 0.0 or player.fuel_drive_fraction <= 0.0:
		_end("CONTRACT FAILED / VEHICLE DISABLED")
		return
	if is_instance_valid(marker_source):
		for race in marker_source.get("races"):
			if is_instance_valid(race) and str(race.get("state")) in ["countdown","running"]:
				_end("CONTRACT FAILED / RACE STARTED")
				return
	remaining_seconds -= dt
	if remaining_seconds <= 0.0:
		_end("CONTRACT FAILED / TIME EXPIRED")
		return
	if is_instance_valid(police) and float(police.get("bust_timer")) > 0.0:
		_end("CONTRACT FAILED / BUSTED")
		return
	if stage=="delivery" and not dynamic_claim_id.is_empty() and _dynamic_pursuit_started and (not is_instance_valid(police) or (int(police.get("wanted_level"))==0 and not _dynamic_clean_escape)):
		_end("LIVE EVENT FAILED / NO CONFIRMED POLICE ESCAPE")
		return
	if stage == "robbery":
		if ObjectiveLayer.matches(player,ObjectiveLayer.marker_layer(robbery_target)) and MarkerAreas.contains_interaction(robbery_target,player.global_position/PPM,Rules.configured_arrival_radius(offer_settings)) and Rules.arrived(0.0,player.linear_velocity.length()):
			if RobberySession.supports(offer_settings):
				_open_robbery()
				return
			robbery_progress += dt
		else:
			robbery_progress = 0.0
		if early_finish_requested:
			early_finish_requested = false
			var lower := _completed_lower(offer_settings,robbery_progress)
			if not lower.is_empty():
				offer_settings = Rules.with_robbery_risk(offer_settings,lower)
		if robbery_progress >= _robbery_hold(offer_settings):
			_begin_robbery_delivery()
		return
	if not ObjectiveLayer.matches(player,ObjectiveLayer.marker_layer(destination)) or not MarkerAreas.contains_interaction(destination,player.global_position/PPM,Rules.configured_arrival_radius(offer_settings)) or not Rules.arrived(0.0,player.linear_velocity.length()):
		return
	var kind := str(active.get("properties",{}).get("contract_kind","courier"))
	if int(police.get("wanted_level")) > 0:
		notice = "EVADE POLICE BEFORE DROP-OFF"
		notice_seconds = 1.5
		return
	_complete()

func _process(dt: float) -> void:
	if not is_instance_valid(readout):
		return
	notice_seconds = maxf(0.0, notice_seconds - dt)
	abandon_button.visible = not active.is_empty()
	var show_robbery := not active.is_empty() and stage == "robbery"
	robbery_meter.visible = show_robbery
	robbery_status.visible = show_robbery
	early_finish_button.visible = false
	if show_robbery and RobberySession.supports(offer_settings):
		robbery_meter.visible=false
		robbery_status.text="STOP AT TARGET TO START INTERACTIVE ROBBERY"
	elif show_robbery:
		var required := _robbery_hold(offer_settings)
		robbery_meter.value = clampf(robbery_progress / required * 100.0,0.0,100.0)
		robbery_status.text = "CREW PROGRESS / %.1fs of %.0fs" % [robbery_progress,required]
		if not Rules.robbery_profile(offer_settings).is_empty():
			robbery_status.text = "%s / %s / HEAT %d / %.1fs of %.0fs" % [
				Rules.robbery_risk(offer_settings).to_upper(),economy.dollars(_robbery_cash(offer_settings)),
				Rules.configured_wanted("robbery",offer_settings),robbery_progress,required]
			var lower := _completed_lower(offer_settings,robbery_progress)
			if not lower.is_empty():
				var lower_offer := Rules.with_robbery_risk(offer_settings,lower)
				early_finish_button.text = "FINISH %s / %s / HEAT %d" % [
					lower.to_upper(),economy.dollars(_robbery_cash(lower_offer)),
					Rules.configured_wanted("robbery",lower_offer)]
				early_finish_button.visible = true
	contract_panel.visible = not active.is_empty() or notice_seconds>0.0
	deadline_bar.visible = not active.is_empty()
	if active.is_empty():
		contract_title.text = "CONTRACT RESULT"
		readout.text = notice if notice_seconds>0.0 else ""
		return
	contract_title.text = ("LIVE EVENT / " if not dynamic_claim_id.is_empty() else "")+str(active.get("name","DRIVING CONTRACT")).to_upper()
	deadline_bar.value = clampf(remaining_seconds/maxf(1.0,initial_seconds)*100.0,0.0,100.0)
	var kind := str(active.get("properties",{}).get("contract_kind","courier"))
	var dist_m := player.global_position.distance_to(
		Vector2(float(destination.x),float(destination.y)) * PPM) / PPM
	var objective := ("STOP TO BEGIN ROBBERY" if RobberySession.supports(offer_settings) else "WAIT FOR CREW %ds" % maxi(0,ceili(_robbery_hold(offer_settings)-robbery_progress))) if stage=="robbery" else \
		("EVADE POLICE & DELIVER" if _effective_heat(kind,offer_settings) > 0 else "DELIVER")
	if stage=="robbery":
		dist_m = player.global_position.distance_to(
			Vector2(float(robbery_target.x),float(robbery_target.y)) * PPM) / PPM
	var distance := "%.1f MI" % (dist_m/1609.344) if dist_m>=160.9344 else "%d FT" % roundi(dist_m*3.28084)
	readout.text = "%s\n%s  /  %s LEFT" % [objective,distance,Rules.timer_text(ceili(remaining_seconds))]
	if stage=="delivery" and kind=="robbery" and RobberySession.supports(offer_settings):
		readout.text += "\nUNSECURED LOOT %s / %d%%"%[economy.dollars(floori(float(_robbery_cash(offer_settings))*loot_fraction)),roundi(loot_fraction*100.0)]
	if stage == "delivery" and player.mission_payload_mass_kg() > 0.0:
		readout.text += "\nCREW %d / CARGO %.0f KG / +%.0f KG LOAD" % [player.mission_passengers,player.mission_cargo_kg,player.mission_payload_mass_kg()]
	if notice_seconds > 0.0:
		readout.text += " / " + notice
