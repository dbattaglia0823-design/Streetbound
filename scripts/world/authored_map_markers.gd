extends Node2D
const RegionalServices=preload("res://scripts/world/morrow_regional_services.gd")
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
## In-world triggers for saved World Builder markers. Uses the actual car,
## garage selector, race coordinator, dealerships, and streamed road network.
## No duplicate economy, no fake race completion and no off-road fast travel.
const Rules=preload("res://scripts/world/authored_marker_rules.gd")
const ContractRules=preload("res://scripts/world/driving_contract_rules.gd")
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const StartArea=preload("res://scripts/world/race_start_area.gd")
const InteractionSpeed=preload("res://scripts/world/interaction_speed.gd")
const ContactScreen = preload("res://scripts/ui/contact_contract_screen.gd")
const ContactVisual=preload("res://scripts/world/contract_contact_visual.gd")
const PPM:=20.0
var world: Node2D
var player: VehicleController2D
var economy: Object
var selector: CanvasLayer
var dealer_menu: CanvasLayer
var quick_upgrades: CanvasLayer
var resources: CanvasLayer
var contracts: Node2D
var contact_screen: CanvasLayer
var traffic: Node2D
var map_hud: CanvasLayer
var races: Array[Node2D]=[]
var markers: Array[Dictionary]=[]
var prompt: Button
var panel: PanelContainer
var destinations: VBoxContainer
var message: Label
var dialog_title: Label
var _nearby: Dictionary={}
var _dialog_open:=false
var _garage_purchase_open:=false
var _garage_dialog_online:=false
var _garage_previous_input:=false
var _clock:=0.0
var gates:Dictionary={}
var _gate_clock:=0.0
var _crossed:Dictionary={}
var _online:Node

var world_id: String="morrow-coast"
var enable_stock_robberies := false

func _ready() -> void:
	name="AuthoredMapMarkers"
	_online=get_node_or_null("/root/OnlineSession")
	# The location and fast-travel panels pause driving. Keep this
	# controller listening for Esc so the panels can be dismissed.
	process_mode=Node.PROCESS_MODE_ALWAYS
	world_id=str(world.data.get("editor_world_id","morrow-coast"))
	var entries: Array = world.data.get("editor_markers",[]).duplicate()
	if world_id=="morrow-coast":entries.append_array(RegionalServices.markers(world,entries))
	if enable_stock_robberies and world_id == "morrow-coast":
		var board: Array[Dictionary] = ContractRules.morrow_robbery_board()
		var ids: Dictionary = {}
		var accessible := true
		for entry in entries:
			if entry is Dictionary:
				var raw: Dictionary = entry.get("marker",entry)
				ids[str(raw.get("id",""))] = true
		for point in board:
			var road: Dictionary = world.call("nearest_road_at",Vector2(float(point.x),float(point.y))*PPM,28.0)
			if ids.has(str(point.id)) or road.is_empty() or float(road.get("distance_to_center_m",INF)) > 22.0:
				accessible = false
				break
		if accessible and Rules.valid_links(board,[],[]):
			entries.append_array(board)
		else:
			push_warning("Stock robbery board unavailable: road or marker validation failed")
	for entry in entries:
		if not entry is Dictionary:continue
		var raw: Dictionary=entry.get("marker",entry)
		if not raw.has("type") or not raw.has("x") or not raw.has("y"):continue
		if Rules.valid(raw):
			markers.append(raw)
			if raw.get("properties",{}).has("speed_gate_mph") and bool(raw.properties.get("enabled",true)) and raw.has("id"):
				gates[str(raw.id)]=raw
			if str(raw.type)=="contract_contact":
				var npc:=Node2D.new()
				npc.set_script(ContactVisual)
				npc.position=Vector2(float(raw.x),float(raw.y))*PPM
				npc.set("contact_name",str(raw.get("name","Contact")))
				npc.set("contact_style",str(raw.get("properties",{}).get("contact_style","street")))
				add_child(npc)
	var canvas:=CanvasLayer.new();canvas.layer=8
	add_child(canvas)
	prompt=Button.new()
	prompt.name="MarkerInteraction"
	prompt.text=""
	prompt.position=Vector2(300,85)
	prompt.size=Vector2(370,40)
	prompt.visible=false
	prompt.pressed.connect(activate)
	canvas.add_child(prompt)
	panel=PanelContainer.new()
	panel.name="FastTravelMenu"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position=Vector2(-240,-210)
	panel.custom_minimum_size=Vector2(480,420)
	panel.visible=false
	panel.process_mode=Node.PROCESS_MODE_ALWAYS
	get_node("/root/MenuNavigation").register_scope(panel,18,_close_travel)
	canvas.add_child(panel)
	var box:=VBoxContainer.new()
	panel.add_child(box)
	dialog_title=Label.new();dialog_title.text="FAST TRAVEL / SELECT DESTINATION"
	box.add_child(dialog_title)
	message=Label.new()
	message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	box.add_child(message)
	var scroll:=ScrollContainer.new()
	scroll.custom_minimum_size.y=300
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	destinations=VBoxContainer.new()
	destinations.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.add_child(destinations)
	var close:=Button.new();close.text="Close"
	close.pressed.connect(_close_travel)
	box.add_child(close)
	# The contact board is a separate full-screen interface. Fast travel
	# and informational dialogs retain their smaller existing panel.
	contact_screen = CanvasLayer.new()
	contact_screen.set_script(ContactScreen)
	contact_screen.set("economy", economy)
	contact_screen.set("contracts", contracts)
	contact_screen.set("world_id", world_id)
	add_child(contact_screen)

