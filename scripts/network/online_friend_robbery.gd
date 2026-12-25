extends Node2D
## Host-authoritative opt-in cooperative driving contract. One getaway driver
## (host) and 1-3 support drivers; existing shared police has one target.
const Rules = preload("res://scripts/world/driving_contract_rules.gd")
const ObjectiveLayer = preload("res://scripts/world/objective_road_layer.gd")
const RobberyPopup = preload("res://scripts/robbery/robbery_popup.gd")
const RobberySession = preload("res://scripts/robbery/robbery_session.gd")
const PPM := 20.0
const RALLY_RADIUS_M := 28.0
const READY_RADIUS_M := 24.0
var network: Node2D
var session: Node
var economy: VehicleOwnership
var marker_source: Node2D
var contact: Dictionary = {}
var offers: Dictionary = {}
var offer_contacts: Dictionary={}
var picker_contact_id: String=""
var selected_target_id: String=""
var locations: Dictionary = {}
var participants: Dictionary = {}
var state := "idle"
var job_id := 0
var dynamic_offer_id := ""
var dynamic_run_id := ""
var dynamic_target_key := ""
var dynamic_clean_escape := false
const DynamicBonus = preload("res://scripts/world/dynamic_event_bonus.gd")
var tier := ""
var risk := "standard"
var seconds_left := 0.0
var progress := 0.0
var loot_fraction := 0.0
var collection_capacity_kg:=0
var collected_kg:=0
var robbery_popup: CanvasLayer
var local_input_locked:=false
var collector_id:=0
var opened_job_id:=0
var authority_game: RefCounted
var action_count:=0 # Last consecutive action accepted by the host.
var local_action_sequence:=0
var _finish_wait_until_ms:=0
var _authority_clock_ms:=0
var _action_clock_ms:=0
var _action_tokens:=0.0
var _rate_rejections:=0
var _qa_rotation_seconds: int = -1
const MAX_ACTIONS:=1024
# Deliberately accommodates normal fast input and a delayed reliable burst.
# Malformed, duplicate, and unauthorized packets never advance a puzzle.
const ACTION_BURST:=64.0
const ACTION_RATE:=32.0
var prior_external_input:=false
var message := ""
var consent_id := 0
var police_started := false
var escaped := false
var clock := 0.0
var _last_routed_stage := ""
var result_until_ms := 0
var panel: PanelContainer
var status: Label
var tier_picker: OptionButton
var risk_picker: OptionButton
var host_button: Button
var join_button: Button
var cancel_button: Button
var _reset_callbacks: Dictionary = {}

func _ready() -> void:
	network = get_parent() as Node2D
	session = get_node_or_null("/root/OnlineSession")
	economy = network.get_parent().get("vehicle_ownership") as VehicleOwnership
	marker_source = network.get_parent().get("authored_map_markers") as Node2D
	if session==null or not session.active or not is_instance_valid(economy) or not is_instance_valid(marker_source):
		return
	for marker in marker_source.get("markers"):
		locations[str(marker.id)] = marker
	for marker in locations.values():
		if str(marker.get("type",""))!="contract_contact":continue
		for offer in marker.get("properties",{}).get("offers",[]):
			if str(offer.get("kind",""))!="robbery" or not Rules.valid_offer(offer,marker,locations):continue
			var key:=str(marker.id)+"/"+str(offer.id)
			offers[key]=offer
			offer_contacts[key]=marker
	if offers.is_empty():return
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var hud_style = preload("res://scripts/ui/driving_hud.gd")
	panel = hud_style.status_card(layer,Color("#63d6da"))
	panel.name = "CoopRobberyPanel"
	panel.position = Vector2(20,350)
	panel.custom_minimum_size.x = 440
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation",4)
	panel.add_child(body)
	status = hud_style.status_text(body,"",13,Color("#eaf2e8"))
	status.custom_minimum_size = Vector2(420,52)
	var row := HBoxContainer.new()
	body.add_child(row)
	tier_picker = OptionButton.new()
	row.add_child(tier_picker)
	risk_picker = OptionButton.new()
	for key in Rules.ROBBERY_RISKS:
		risk_picker.add_item(str(key).capitalize())
	risk_picker.select(1)
	row.add_child(risk_picker)
	var actions := HBoxContainer.new()
	body.add_child(actions)
	host_button = _button(actions,"OFFER CO-OP",_host_action)
	join_button = _button(actions,"JOIN / READY",_join_action)
	cancel_button = _button(actions,"CANCEL",_cancel_action)
	session.peer_connection_suspended.connect(_peer_lost)
	session.peer_id_rebound.connect(_peer_rebound)
	session.session_closed.connect(_session_closed)
	if session.hosting and is_instance_valid(network.get("shared_police")):
		network.shared_police.escaped.connect(_police_escaped)
		network.shared_police.clean_escape.connect(_dynamic_escaped)
		network.shared_police.busted.connect(_police_busted)
	_refresh()

func _button(parent: Control, label: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func busy() -> bool:
	return state in ["lobby","pickup","minigame","handoff","delivery"]

func _car(id: int) -> VehicleController2D:
	return network.get("local_vehicle") as VehicleController2D if id==int(session.own_id()) else network.get("peer_cars").get(id) as VehicleController2D

func _connected(id: int) -> bool:
	return session.players.has(id) and (id==1 or (session.world_ready_peers.has(id) and not session.disconnected_since.has(id))) and is_instance_valid(_car(id))

func _near(car: VehicleController2D, marker: Dictionary, radius: float) -> bool:
	return is_instance_valid(car) and not car.garage_ghost and not marker.is_empty() and ObjectiveLayer.matches(car,ObjectiveLayer.marker_layer(marker)) and Rules.arrived(car.global_position.distance_to(Vector2(float(marker.x),float(marker.y))*PPM)/PPM,car.linear_velocity.length(),radius)

func _world_id() -> String:
	return str(marker_source.get("world_id"))

func _offer() -> Dictionary:
	var original: Dictionary=offers.get(tier,{})
	if original.is_empty():return {}
	var result:=original.duplicate(true) if Rules.robbery_profile(original).is_empty() else Rules.with_robbery_risk(original,risk)
	return Rules.with_robbery_target(result,selected_target_id) if not selected_target_id.is_empty() else result

func _nearby_contact(car: VehicleController2D) -> Dictionary:
	var best: Dictionary={}
	var distance:=INF
	for marker in offer_contacts.values():
		if not bool(marker_source.call("_enabled",marker)) or not _near(car,marker,READY_RADIUS_M):continue
		var d:=car.global_position.distance_squared_to(Vector2(float(marker.x),float(marker.y))*PPM)
		if d<distance:
			best=marker
			distance=d
	return best

func _refresh_picker() -> void:
	var keys:Array[String]=[]
	var car:=_car(1)
	for key in offers:
		var nearby:Dictionary=offer_contacts[key]
		if bool(marker_source.call("_enabled",nearby)) and _near(car,nearby,READY_RADIUS_M):
			keys.append(str(key))
	keys.sort()
	var signature:="|".join(keys)
	if signature==picker_contact_id:return
	picker_contact_id=signature
	var prior:=str(tier_picker.get_selected_metadata()) if tier_picker.selected>=0 else ""
	tier_picker.clear()
	var index:=0
	for key in keys:
		var label:="%s / %s"%[str(offer_contacts[key].name),str(offers[key].title)]
		var duplicates:=keys.filter(func(other:String)->bool:return str(offer_contacts[other].name)==str(offer_contacts[key].name) and str(offers[other].title)==str(offers[key].title))
		if duplicates.size()>1:label+=" / "+key
		tier_picker.add_item(label)
		tier_picker.set_item_metadata(tier_picker.item_count-1,key)
		if key==prior:index=tier_picker.item_count-1
	if tier_picker.item_count>0:tier_picker.select(index)

func _marker(id: String) -> Dictionary:
	return locations.get(id,{})

func _race_busy() -> bool:
	var race: Node = network.get("friend_race")
	return is_instance_valid(race) and str(race.get("state")) in ["lobby","countdown","running"]

func _police_clear() -> bool:
	var police: Node = network.get("shared_police")
	return is_instance_valid(police) and int(police.get("wanted_level"))==0 and float(police.get("bust_timer"))<=0.0

func _car_id(id: int) -> String:
	return str(session.players.get(id,{}).get("car_id",""))

func _eligible(offer: Dictionary) -> bool:
	if offer.is_empty() or not economy.owns(economy.active_id) or economy.underground_reputation<Rules.required_rep(offer) or economy.player_level()<int(offer.get("required_player_level",1)):return false
	var prerequisite:=str(offer.get("required_race_id",""))
	if not prerequisite.is_empty() and economy.completed_event_count(_world_id()+"::"+prerequisite)<=0:return false
	return bool(offer.get("repeatable",true)) or int(economy.completed_driving_contracts.get(_world_id()+"::"+str(contact.get("id",""))+"_"+str(offer.get("id","")),0))==0

func _free_cargo(id:int)->int:
	var car:=_car(id)
	if not is_instance_valid(car) or car.config==null:return 0
	return RobberySession.free_capacity_kg(car.config.cargo_capacity_kg,car.mission_cargo_kg)

func _host_vehicle_can_collect(offer:Dictionary)->bool:
	var car:=_car(1)
	return is_instance_valid(car) and car.config!=null and Rules.capacity_reason(offer,car.config.seating_capacity,car.config.cargo_capacity_kg,car.mission_cargo_kg).is_empty()

func _collection_limit(driver:int)->int:
	# A guest can only collect what fits their verified car AND the
	# host's verified getaway vehicle, where delivery physically occurs.
	return mini(_free_cargo(driver),_free_cargo(1))

## Debug-only isolated test fixture clock. Cooldown and pursuit still use
## real time; ordinary shipped multiplayer uses the current wall clock.
func set_test_rotation_clock(seconds: int) -> bool:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if not OS.has_feature("debug") or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or not session.hosting or busy() or seconds<0:return false
	_qa_rotation_seconds=seconds
	return true

func _host_action() -> void:
	if not session.hosting:
		return
	if state=="lobby":
		_start()
		return
	if busy() or _race_busy() or not _police_clear():return
	_refresh_picker()
	if tier_picker.selected<0:return
	tier=str(tier_picker.get_selected_metadata())
	contact=offer_contacts.get(tier,{})
	if not _near(_car(1),contact,READY_RADIUS_M):return
	selected_target_id=""
	dynamic_offer_id=""
	dynamic_run_id=""
	dynamic_target_key=""
	dynamic_clean_escape=false
	# The current host event chooses exactly one authored location; ordinary
	# offers retain their normal randomized selection.
	for site in Rules.robbery_target_ids(offers.get(tier,{})):
		var key:=tier+"/"+str(site)
		var active:Dictionary=network.dynamic_active("robbery",key)
		if not active.is_empty():
			dynamic_offer_id=str(active.id)
			dynamic_target_key=key
			selected_target_id=str(site)
			break
	risk="standard" if Rules.robbery_profile(offers.get(tier,{})).is_empty() else Rules.ROBBERY_RISKS[risk_picker.selected]
	if not dynamic_offer_id.is_empty():risk="standard"
	var offer := _offer()
	if not _eligible(offer):
		message = "REPUTATION REQUIREMENT NOT MET"
		return
	var available:=false
	for id in Rules.robbery_target_ids(offer):
		if not _marker(id).is_empty() and bool(marker_source.call("_enabled",_marker(id))) and bool(economy.robbery_availability(_world_id(),Rules.with_robbery_target(offer,id),-1,_qa_rotation_seconds).available):
			available=true
			break
	if not available:
		message="NO AVAILABLE ROBBERY LOCATIONS"
		return
	if not _host_vehicle_can_collect(offer):
		message = "HOST VEHICLE CAPACITY INSUFFICIENT"
		return
	job_id += 1
	result_until_ms = 0
	consent_id = job_id
	participants = {1:{"car_id":economy.active_id}}
	state = "lobby"
	seconds_left = 90.0
	progress = 0.0
	loot_fraction = 0.0
	collection_capacity_kg=0
	collected_kg=0
	collector_id=0
	authority_game=null
	_last_routed_stage = ""
	message = "Friends must park nearby and explicitly join."
	if not dynamic_offer_id.is_empty():message+=" LIMITED EVENT / "+DynamicBonus.summary()+" / Host must escape."
	_publish()

func _join_action() -> void:
	if session.hosting or state!="lobby" or session.reconnecting:
		return
	var me := int(session.own_id())
	var joining := not participants.has(me)
	if joining and (not _eligible(_offer()) or not _near(_car(me),contact,READY_RADIUS_M)):
		message = "PARK AT FIXER / REPUTATION REQUIRED"
		return
	consent_id = job_id if joining else 0
	_request_join.rpc_id(1,job_id,joining,economy.underground_reputation)

@rpc("any_peer","reliable")
func _request_join(requested: int, joining: bool, reported_rep: int) -> void:
	if not session.hosting:
		return
	_host_join(multiplayer.get_remote_sender_id(),requested,joining,reported_rep)

func _host_join(id: int, requested: int, joining: bool, reported_rep: int) -> void:
	if id<=1 or state!="lobby" or requested!=job_id or not _connected(id):
		return
	if joining:
		if participants.size()>=4 or reported_rep<Rules.required_rep(_offer()) or reported_rep>100000 or not _near(_car(id),contact,READY_RADIUS_M) or _car_id(id).is_empty():
			return
		participants[id] = {"car_id":_car_id(id)}
	else:
		participants.erase(id)
	_publish()

func _all_near(marker: Dictionary, radius: float) -> bool:
	for id in participants:
		if not _connected(int(id)) or not _near(_car(int(id)),marker,radius):
			return false
	return participants.size()>=2

func _start() -> void:
	if not session.hosting or state!="lobby" or participants.size()<2 or _race_busy() or not _police_clear() or not _all_near(contact,READY_RADIUS_M):
		message = "ALL PARTICIPANTS MUST BE PARKED AT FIXER"
		return
	var offer := _offer()
	if not _eligible(offer) or not _host_vehicle_can_collect(offer):
		message = "HOST REPUTATION OR CAPACITY REQUIREMENT"
		return
	for id in participants:
		if str(participants[id].car_id)!=_car_id(int(id)):
			message = "VEHICLE CHANGED / REJOIN LOBBY"
			return
	var dropoff:=_marker(str(offer.destination_marker_id))
	var hud: Node=marker_source.get("map_hud")
	var guide: Node=hud.get("waypoints") if is_instance_valid(hud) else null
	var planner: RefCounted=guide.get("planner") if is_instance_valid(guide) else null
	if dropoff.is_empty() or planner==null or not bool(marker_source.call("_enabled",dropoff)):
		message="ROUTE UNAVAILABLE"
		return
	var ids:=Rules.robbery_target_ids(offer)
	if not dynamic_offer_id.is_empty():
		if str(network.dynamic_active("robbery",dynamic_target_key).get("id",""))!=dynamic_offer_id:
			_finish(false,"LIMITED EVENT EXPIRED")
			return
		ids.clear()
		ids.append(selected_target_id)
	else:
		ids.shuffle()
	var selected: Dictionary={}
	for id in ids:
		var target:=_marker(id)
		if target.is_empty() or not bool(marker_source.call("_enabled",target)):continue
		var candidate:=Rules.with_robbery_target(offer,id)
		if not bool(economy.robbery_availability(_world_id(),candidate,-1,_qa_rotation_seconds).available):continue
		var a:=Vector2(float(target.x),float(target.y))
		var b:=Vector2(float(dropoff.x),float(dropoff.y))
		var target_layer:=ObjectiveLayer.marker_layer(target)
		if not Rules.leg_available(planner,_car(1).global_position/PPM,a,Vector2.UP,_car(1).road_layer,target_layer):continue
		if not Rules.leg_available(planner,a,b,Vector2.UP,target_layer,ObjectiveLayer.marker_layer(dropoff)):continue
		selected=candidate
		break
	if selected.is_empty():
		message="NO AVAILABLE CONNECTED ROBBERY LOCATION"
		return
	# Host claims only after real route and site availability validation.
	if not dynamic_offer_id.is_empty():
		if not network.dynamic_claim(dynamic_offer_id,"robbery",dynamic_target_key):
			_finish(false,"LIMITED EVENT EXPIRED OR CLAIMED")
			return
		dynamic_run_id=dynamic_offer_id
	if economy.reserve_robbery_location(_world_id(),selected,-1,_qa_rotation_seconds)!="ready":
		message="LOCATION UNAVAILABLE"
		if not dynamic_run_id.is_empty():_finish(false,message)
		return
	selected_target_id=str(selected.robbery_marker_id)
	offer=selected
	seconds_left = Rules.configured_time("robbery",offer)
	progress = 0.0
	police_started = false
	escaped = false
	state = "pickup"
	message = "First driver with free cargo space to stop at pickup collects the loot."
	for id in participants:
		var car := _car(int(id))
		var callback := _reset_detected.bind(int(id))
		car.vehicle_reset.connect(callback)
		_reset_callbacks[id] = callback
	_publish()

func _reset_detected(_id: int) -> void:
	if state in ["pickup","minigame","handoff","delivery"]:
		_finish(false,"PARTICIPANT RESET")

func _clear_callbacks() -> void:
	for id in _reset_callbacks:
		var car := _car(int(id))
		if is_instance_valid(car) and car.vehicle_reset.is_connected(_reset_callbacks[id]):
			car.vehicle_reset.disconnect(_reset_callbacks[id])
	_reset_callbacks.clear()

func _dynamic_escaped(_heat:int) -> void:
	if state=="delivery" and police_started and not dynamic_run_id.is_empty() and int(network.police_target_peer)==1:
		dynamic_clean_escape=true

func _police_escaped() -> void:
	if state=="delivery" and police_started:
		if not dynamic_run_id.is_empty() and not dynamic_clean_escape:
			_finish(false,"NO VERIFIED POLICE ESCAPE")
		else:
			escaped = true

func _police_busted(_reason: String) -> void:
	if state=="delivery" and police_started:
		_finish(false,"GETAWAY DRIVER BUSTED")

func _peer_lost(id: int) -> void:
	if session.hosting and busy() and participants.has(id):
		_finish(false,"PARTICIPANT DISCONNECTED")

func _peer_rebound(previous_id:int,new_id:int)->void:
	# Active co-op work is cancelled on loss; a completed, consented run can
	# replay only its original receipt to a reclaimed authenticated seat.
	if session.hosting and state in ["results","aborted"] and participants.has(previous_id):
		participants[new_id]=participants[previous_id]
		participants.erase(previous_id)
		if collector_id==previous_id:collector_id=new_id
		_publish()

func _session_closed(_reason: String) -> void:
	_close_minigame()
	if is_instance_valid(network.get("local_vehicle")):
		network.local_vehicle.clear_mission_payload()
	_clear_callbacks()
	state = "idle"
	dynamic_offer_id=""
	dynamic_run_id=""
	consent_id = 0
	if is_instance_valid(panel):
		panel.hide()

func _cancel_action() -> void:
	if session.hosting and busy():
		_finish(false,"CANCELLED")
	elif busy() and participants.has(int(session.own_id())):
		_request_leave.rpc_id(1,job_id)

@rpc("any_peer","reliable")
func _request_leave(requested: int) -> void:
	if session.hosting and requested==job_id and busy() and participants.has(multiplayer.get_remote_sender_id()):
		_finish(false,"PARTICIPANT LEFT")

func _physics_process(dt: float) -> void:
	if not is_instance_valid(panel) or not session.active or not session.hosting or not busy():
		return
	if state=="lobby":
		if not dynamic_offer_id.is_empty() and str(network.dynamic_active("robbery",dynamic_target_key).get("id",""))!=dynamic_offer_id:
			_finish(false,"LIMITED EVENT EXPIRED")
			return
		seconds_left -= dt
		if seconds_left<=0.0:
			_finish(false,"LOBBY EXPIRED")
		return
	for id in participants:
		if not _connected(int(id)) or str(participants[id].car_id)!=_car_id(int(id)) or _car(int(id)).damage_drive_fraction<=0.0 or _car(int(id)).fuel_drive_fraction<=0.0:
			_finish(false,"PARTICIPANT UNAVAILABLE")
			return
	seconds_left -= dt
	if seconds_left<=0.0:
		_finish(false,"TIME EXPIRED")
		return
	var offer := _offer()
	if state=="pickup":
		if not _police_clear():
			_finish(false,"POLICE BUSY")
			return
		var target:=_marker(str(offer.robbery_marker_id))
		var arrivals: Dictionary={}
		for id in participants:
			var car:=_car(int(id))
			if _near(car,target,RALLY_RADIUS_M) and _collection_limit(int(id))>=RobberySession.minimum_kg(offer):
				arrivals[int(id)]=car.global_position.distance_squared_to(Vector2(float(target.x),float(target.y))*PPM)
		var first:=first_arrival(arrivals)
		if first>0:_open_minigame(offer,first)
	elif state=="minigame":
		if not _police_clear() or not _near(_car(collector_id),_marker(str(offer.robbery_marker_id)),RALLY_RADIUS_M):
			_finish(false,"ROBBERY INTERRUPTED")
			return
		if authority_game!=null:_sync_authority_clock()
	elif state=="handoff":
		var target:=_marker(str(offer.robbery_marker_id))
		if not _police_clear():
			_finish(false,"POLICE BUSY")
		elif _near(_car(1),target,RALLY_RADIUS_M) and _near(_car(collector_id),target,RALLY_RADIUS_M):
			_begin_getaway()
	elif escaped and _police_clear() and _all_near(_marker(str(offer.destination_marker_id)),RALLY_RADIUS_M):
		_finish(true,"TEAM DELIVERY COMPLETE")

## Only host-observed stopped participants are candidates. Same physics tick
## ties prefer the closer driver, then the smaller peer ID.
static func first_arrival(arrivals: Dictionary) -> int:
	var best:=0
	var distance:=INF
	for id in arrivals:
		var d:=float(arrivals[id])
		if d<distance or (is_equal_approx(d,distance) and (best==0 or int(id)<best)):
			best=int(id)
			distance=d
	return best

func input_locked(id: int) -> bool:
	return state=="minigame" and id==collector_id

func _seed() -> int:
	return hash(str(session.reward_session_id)+":"+str(job_id))

func _open_minigame(offer: Dictionary,driver: int) -> void:
	if not session.hosting or state!="pickup" or not participants.has(driver):return
	collection_capacity_kg=_collection_limit(driver)
	collected_kg=0
	authority_game=RobberySession.new()
	if not authority_game.begin(offer,int(Rules.configured_reward("robbery",offer).cash),_seed(),1.0,collection_capacity_kg):
		_finish(false,"MINIGAME UNAVAILABLE")
		return
	collector_id=driver
	action_count=0
	local_action_sequence=0
	_authority_clock_ms=Time.get_ticks_msec()
	_action_clock_ms=_authority_clock_ms
	_action_tokens=ACTION_BURST
	_rate_rejections=0
	state="minigame"
	var car:=_car(driver)
	car.command=Vector4(0.0,0.0,0.0,1.0)
	car.nitrous_requested=false
	message="First arrival collecting loot / support drivers approach pickup."
	_publish()

func _open_local_minigame() -> void:
	if opened_job_id==job_id or collector_id!=int(session.own_id()):return
	opened_job_id=job_id
	local_action_sequence=0
	var car:=_car(collector_id)
	if not is_instance_valid(car):return
	prior_external_input=car.external_input
	local_input_locked=true
	car.external_input=true
	car.command=Vector4(0.0,0.0,0.0,1.0)
	car.nitrous_requested=false
	var offer:=_offer()
	var popup: CanvasLayer=RobberyPopup.new()
	robbery_popup=popup
	add_child(popup)
	popup.connect("action_performed",Callable(self,"_local_action"))
	popup.connect("finished",Callable(self,"_local_finished"))
	if not bool(popup.call("start",offer,int(Rules.configured_reward("robbery",offer).cash),_seed(),1.0,str(_marker(str(offer.robbery_marker_id)).get("name","Robbery")),false,collection_capacity_kg)):
		_cancel_action()

func _close_minigame() -> void:
	_finish_wait_until_ms=0
	if is_instance_valid(robbery_popup):
		robbery_popup.call("cancel")
	robbery_popup=null
	if local_input_locked:
		local_input_locked=false
		var car:=network.get("local_vehicle") as VehicleController2D if is_instance_valid(network) else null
		if is_instance_valid(car):
			car.command=Vector4.ZERO
			car.nitrous_requested=false
			car.external_input=prior_external_input

## Only small canonical command primitives reach the deterministic model.
## Legacy tapping/rotation/tool selection cannot unlock the new challenge.
static func valid_action_packet(action:String,value:Variant)->bool:
	match action:
		"challenge":return value is int and int(value)>=0 and int(value)<64
		"navigate":return value is int and int(value) in [-1,1]
		"collect","discard":return value is String and not value.is_empty() and value.length()<=16
	return false

func _sync_authority_clock()->bool:
	if state!="minigame" or authority_game==null:return false
	# The server owns elapsed wall time, even if physics ticks are delayed.
	# A packet arriving after the deadline cannot add items or solve a gate.
	var now:=Time.get_ticks_msec()
	var elapsed:=maxf(0.0,float(now-_authority_clock_ms)/1000.0)
	_authority_clock_ms=now
	if seconds_left<=0.0 or not _connected(collector_id) or not _police_clear() or not _near(_car(collector_id),_marker(str(_offer().robbery_marker_id)),RALLY_RADIUS_M):
		_finish(false,"ROBBERY INTERRUPTED OR EXPIRED")
		return false
	if authority_game.tick(elapsed):
		_settle_minigame()
		return false
	return true

func _take_action_token()->bool:
	var now:=Time.get_ticks_msec()
	_action_tokens=minf(ACTION_BURST,_action_tokens+maxf(0.0,float(now-_action_clock_ms)/1000.0)*ACTION_RATE)
	_action_clock_ms=now
	if _action_tokens<1.0:
		_rate_rejections+=1
		return false
	_action_tokens-=1.0
	return true

func _local_action(action: String,value: Variant) -> void:
	if not valid_action_packet(action,value) or local_action_sequence>=MAX_ACTIONS:return
	local_action_sequence+=1
	if session.hosting:
		_host_action_input(1,job_id,local_action_sequence,action,value)
	else:
		_request_action.rpc_id(1,job_id,local_action_sequence,action,value)

@rpc("any_peer","reliable")
func _request_action(requested: int,sequence:int,action: String,value: Variant) -> void:
	if session.hosting:
		_host_action_input(multiplayer.get_remote_sender_id(),requested,sequence,action,value)

func _host_action_input(sender: int,requested: int,sequence:int,action: String,value: Variant) -> bool:
	if not session.hosting or state!="minigame" or requested!=job_id or sender!=collector_id or not _connected(sender) or authority_game==null:return false
	if sequence!=action_count+1 or sequence<1 or sequence>MAX_ACTIONS or not valid_action_packet(action,value):return false
	if not _sync_authority_clock() or not _take_action_token():return false
	# A legal wrong puzzle choice is an accepted deterministic action in
	# the model. A replay, malformed choice or out-of-order command is not.
	if not authority_game.apply_action(action,value):return false
	action_count=sequence
	return true

func _local_finished(_fraction: float,_elapsed: float) -> void:
	# Never accept a client-calculated score or elapsed time. The final
	# sequence only confirms the ordered command stream is complete.
	robbery_popup=null
	if session.hosting:
		if not _host_finish_input(1,job_id,local_action_sequence) and state=="minigame":_finish(false,"CHALLENGE INPUT OUT OF SYNC")
	else:
		# A rejected/missing sequence cannot be skipped. If the finished
		# local popup receives no authority handoff, cancel safely instead
		# of leaving the driver's controls locked for an entire job.
		_finish_wait_until_ms=Time.get_ticks_msec()+5000
		_request_finish.rpc_id(1,job_id,local_action_sequence)

@rpc("any_peer","reliable")
func _request_finish(requested: int,sequence:int) -> void:
	if session.hosting:
		_host_finish_input(multiplayer.get_remote_sender_id(),requested,sequence)

@rpc("any_peer","reliable")
func _request_abandon_unsettled(requested:int)->void:
	# The client may be seeing an old minigame snapshot after the server
	# already accepted a valid finish. Only the current collector and only
	# the as-yet unsettled minigame may be cancelled by this watchdog.
	var sender:=multiplayer.get_remote_sender_id()
	if session.hosting and state=="minigame" and requested==job_id and sender==collector_id and _connected(sender):_finish(false,"CHALLENGE INPUT OUT OF SYNC")

func _host_finish_input(sender: int,requested: int,sequence:int) -> bool:
	if not session.hosting or state!="minigame" or requested!=job_id or sender!=collector_id or not _connected(sender) or sequence!=action_count:return false
	if not _sync_authority_clock():return false
	_settle_minigame()
	return true

func _settle_minigame() -> void:
	if state!="minigame" or authority_game==null:return
	collected_kg=authority_game.used()
	var fraction: float=authority_game.finish()
	authority_game=null
	if collected_kg<=0 or collected_kg>_collection_limit(collector_id) or fraction<=0.0 or seconds_left<=0.0:
		_finish(false,"ROBBERY FAILED / NO LOOT OR TIME")
		return
	if not _police_clear() or not _near(_car(collector_id),_marker(str(_offer().robbery_marker_id)),RALLY_RADIUS_M):
		_finish(false,"ROBBERY INTERRUPTED")
		return
	loot_fraction=fraction
	state="handoff"
	message="Loot %d%% / %d kg / meet host for getaway."%[roundi(fraction*100.0),collected_kg]
	_close_minigame()
	_publish()

func _begin_getaway() -> void:
	var offer:=_offer()
	var payload:=Rules.robbery_payload(offer)
	var heat:=Rules.configured_wanted("robbery",offer)
	if not dynamic_run_id.is_empty():heat=DynamicBonus.heat(heat)
	var host:=_car(1)
	if not is_instance_valid(host) or collected_kg<=0 or collected_kg>_collection_limit(collector_id) or not host.load_mission_payload(payload.x,host.mission_cargo_kg+float(collected_kg)) or (heat>0 and not network.call("_start_verified_police_pursuit",1,heat)):
		_finish(false,"HANDOFF FAILED")
		return
	police_started=heat>0
	escaped=heat==0
	state="delivery"
	message="Loot %d%% / %d kg / reach drop-off after escape."%[roundi(loot_fraction*100.0),collected_kg]
	_publish()

func _finish(success: bool, reason: String) -> void:
	if not busy():
		return
	_close_minigame()
	authority_game=null
	if not dynamic_run_id.is_empty():network.dynamic_finish(dynamic_run_id,success)
	state = "results" if success else "aborted"
	result_until_ms = Time.get_ticks_msec()+5000
	message = reason
	_clear_callbacks()
	if is_instance_valid(_car(1)):
		_car(1).clear_mission_payload()
	# Cancelling never clears wanted heat. Existing police recovery continues.
	police_started = false
	_publish()

func _publish() -> void:
	if not session.hosting:
		return
	var payload := {"id":job_id,"state":state,"tier":tier,"risk":risk,"participants":participants.duplicate(true),"seconds":maxf(0.0,seconds_left),"progress":progress,"loot_fraction":loot_fraction,"collector_id":collector_id,"collection_capacity_kg":collection_capacity_kg,"collected_kg":collected_kg,"target_id":selected_target_id,"dynamic_offer":dynamic_offer_id,"dynamic_run":dynamic_run_id,"message":message}
	if multiplayer.has_multiplayer_peer():
		_receive.rpc(payload)
	_apply(payload)

@rpc("authority","reliable")
func _receive(payload: Dictionary) -> void:
	if not session.hosting:
		_apply(payload)

func _apply(payload: Dictionary) -> void:
	var next_id := int(payload.get("id",0))
	var next_state := str(payload.get("state",""))
	var next_tier := str(payload.get("tier",""))
	var next_risk := str(payload.get("risk",""))
	var roster: Variant = payload.get("participants",{})
	var raw_fraction: Variant=payload.get("loot_fraction",0.0)
	if not (raw_fraction is float or raw_fraction is int) or not is_finite(float(raw_fraction)) or float(raw_fraction)<0.0 or float(raw_fraction)>1.0:return
	if next_state=="results" and float(raw_fraction)<=0.0:return
	if next_id<job_id or next_id<1 or next_state not in ["lobby","pickup","minigame","handoff","delivery","results","aborted"] or next_tier not in offers or next_risk not in Rules.ROBBERY_RISKS or not roster is Dictionary or roster.size()>4:
		return
	var next_target:=str(payload.get("target_id",""))
	if next_state in ["pickup","minigame","handoff","delivery","results"] and not Rules.robbery_target_ids(offers[next_tier]).has(next_target):return
	if not next_target.is_empty() and not Rules.robbery_target_ids(offers[next_tier]).has(next_target):return
	var incoming_offer:=str(payload.get("dynamic_offer",""))
	var incoming_run:=str(payload.get("dynamic_run",""))
	if not incoming_offer.is_empty() and not network.valid_dynamic_id(incoming_offer,"robbery",next_tier+"/"+next_target):return
	if not incoming_run.is_empty() and incoming_run!=incoming_offer:return
	if next_id==job_id and not dynamic_run_id.is_empty() and incoming_run!=dynamic_run_id:return
	var next_capacity:Variant=payload.get("collection_capacity_kg",0)
	var next_collected:Variant=payload.get("collected_kg",0)
	if not next_capacity is int or not next_collected is int or next_capacity<0 or next_capacity>2000 or next_collected<0 or next_collected>next_capacity:return
	if next_state=="minigame" and next_capacity<=0:return
	if next_state in ["handoff","delivery","results"] and next_collected<=0:return
	var next_collector:=int(payload.get("collector_id",0))
	if next_state in ["minigame","handoff","delivery","results"] and not roster.has(next_collector):return
	if next_id!=job_id:
		_close_minigame()
		_last_routed_stage = ""
	if next_state!="minigame":_close_minigame()
	collector_id=next_collector
	collection_capacity_kg=next_capacity
	collected_kg=next_collected
	if next_state in ["results","aborted"] and (state!=next_state or next_id!=job_id or result_until_ms==0):
		result_until_ms = Time.get_ticks_msec()+5000
	job_id = next_id
	dynamic_offer_id=str(payload.get("dynamic_offer","")).left(256)
	dynamic_run_id=str(payload.get("dynamic_run","")).left(256)
	state = next_state
	tier = next_tier
	contact=offer_contacts[tier]
	selected_target_id=next_target
	risk = next_risk
	participants = roster.duplicate(true)
	seconds_left = float(payload.get("seconds",0))
	progress = float(payload.get("progress",0))
	loot_fraction=float(raw_fraction)
	message = str(payload.get("message","")).left(200)
	var me := int(session.own_id())
	if state=="aborted":
		consent_id = 0
	elif consent_id==job_id and participants.has(me):
		if state=="minigame" and collector_id==me:_open_local_minigame()
		if state in ["pickup","handoff","delivery"] and _last_routed_stage!=state:
			_last_routed_stage = state
			_route_local()
		if state=="results" and participants.size()>=2 and participants[me] is Dictionary:
			var receipt: Dictionary={}
			var offer:=_offer()
			if str(contact.id)=="marker-campaign-robbery-contact" and dynamic_run_id.is_empty():
				receipt=economy.record_coop_robbery(str(session.reward_session_id),job_id,str(offer.get("robbery_tier","")),risk,participants.size(),str(participants[me].get("car_id","")),loot_fraction)
			else:
				receipt=economy.record_coop_authored_robbery(str(session.reward_session_id),job_id,_world_id(),str(contact.id),offer,participants.size(),str(participants[me].get("car_id","")),loot_fraction,not dynamic_run_id.is_empty())
			if str(receipt.result)=="completed":
				message += " / +"+VehicleOwnership.dollars(int(receipt.cash))+" / +%d REP" % int(receipt.underground_rep)
				consent_id = 0
			elif str(receipt.result)!="save_failed":
				message += " / "+str(receipt.result).to_upper()
				consent_id = 0
	_refresh()

func _route_local() -> void:
	var offer := _offer()
	var marker := _marker(str(offer.robbery_marker_id) if state in ["pickup","handoff"] else str(offer.destination_marker_id))
	var hud: Node = marker_source.get("map_hud")
	var guide: Node = hud.get("waypoints") if is_instance_valid(hud) else null
	if is_instance_valid(guide) and not marker.is_empty():
		guide.call("set_destination",Vector2(float(marker.x),float(marker.y)),str(marker.name),ObjectiveLayer.marker_layer(marker))

func _process(dt: float) -> void:
	if not is_instance_valid(panel) or not session.active:
		return
	if _finish_wait_until_ms>0 and Time.get_ticks_msec()>=_finish_wait_until_ms:
		_finish_wait_until_ms=0
		if state=="minigame" and collector_id==int(session.own_id()):
			message="CHALLENGE INPUT OUT OF SYNC / CANCELLING"
			if session.hosting:_finish(false,"CHALLENGE INPUT OUT OF SYNC")
			else:_request_abandon_unsettled.rpc_id(1,job_id)
	clock += dt
	if clock<0.5:
		return
	clock = 0.0
	if session.hosting and (busy() or state in ["results","aborted"] and Time.get_ticks_msec()<result_until_ms):
		_publish()
	_refresh()

func _refresh() -> void:
	if not is_instance_valid(panel):
		return
	var me := int(session.own_id())
	if session.hosting and not busy():_refresh_picker()
	var nearby := not _nearby_contact(_car(me)).is_empty() if not busy() else _near(_car(me),contact,READY_RADIUS_M)
	panel.visible = nearby or state=="lobby" or (busy() and participants.has(me)) or (state in ["results","aborted"] and participants.has(me) and Time.get_ticks_msec()<result_until_ms)
	tier_picker.visible = session.hosting and not busy()
	risk_picker.visible = tier_picker.visible and tier_picker.selected>=0 and not Rules.robbery_profile(offers.get(str(tier_picker.get_selected_metadata()),{})).is_empty()
	host_button.visible = session.hosting and state not in ["pickup","minigame","handoff","delivery"]
	host_button.text = "START TEAM ROBBERY" if state=="lobby" else "OFFER CO-OP"
	host_button.disabled = not nearby or _race_busy() or (state=="lobby" and participants.size()<2)
	join_button.visible = not session.hosting and state=="lobby"
	join_button.text = "LEAVE TEAM" if participants.has(me) else "JOIN / READY"
	join_button.disabled = not participants.has(me) and (not nearby or not _eligible(_offer()))
	cancel_button.visible = busy() and (session.hosting or participants.has(me))
	var offer := _offer()
	var title := "CO-OP ROBBERY / 2-4 DRIVERS"
	if not offer.is_empty():
		title += " / "+str(offer.title)
	var detail := "Park at a robbery contact. Host chooses a contract."
	if not busy() and session.hosting and tier_picker.selected>=0:
		var selected_key:=str(tier_picker.get_selected_metadata())
		for site in Rules.robbery_target_ids(offers.get(selected_key,{})):
			if not network.dynamic_active("robbery",selected_key+"/"+site).is_empty():
				detail="LIMITED EVENT / "+DynamicBonus.summary()+" / Host must escape."
				break
	elif not dynamic_offer_id.is_empty() and busy():
		title="LIMITED EVENT / "+title
	if busy():
		detail = "%s / %d DRIVERS / %ds LEFT" % [state.to_upper(),participants.size(),ceili(seconds_left)]
		if state=="pickup":
			detail += " / "+str(_marker(selected_target_id).get("name","PICKUP"))+" / STOP AT PICKUP"
		elif state=="minigame":
			detail += " / "+str(session.players.get(collector_id,{}).get("name","Driver"))+" COLLECTING LOOT"
		elif state=="handoff":
			detail += " / MEET HOST AT PICKUP"
		if participants.size()>=2:
			detail += " / "+VehicleOwnership.dollars(floori(float(Rules.configured_reward("robbery",offer).cash)/float(participants.size())*(loot_fraction if state in ["handoff","delivery"] else 1.0)))+" EACH"
	var feedback := message if busy() or Time.get_ticks_msec()<result_until_ms or state=="idle" else ""
	status.text = title+"\n"+detail+("\n"+feedback if not feedback.is_empty() else "")

func _exit_tree() -> void:
	_close_minigame()
	_clear_callbacks()