func _point(marker: Dictionary) -> Vector2:
	return Vector2(float(marker.x),float(marker.y))

func _enabled(marker: Dictionary) -> bool:
	return bool(marker.get("properties",{}).get("enabled",true)) and Rules.unlocked(marker,economy,world_id)

func _is_busy() -> bool:
	var network:=get_parent().get_node_or_null("OnlineWorld")
	if is_instance_valid(network):
		var robbery: Node=network.get("friend_robbery")
		var race: Node=network.get("friend_race")
		if is_instance_valid(robbery) and robbery.call("busy"):return true
		if is_instance_valid(race) and str(race.get("state")) in ["lobby","countdown","running"]:return true
		var police: Node=network.get("shared_police")
		if is_instance_valid(police) and int(police.get("wanted_level"))>0:return true
	for service in get_tree().get_nodes_in_group("streetbound_police"):
		if int(service.get("wanted_level"))>0:return true
	for race in races:
		if is_instance_valid(race) and str(race.get("state")) in ["countdown","running"]:return true
	if is_instance_valid(contracts) and not (contracts.get("active") as Dictionary).is_empty():return true
	return false

## Use the same physical test on the local driver and host-simulated guests.
func nearby_garage_for(car: VehicleController2D) -> Dictionary:
	if not is_instance_valid(car):return {}
	var nearest: Dictionary={}
	var distance:=INF
	for marker in markers:
		if str(marker.type)!="garage" or not bool(marker.get("properties",{}).get("enabled",true)):continue
		if not ObjectiveLayer.matches(car,ObjectiveLayer.marker_layer(marker)) or not Rules.contains_interaction(marker,car.global_position/PPM):continue
		var d:=car.global_position.distance_squared_to(_point(marker)*PPM)
		if d<distance:nearest=marker;distance=d
	return nearest

func nearest_marker() -> Dictionary:
	if not is_instance_valid(player):return {}
	var closest:=INF
	var found: Dictionary={}
	for marker in markers:
		if str(marker.type) in ["player_spawn","home","traffic_spawn","arrested_spawn","contract_dropoff","robbery_target"]:continue
		if not bool(marker.get("properties",{}).get("enabled",true)) or not ObjectiveLayer.matches(player,ObjectiveLayer.marker_layer(marker)):continue
		if str(marker.type)!="garage" and not _enabled(marker):continue
		var distance: float=player.global_position.distance_to(_point(marker)*PPM)/PPM
		if Rules.contains_interaction(marker,player.global_position/PPM) and distance<closest:
			closest=distance
			found=marker
	return found

func _test_gates(car:VehicleController2D,id:int) -> void:
	if not is_instance_valid(car) or car.garage_ghost or car.is_airborne():return
	var speed:=car.linear_velocity.length()*2.236936
	if speed<20.0:return
	for key in gates:
		var gate:Dictionary=gates[key]
		var token:=str(id)+"/"+str(key)
		if speed<float(gate.properties.speed_gate_mph):continue
		if _crossed.has(token) and (id==1 or Time.get_ticks_msec()<int(_crossed[token])):continue
		if not ObjectiveLayer.matches(car,ObjectiveLayer.marker_layer(gate)):continue
		if not Rules.contains_interaction(gate,car.global_position/PPM):continue
		if id==1:
			if _receive_gate(key):_crossed[token]=true
		else:
			# Only the host samples remote physics. No client claim RPC.
			_gate_receipt.rpc_id(id,key)
			# The guest may still have a prerequisite or a failed save.
			# Retry on a later pass. Its persisted receipt prevents double settlement.
			_crossed[token]=Time.get_ticks_msec()+3000

@rpc("authority","call_remote","reliable")
func _gate_receipt(identity:String) -> void:
	if is_instance_valid(_online) and _online.active and not _online.hosting:_receive_gate(identity)

func _receive_gate(identity:String) -> bool:
	if not gates.has(identity) or not is_instance_valid(economy) or not economy.has_method("first_activity"):return false
	var marker:Dictionary=gates[identity]
	if not _enabled(marker):return false
	var key:=world_id+"::"+identity
	var tier:=clampi(ceili(float(marker.properties.speed_gate_mph)/50.0),1,5)
	return economy.workshop.visits.has(key) or economy.first_activity("visits",key,tier)

func _scan_gates(dt:float) -> void:
	if gates.is_empty() or get_tree().paused:return
	_gate_clock+=dt
	if _gate_clock<.05:return
	_gate_clock=0.0
	var shared:bool=is_instance_valid(_online) and _online.active
	if shared and not _online.hosting:return
	_test_gates(player,1)
	if shared:
		var director:=get_parent().get_node_or_null("OnlineWorld")
		if director==null:return
		for id in director.peer_cars:
			if _online.world_ready_peers.has(id) and not _online.disconnected_since.has(id):
				_test_gates(director.peer_cars[id],id)

func _process(dt: float) -> void:
	if not is_instance_valid(player):return
	_scan_gates(dt)
	_clock+=dt
	if _clock<0.16:return
	_clock=0.0
	_nearby=nearest_marker()
	if is_instance_valid(selector):
		var garage:=nearby_garage_for(player)
		selector.remote_garage_allowed=not garage.is_empty() and _enabled(garage) and not _is_busy() and InteractionSpeed.allowed(player.linear_velocity.length())
	if _dialog_open or (is_instance_valid(contact_screen) and bool(contact_screen.get("is_open"))):
		prompt.visible=false
		return
	var kind: String=str(_nearby.get("type",""))
	var actionable:=kind in ["garage","dealership","mission","fast_travel","fuel",
		"race_start","checkpoint","finish","custom","contract","contract_contact"]
	if kind in ["contract","contract_contact"] and not is_instance_valid(contracts):
		actionable = false
	prompt.visible=actionable and not _is_busy() and not get_tree().paused
	if prompt.visible:
		var hint: String={"garage":"GARAGE","dealership":"DEALERSHIP","mission":"START MISSION",
			"fast_travel":"FAST TRAVEL","fuel":"SERVICE / FUEL", 
			"race_start":"RACE ROUTE","checkpoint":"CHECKPOINT",
			"finish":"FINISH","custom":("SPEED GATE  /  %d MPH"%int(_nearby.get("properties",{}).get("speed_gate_mph",0))) if gates.has(str(_nearby.get("id",""))) else "MAP WAYPOINT","contract":"DRIVING JOB","contract_contact":"TALK TO CONTACT"}.get(kind,"INTERACT")
		if kind=="garage" and not _enabled(_nearby):hint="GARAGE FOR SALE / INFO"
		prompt.text=str(_nearby.get("name",kind)).to_upper()+"  /  "+hint+"  [ F ]"
		prompt.disabled=not InteractionSpeed.allowed(player.linear_velocity.length())

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (not event.pressed or event.echo):return
	if is_instance_valid(contact_screen) and bool(contact_screen.get("is_open")):return
	if _dialog_open and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		_close_travel()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact") and not _dialog_open and not _nearby.is_empty() and \
			not get_tree().paused and not _is_busy() and InteractionSpeed.allowed(player.linear_velocity.length()):
		activate()
		get_viewport().set_input_as_handled()

func _linked_race(id: String) -> Node2D:
	if id.is_empty():return null
	for race in races:
		if is_instance_valid(race) and race.get("definition") is Dictionary and \
				str(race.definition.get("id",""))==id:return race
	return null

func _marker_dealer_access(point: Dictionary) -> bool:
	if not is_instance_valid(player) or not _enabled(point) or _is_busy():return false
	if not ObjectiveLayer.matches(player,ObjectiveLayer.marker_layer(point)) or not InteractionSpeed.allowed(player.linear_velocity.length()):return false
	if is_instance_valid(world) and not world.business_open("dealership"):return false
	return Rules.contains_interaction(point,player.global_position/PPM)

func activate() -> void:
	_nearby=nearest_marker()
	if get_tree().paused or _nearby.is_empty() or (str(_nearby.type)!="garage" and not _enabled(_nearby)) or _is_busy() or not ObjectiveLayer.matches(player,ObjectiveLayer.marker_layer(_nearby)) or \
			not InteractionSpeed.allowed(player.linear_velocity.length()):return
	if not Rules.contains_interaction(_nearby,player.global_position/PPM):return
	var kind: String=str(_nearby.type)
	var properties: Dictionary=_nearby.get("properties",{})
	match kind:
		"garage":
			if _enabled(_nearby):
				if is_instance_valid(selector):selector.open_hub()
			else:_open_garage_purchase(_nearby)
		"dealership":
			if properties.has("dealer_inventory") and str(properties.get("dealer_id","")).is_empty() and is_instance_valid(dealer_menu):
				var point: Dictionary=_nearby
				var shop: Dictionary={"id":"point-"+str(point.id),"name":str(point.name),"tier":"CUSTOM SHOWROOM","region":"Map dealership","inventory_mode":"manual","inventory":properties.dealer_inventory}
				if _marker_dealer_access(point):dealer_menu.open_marker_menu(shop,_marker_dealer_access.bind(point))
				else:_show_info(point,"Dealership closed or outside the browsing area.")
				return
			# Never let a marker tied to one dealer open a different shop.
			# The real forecourt/collision and parking speed rules remain
			# authoritative; a marker cannot bypass purchase access.
			if is_instance_valid(dealer_menu) and is_instance_valid(dealer_menu.manager):
				var required: String=str(properties.get("dealer_id",""))
				var closest: Dictionary=dealer_menu.manager.nearby_shop()
				if required.is_empty() or str(closest.get("id",""))==required:
					dealer_menu.open_menu()
				else:
					_show_info(_nearby,"Drive into the linked dealership's real parking forecourt to browse its inventory.")
		"mission":
			var race:=_linked_race(str(properties.get("race_id","")))
			if race==null or not bool(race.get("available")):
				_show_info(_nearby,"No linked race is ready. Configure the mission's Race ID in the map builder.")
				return
			if StartArea.busy(race):return
			if race.has_method("_lock_reason") and not str(race.call("_lock_reason")).is_empty():return
			world.stream_at(Grid.point(Grid.player_slot(race.definition))*PPM)
			Grid.teleport(player,Grid.player_slot(race.definition))
			race.call("start_race")
		"fast_travel":_open_travel()
		"contract_contact":_open_contact(_nearby)
		"contract":
			if is_instance_valid(contracts):
				var response: Dictionary=contracts.call("try_start",_nearby)
				if str(response.get("result",""))!="started":
					_show_info(_nearby,str(response.get("message","Unable to start driving contract")))
			else:
				# Never pause the newly started delivery with an info popup.
				pass
		"fuel":
			# In the driving-only career F refuels through the paid station
			# service and does not unexpectedly open the upgrades overlay.
			if is_instance_valid(resources):
				# Police heat and vehicle movement block both paid fuel and
				# instant kit recharge; F cannot bypass service restrictions.
				if str(resources.call("_location_type"))=="station":
					resources.try_refuel()
					if float(player.config.nitrous_capacity_seconds)>0.0:
						player.nitrous_fuel_seconds=maxf(0.0,float(player.config.nitrous_capacity_seconds))
			else:
				# Legacy sandbox/multiplayer behavior remains unchanged
				# until their own authoritative fuel rules are introduced.
				player.nitrous_fuel_seconds=maxf(0.0,float(player.config.nitrous_capacity_seconds))
				if float(player.config.nitrous_capacity_seconds)<=0.0 and is_instance_valid(quick_upgrades):
					quick_upgrades.open_menu()
		"race_start","checkpoint","finish","custom":
			var race:=_linked_race(str(properties.get("race_id","")))
			if race!=null and is_instance_valid(map_hud) and is_instance_valid(map_hud.waypoints):
				map_hud.waypoints.set_destination(race.start_m,str(race.race_title),ObjectiveLayer.point_layer(race.definition.points[0]))
			else:
				_show_info(_nearby,"This marker is available as a map landmark. Link a race to navigate to its start.")

## Open the dedicated contact screen; never reuse the small fast-travel panel.
func _open_contact(contact: Dictionary) -> void:
	if _dialog_open or not is_instance_valid(contact_screen) or not is_instance_valid(contracts):
		return
	# Authored markers enter the scene tree before the new contract manager.
	# Refresh the late-bound manager whenever this screen opens.
	contact_screen.set("contracts", contracts)
	contact_screen.set("economy", economy)
	contact_screen.set("world_id", world_id)
	contact_screen.call("open_contact", contact)


func _safe_destination(marker: Dictionary) -> bool:
	var target: Vector2=_point(marker)*PPM
	var road: Dictionary=world.nearest_road_at(target,10.0)
	if road.is_empty() or str(world.surface_at(target).get("name",""))!="ASPHALT":return false
	if float(road.get("distance_to_center_m",INF))>maxf(0,float(road.get("road_width_m",0))*.5-2.0):return false
	var centre: Vector2=_point(marker)
	for prop in world.data.get("props",[]):
		if not bool(prop.get("solid",false)):continue
		var p: Vector2=Vector2(float(prop.p[0]),float(prop.p[1]))
		var extents: Vector2=Vector2(float(prop.size[0]),float(prop.size[1]))
		var radius: float=maxf(float(prop.get("radius",0)),extents.length()*.5)
		if centre.distance_to(p)<radius+3.0:return false
	return true

func _garage_purchase_access(marker: Dictionary) -> bool:
	if not is_instance_valid(player) or not is_instance_valid(economy) or player.is_airborne() or _is_busy() or not InteractionSpeed.allowed(player.linear_velocity.length()):return false
	var actual:=nearby_garage_for(player)
	return not actual.is_empty() and str(actual.id)==str(marker.get("id",""))

func _open_garage_purchase(marker: Dictionary) -> void:
	if _dialog_open or not _garage_purchase_access(marker) or get_node("/root/MenuNavigation").blocks_driving():return
	var info: Dictionary=marker.get("properties",{})
	var status: String=economy.garage_status(world_id,marker)
	for child in destinations.get_children():
		destinations.remove_child(child);child.queue_free()
	dialog_title.text=str(marker.name).to_upper()+" / PROPERTY"
	var price:=int(info.get("garage_price",0))
	message.text="Price: %s   |   Driver level: %d\nYour cash: %s   |   Your level: %d\n%s"%[VehicleOwnership.dollars(price),int(info.get("garage_required_level",1)),VehicleOwnership.dollars(int(economy.balance)),int(economy.player_level()),{"level_locked":"Increase your driver level to unlock.","locked":"Complete the required race first.","insufficient_funds":"Not enough cash.","available":"Purchase this garage to unlock its workshop and crew menu.","unavailable":"This garage is unavailable."}.get(status,"Already accessible.")]
	var button:=Button.new()
	button.text="Purchase garage — "+VehicleOwnership.dollars(price)
	button.disabled=status!="available"
	button.pressed.connect(_buy_garage.bind(str(marker.id)))
	destinations.add_child(button)
	_dialog_open=true
	_garage_purchase_open=true
	var session:=get_node_or_null("/root/OnlineSession")
	_garage_dialog_online=is_instance_valid(session) and bool(session.active)
	if _garage_dialog_online:
		_garage_previous_input=player.external_input
		player.external_input=true
		player.command=Vector4.ZERO
		player.nitrous_requested=false
	else:get_tree().paused=true
	panel.visible=true
	button.grab_focus()

func _buy_garage(identity: String) -> void:
	if not _garage_purchase_open:return
	var marker:=nearby_garage_for(player)
	if str(marker.get("id",""))!=identity or not _garage_purchase_access(marker):
		message.text="Return to the garage while stopped and outside active events.";return
	var result: String=economy.purchase_garage(world_id,marker)
	if result!="purchased":
		message.text="Purchase unavailable: "+result.replace("_"," ").capitalize();return
	_close_travel()
	_nearby=marker
	if is_instance_valid(selector):
		selector.remote_garage_allowed=true
		selector.open_hub()

func _show_info(marker: Dictionary,fallback: String) -> void:
	if _dialog_open:return
	for child in destinations.get_children():
		destinations.remove_child(child);child.queue_free()
	dialog_title.text=str(marker.get("name","MAP MARKER")).to_upper()
	message.text=str(marker.get("properties",{}).get("description",fallback))
	panel.visible=true
	_dialog_open=true
	get_tree().paused=true

func _open_travel() -> void:
	if _dialog_open or _is_busy() or player.linear_velocity.length()>1.0:return
	dialog_title.text="FAST TRAVEL / SELECT DESTINATION"
	for child in destinations.get_children():
		destinations.remove_child(child);child.queue_free()
	var total:=0
	for marker in markers:
		if str(marker.type)!="fast_travel" or not _enabled(marker) or \
				str(marker.id)==str(_nearby.id):continue
		# Use actual production asphalt and collision clearance: never
		# teleport into ocean, scenery, barriers, or the edge of a map.
		if not _safe_destination(marker):continue
		var button:=Button.new()
		button.text=str(marker.get("name","Travel Point"))
		button.pressed.connect(_travel_to.bind(marker))
		destinations.add_child(button)
		total+=1
	message.text="Select an unlocked travel station." if total>0 else "No other unlocked, drivable stations are available."
	panel.visible=true
	_dialog_open=true
	get_tree().paused=true

func _travel_to(marker: Dictionary) -> void:
	if not _dialog_open or not _enabled(marker):return
	if player.linear_velocity.length()>1.0 or _is_busy():return
	if not _safe_destination(marker):return
	var target:=_point(marker)*PPM
	# Real streaming and camera follow are retained, including traffic.
	# VehicleController2D uses its own metre/second dynamics rather
	# than RigidBody2D.angular_velocity. Reset every velocity component
	# so the car cannot carry pre-teleport drift into its new street.
	player.global_position=target
	player.rotation=deg_to_rad(float(marker.get("rotation",0)))
	player.linear_velocity=Vector2.ZERO
	player.velocity=Vector2.ZERO
	player.yaw_rate=0.0
	player.longitudinal_speed=0.0
	player.lateral_speed=0.0
	player.slip_angle=0.0
	player.reset_physics_interpolation()
	world.stream_at(target)
	_close_travel()

func _close_travel() -> void:
	if not _dialog_open:return
	panel.visible=false
	_dialog_open=false
	if _garage_purchase_open and _garage_dialog_online:
		if is_instance_valid(player):player.external_input=_garage_previous_input
	else:get_tree().paused=false
	_garage_purchase_open=false
	_garage_dialog_online=false
