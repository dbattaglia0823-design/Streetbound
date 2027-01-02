extends Node2D
signal owned_travel_completed(identity:String,accepted:bool,reason:String)
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
## In-world triggers for saved World Builder markers. Uses the actual car,
## garage selector, race coordinator, dealerships, and streamed road network.
## No duplicate economy, no fake race completion and no off-road fast travel.
const Rules=preload("res://scripts/world/authored_marker_rules.gd")
const LivingRules=preload("res://scripts/world/living_world_rules.gd")
const ContractRules=preload("res://scripts/world/driving_contract_rules.gd")
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const StartArea=preload("res://scripts/world/race_start_area.gd")
const InteractionSpeed=preload("res://scripts/world/interaction_speed.gd")
const ContactScreen = preload("res://scripts/ui/contact_contract_screen.gd")
const ContactVisual=preload("res://scripts/world/contract_contact_visual.gd")
const PPM:=20.0
const RacingStyle=preload("res://scripts/ui/racing_menu_style.gd")
const TRAVEL_COOLDOWN_MS:=10000
const TRAVEL_MAX_SPEED:=1.0
var travel_scroll:ScrollContainer
var _owned_travel_open:=false
var _travel_pending:=false
var _travel_pending_identity:=''
var _travel_pending_at:=0
var _travel_last_at:=-TRAVEL_COOLDOWN_MS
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

var world_id: String=""

func _ready() -> void:
	name="AuthoredMapMarkers"
	_online=get_node_or_null("/root/OnlineSession")
	# The location and fast-travel panels pause driving. Keep this
	# controller listening for Esc so the panels can be dismissed.
	process_mode=Node.PROCESS_MODE_ALWAYS
	world_id=str(world.data.get("editor_world_id",preload("res://scripts/world/world_publication.gd").current().id))
	var entries: Array = world.data.get("editor_markers",[]).duplicate()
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
				npc.set("road_layer",ObjectiveLayer.marker_layer(raw))
				npc.set("world",world)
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
	get_viewport().size_changed.connect(_layout_marker_prompt)
	var results:=get_tree().get_first_node_in_group("streetbound_race_results")
	if is_instance_valid(results):results.connect("card_shown",func():_layout_marker_prompt.call_deferred())
	panel=PanelContainer.new()
	panel.name="FastTravelMenu"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position=Vector2(-240,-210)
	panel.custom_minimum_size=Vector2(480,380)
	panel.position=Vector2(-240,-190)
	panel.visible=false
	var skin:=RacingStyle.surface(RacingStyle.INK,RacingStyle.EDGE,6)
	skin.set_content_margin_all(18)
	skin.border_width_top=3
	skin.border_color=RacingStyle.ACCENT
	panel.add_theme_stylebox_override("panel",skin)
	panel.process_mode=Node.PROCESS_MODE_ALWAYS
	get_node("/root/MenuNavigation").register_scope(panel,18,_close_travel)
	canvas.add_child(panel)
	var box:=VBoxContainer.new()
	box.add_theme_constant_override("separation",10)
	panel.add_child(box)
	dialog_title=Label.new();dialog_title.text="FAST TRAVEL / SELECT DESTINATION"
	dialog_title.add_theme_font_size_override("font_size",20)
	dialog_title.add_theme_color_override("font_color",RacingStyle.ACCENT)
	box.add_child(dialog_title)
	message=Label.new()
	message.add_theme_color_override("font_color",RacingStyle.MUTED)
	message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	box.add_child(message)
	travel_scroll=ScrollContainer.new()
	travel_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	travel_scroll.custom_minimum_size.y=300
	travel_scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	box.add_child(travel_scroll)
	destinations=VBoxContainer.new()
	destinations.add_theme_constant_override("separation",6)
	destinations.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	travel_scroll.add_child(destinations)
	var close:=Button.new();close.text="CLOSE"
	close.custom_minimum_size.y=36
	RacingStyle.button(close,false,15)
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
	# Contact/travel panels pause the world. Never open them while initial
	# streaming still needs processing behind the loading shield, even if a
	# deferred activation from the previous frame reaches this controller.
	var loading:=get_node_or_null("/root/LoadingOverlay")
	if is_instance_valid(loading) and bool(loading.call("busy")):return true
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

func nearby_markers() -> Array[Dictionary]:
	var found:Array[Dictionary]=[]
	if not is_instance_valid(player):return found
	for marker in markers:
		if str(marker.type) in ["player_spawn","home","traffic_spawn","arrested_spawn","contract_dropoff","robbery_target"]:continue
		if not bool(marker.get("properties",{}).get("enabled",true)) or not ObjectiveLayer.matches(player,ObjectiveLayer.marker_layer(marker)):continue
		if str(marker.type)!="garage" and not _enabled(marker):continue
		if str(marker.type) in ["contract","contract_contact"] and not is_instance_valid(contracts):continue
		if Rules.contains_interaction(marker,player.global_position/PPM):found.append(marker)
	found.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		var da:=player.global_position.distance_squared_to(_point(a)*PPM)
		var db:=player.global_position.distance_squared_to(_point(b)*PPM)
		return str(a.id)<str(b.id) if da==db else da<db)
	return found

func nearest_marker() -> Dictionary:
	var found:=nearby_markers()
	return {} if found.is_empty() else found[0]

func _overlapping_jobs(found:Array[Dictionary])->bool:
	var jobs:=0
	for marker in found:
		if str(marker.type) in ["contract","contract_contact"]:jobs+=1
	return jobs>1

func _choose_marker(found:Array[Dictionary])->void:
	if _dialog_open:return
	for child in destinations.get_children():
		destinations.remove_child(child);child.queue_free()
	dialog_title.text="NEARBY LOCATIONS"
	message.text="Select the location you want to interact with."
	for marker in found:
		var button:=Button.new()
		var kind:=str(marker.type)
		button.text="%s / %s"%[str(marker.name),kind.replace("_"," ").capitalize()]
		if found.filter(func(other:Dictionary)->bool:return str(other.name)==str(marker.name) and str(other.type)==kind).size()>1:
			button.text+=" / "+str(marker.id)
		button.tooltip_text=str(marker.id)
		button.custom_minimum_size.y=42
		RacingStyle.button(button,false,15)
		button.pressed.connect(_activate_choice.bind(str(marker.id)))
		destinations.add_child(button)
	panel.visible=true
	_dialog_open=true
	get_tree().paused=true

func _activate_choice(identity:String)->void:
	_close_travel()
	for marker in nearby_markers():
		if str(marker.id)==identity:
			_activate_marker(marker)
			return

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
	var nearby:=nearby_markers()
	_nearby={} if nearby.is_empty() else nearby[0]
	if is_instance_valid(selector):
		var garage:=nearby_garage_for(player)
		selector.remote_garage_allowed=not garage.is_empty() and _enabled(garage) and not _is_busy() and InteractionSpeed.allowed(player.linear_velocity.length())
	if _travel_pending:
		if not is_instance_valid(_online) or not _online.active or _online.reconnecting:
			var expired:=_travel_pending_identity
			_travel_pending=false
			_travel_pending_identity=""
			var reason:="Connection changed; travel was not confirmed."
			if _owned_travel_open:message.text=reason
			owned_travel_completed.emit(expired,false,reason)
		elif _owned_travel_open and Time.get_ticks_msec()-_travel_pending_at>6000:
			# A reliable request can still arrive late. Keep its identity
			# and block duplicate authorizations until reply/disconnect.
			message.text="Still waiting for the host. You may close this menu while waiting."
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
		var shortcut:String=get_node("/root/Controls").shortcut_suffix("interact")
		prompt.text=str(_nearby.get("name",kind)).to_upper()+"  /  "+hint+shortcut
		if _overlapping_jobs(nearby):prompt.text="NEARBY LOCATIONS  /  CHOOSE"+shortcut
		prompt.disabled=not InteractionSpeed.allowed(player.linear_velocity.length())
	_layout_marker_prompt()


## A nearby interaction can still be available during a race receipt.
## Preserve the usual prompt unless the actual receipt intersects it.
func _layout_marker_prompt() -> void:
	if not is_instance_valid(prompt):return
	var normal:=Rect2(300,85,370,40)
	var target:=normal
	var results:=get_tree().get_first_node_in_group("streetbound_race_results")
	if prompt.visible and is_instance_valid(results) and is_instance_valid(results.panel) and results.panel.visible:
		var card:Rect2=results.panel.get_global_rect()
		if normal.intersects(card):
			var viewport:=get_viewport().get_visible_rect().size
			var left:=16.0+320.0*minf(1.0,maxf(.35,(viewport.x-32.0)/750.0))+8.0
			var right:=viewport.x-268.0-8.0
			var w:=minf(370.0,maxf(120.0,right-left))
			var y:=card.end.y+8.0
			# A separate reward notice is placed immediately below the
			# receipt by main; keep the interaction below it as well.
			if get_parent().has_method("_keep_activity_notice_clear"):
				var notice:Node=get_parent().get("_notice_layer")
				if is_instance_valid(notice):
					for child in notice.get_children():
						if child is Control and child.is_visible_in_tree():y=maxf(y,child.get_global_rect().end.y+8.0)
			target=Rect2(left+maxf(0.0,(right-left-w)*.5),y,w,40)
	prompt.clip_text=target!=normal
	if prompt.clip_text:prompt.tooltip_text=prompt.text
	else:prompt.tooltip_text=""
	if prompt.position!=target.position:prompt.position=target.position
	if prompt.size!=target.size:prompt.size=target.size

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (not event.pressed or event.echo):return
	if is_instance_valid(contact_screen) and bool(contact_screen.get("is_open")):return
	if _dialog_open and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		_close_travel()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("reset") and not _dialog_open and not get_tree().paused:
		var split:Node=get_parent().get("local_split_screen")
		if not (is_instance_valid(split) and bool(split.get("active"))):
			open_owned_travel()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact") and not _dialog_open and not _nearby.is_empty() and \
			not get_tree().paused and not _is_busy() and InteractionSpeed.allowed(player.linear_velocity.length()):
		# If a mission marker and its actual race grid overlap, the grid
		# owns the second Interact press after the chooser is visible.
		# Do not keep teleporting the driver to the same staging position.
		if str(_nearby.get("type",""))=="mission":
			var linked:=_linked_race(str(_nearby.get("properties",{}).get("race_id","")))
			if is_instance_valid(linked) and linked.has_method("can_stage") and bool(linked.call("can_stage")):return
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
	if get_tree().paused or _is_busy() or not is_instance_valid(player) or not InteractionSpeed.allowed(player.linear_velocity.length()):return
	var found:=nearby_markers()
	if _overlapping_jobs(found):
		_choose_marker(found)
		return
	if not found.is_empty():_activate_marker(found[0])

func _activate_marker(marker:Dictionary)->void:
	_nearby=marker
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
			if is_instance_valid(world) and not world.business_open("dealership"):
				_show_info(_nearby,"Dealership closed. Open daily %s. Return during opening hours or rest at an owned garage."%LivingRules.dealership_hours_text(),true)
				return
			if properties.has("dealer_inventory") and str(properties.get("dealer_id","")).is_empty() and is_instance_valid(dealer_menu):
				var point: Dictionary=_nearby
				var shop: Dictionary={"id":"point-"+str(point.id),"name":str(point.name),"tier":"CUSTOM SHOWROOM","region":"Map dealership","inventory_mode":"manual","inventory":properties.dealer_inventory}
				if _marker_dealer_access(point):dealer_menu.open_marker_menu(shop,_marker_dealer_access.bind(point))
				else:_show_info(point,"Park within the dealership browsing area to view its inventory.",true)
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
					_show_info(_nearby,"Drive into the linked dealership's real parking forecourt to browse its inventory.",true)
		"mission":
			var race:=_linked_race(str(properties.get("race_id","")))
			if race==null or not bool(race.get("available")):
				_show_info(_nearby,"No linked race is ready. Configure the mission's Race ID in the map builder.")
				return
			if StartArea.busy(race):return
			if race.has_method("_lock_reason") and not str(race.call("_lock_reason")).is_empty():return
			world.stream_at(Grid.point(Grid.player_slot(race.definition))*PPM)
			if race.has_method("_stage_grade"):race.call("_stage_grade",player,Grid.player_slot(race.definition))
			else:Grid.teleport(player,Grid.player_slot(race.definition))
			# Arrive at the physical grid, but choose a challenge before start.
			if race.has_method("open_start_selection"):race.call("open_start_selection")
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

func _show_info(marker: Dictionary,fallback: String,show_reason:bool=false) -> void:
	if _dialog_open:return
	for child in destinations.get_children():
		destinations.remove_child(child);child.queue_free()
	dialog_title.text=str(marker.get("name","MAP MARKER")).to_upper()
	var description:=str(marker.get("properties",{}).get("description","")).strip_edges()
	message.text=fallback if description.is_empty() else (fallback+"\n\n"+description if show_reason else description)
	panel.visible=true
	_dialog_open=true
	get_tree().paused=true

## Existing fixed travel points now open the same owned-garage picker.
func _open_travel() -> void:
	open_owned_travel()

func travel_available(car:VehicleController2D) -> bool:
	if not is_instance_valid(car) or car.garage_ghost or car.garage_exit_pending or car.is_airborne():return false
	if not car.linear_velocity.is_finite() or car.linear_velocity.length()>TRAVEL_MAX_SPEED:return false
	if not car.can_reach_ground_marker() or _is_busy():return false
	var split:Node=get_parent().get("local_split_screen")
	return not (is_instance_valid(split) and bool(split.get("active")))

func travel_marker(identity:String) -> Dictionary:
	if identity.is_empty() or identity.length()>100:return {}
	for marker in markers:
		if str(marker.get("id",""))==identity and str(marker.type)=="garage":
			return marker
	return {}

## There is no trusted cross-peer career wallet. Guests get only canonical
## always-free garages, never a client-claimed purchased property or host wallet.
func travel_entitled(marker:Dictionary,guest:bool) -> bool:
	if marker.is_empty() or str(marker.get("type",""))!="garage" or not is_instance_valid(economy):return false
	var info:Dictionary=marker.get("properties",{})
	if not bool(info.get("enabled",true)) or int(info.get("road_layer",0))!=0:return false
	if guest:
		return not bool(info.get("garage_requires_purchase",false)) and not info.has("garage_price") and int(info.get("garage_required_level",1))==1 and str(info.get("required_race","")).is_empty()
	return str(economy.call("garage_status",world_id,marker))=="owned"

## A conservative, fully paved and clear parking footprint inside the
## actual authored garage interaction shape. Static geometry is independent
## of client streaming, while dynamic cars are checked in the host world.
func _travel_pose_clear(car:VehicleController2D,marker:Dictionary,at:Vector2,rotation:float) -> bool:
	var collider:=car.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collider==null or collider.shape==null:return false
	var size:Vector2
	if collider.shape is CapsuleShape2D:
		var capsule:=collider.shape as CapsuleShape2D
		size=Vector2(capsule.radius*2.0,capsule.height)
	elif collider.shape is RectangleShape2D:size=(collider.shape as RectangleShape2D).size
	else:return false
	var half:Vector2=(size*collider.global_scale.abs()/PPM)*.5+Vector2(.25,.35)
	var radius:=half.length()
	if not Rules.contains_interaction(marker,at):return false
	if not Rect2(Vector2.ONE*radius,Vector2(float(world.data.size[0]),float(world.data.size[1]))-Vector2.ONE*radius*2).has_point(at):return false
	for x in [-1,0,1]:
		for y in [-1,0,1]:
			var p:=at+Vector2(float(x)*half.x,float(y)*half.y).rotated(rotation)
			var contact:Dictionary=world.surface_at(p*PPM)
			if str(contact.get("name",""))!="ASPHALT" or float(contact.get("grip",0))<.90:return false
			var grade:Dictionary=world.elevation_at(p*PPM,-1,0.0)
			if not grade.is_empty() and absf(float(grade.get("height_m",0)))>.25:return false
	for prop in world.data.get("props",[]):
		if not bool(prop.get("solid",false)):continue
		var point:=Vector2(float(prop.p[0]),float(prop.p[1]))
		var extent:=maxf(float(prop.get("radius",0)),Vector2(float(prop.size[0]),float(prop.size[1])).length()*.5)
		if at.distance_to(point)<extent+radius+.3:return false
	for group in ["drafting_vehicle","traffic_vehicle"]:
		for other in get_tree().get_nodes_in_group(group):
			if other==car or not other is Node2D:continue
			if other.global_position.distance_to(at*PPM)<(radius+4.0)*PPM:return false
	# An occupied physics body or collision barrier at a streamed target
	# is an additional fail-closed check. Static checks above apply even
	# for a remote destination that is not streamed by the local camera.
	if car.test_move(Transform2D(rotation,at*PPM),Vector2.ZERO,null,.15,true):return false
	return true

func travel_pose(identity:String,car:VehicleController2D,guest:bool=false) -> Dictionary:
	var marker:=travel_marker(identity)
	if not travel_entitled(marker,guest):return {}
	var centre:=_point(marker)
	var rotation:=deg_to_rad(float(marker.get("rotation",0)))
	if not centre.is_finite() or not is_finite(rotation):return {}
	# Prefer the actual marked forecourt; scan nearby authored area, not a
	# distant road that would unlock a garage outside its interaction shape.
	var candidates:Array[Vector2]=[centre]
	for radius in [4.0,8.0,12.0,16.0,20.0,25.0]:
		for i in 16:
			candidates.append(centre+Vector2.RIGHT.rotated(TAU*float(i)/16.0)*float(radius))
	for at in candidates:
		if _travel_pose_clear(car,marker,at,rotation):
			return {"x":at.x,"y":at.y,"rotation":rad_to_deg(rotation)}
	return {}

func apply_owned_travel(car:VehicleController2D,pose:Dictionary) -> void:
	# No reset_vehicle(): that would refill nitrous and alter recovery state.
	# Keep fuel, damage, configured car, career and original recovery spawn.
	Grid.teleport(car,pose)
	car.slip_angle=0.0
	car.command=Vector4.ZERO
	car.reconcile_road_contact(-1,0.0)
	if car==player:
		world.stream_at(car.global_position)
		var camera:Node=get_viewport().get_camera_2d()
		if is_instance_valid(camera) and camera.has_method("_on_vehicle_reset"):
			# Snap camera presentation only; never emit vehicle_reset (which
			# is the arrest/race/contract recovery signal).
			camera.call("_on_vehicle_reset")

func open_owned_travel() -> void:
	if _dialog_open or _travel_pending or get_tree().paused or get_node("/root/MenuNavigation").blocks_driving():return
	if not travel_available(player) or Time.get_ticks_msec()-_travel_last_at<TRAVEL_COOLDOWN_MS:return
	var guest:bool=is_instance_valid(_online) and _online.active and not _online.hosting
	dialog_title.text="OWNED GARAGES  /  FAST TRAVEL"
	for child in destinations.get_children():
		destinations.remove_child(child);child.queue_free()
	var total:=0
	for marker in markers:
		if not travel_entitled(marker,guest):continue
		var button:=Button.new()
		button.text=str(marker.get("name","Garage"))+"  /  OWNED"
		button.custom_minimum_size.y=46
		RacingStyle.button(button,false,16)
		button.pressed.connect(_travel_to.bind(str(marker.id)))
		destinations.add_child(button)
		total+=1
	message.text=("Select a garage. Arrive parked; press G to enter the workshop." if total>0 else "No owned ground-level garages are available.")
	if guest:message.text+="
Online guests can travel only to verified free garages."
	travel_scroll.custom_minimum_size.y=clampf(float(total)*52.0,52.0,220.0)
	panel.custom_minimum_size=Vector2(480,0)
	var height:=travel_scroll.custom_minimum_size.y+160.0+(24.0 if guest else 0.0)
	panel.offset_left=-240;panel.offset_right=240
	panel.offset_top=-height*.5;panel.offset_bottom=height*.5
	_owned_travel_open=true
	_dialog_open=true
	_garage_dialog_online=is_instance_valid(_online) and bool(_online.active)
	if _garage_dialog_online:
		_garage_previous_input=player.external_input
		player.external_input=true
		player.command=Vector4.ZERO
		player.nitrous_requested=false
	else:get_tree().paused=true
	panel.visible=true
	if total>0:destinations.get_child(0).grab_focus()

## Cheap, shared UI eligibility; actual destination footprint is checked only
## when requesting travel. A guest gets no client-controlled ownership claim.
func owned_travel_status(identity:String) -> Dictionary:
	var marker:=travel_marker(identity)
	if marker.is_empty():return {"eligible":false,"status":"Unavailable","reason":"Unknown garage."}
	var guest:bool=is_instance_valid(_online) and _online.active and not _online.hosting
	var entitled:=travel_entitled(marker,guest)
	var local_status:String=str(economy.call("garage_status",world_id,marker)) if is_instance_valid(economy) else "unavailable"
	var label:="Owned" if entitled else local_status.replace("_"," ").capitalize()
	var reason:=""
	if not entitled:
		if guest and bool(marker.get("properties",{}).get("garage_requires_purchase",false)):
			reason="Online guests may travel only to verified free garages."
		elif local_status=="owned":reason="Garage is not a supported ground-level destination."
		elif local_status=="level_locked":reason="Requires driver level %d."%int(marker.get("properties",{}).get("garage_required_level",1))
		elif local_status in ["available","insufficient_funds"]:reason="Visit this garage to purchase for "+VehicleOwnership.dollars(int(marker.get("properties",{}).get("garage_price",0)))+"."
		elif local_status=="locked":reason="Complete the required event before purchasing."
		else:reason="Garage not owned. Visit it to unlock or purchase."
	elif is_instance_valid(_online) and _online.active and _online.reconnecting:reason="Reconnecting to the host."
	elif _dialog_open and not _owned_travel_open:reason="Close the current interaction first."
	elif _travel_pending:reason="Still waiting for the host. You may close the map." if Time.get_ticks_msec()-_travel_pending_at>6000 else "Checking arrival with the host..."
	elif not travel_available(player):
		reason="Stop on the ground, outside active events and pursuit."
	elif Time.get_ticks_msec()-_travel_last_at<TRAVEL_COOLDOWN_MS:
		reason="Garage travel is cooling down."
	return {"eligible":reason.is_empty(),"status":label,"reason":reason}

## Both the picker and atlas call this canonical entry point. Neither passes
## a coordinate; guest success is reported only by the authoritative host.
func request_owned_garage_travel(identity:String) -> Dictionary:
	var status:=owned_travel_status(identity)
	if not bool(status.eligible):return {"status":"rejected","reason":str(status.reason)}
	if is_instance_valid(_online) and _online.active:
		var network:=get_parent().get_node_or_null("OnlineWorld")
		if not is_instance_valid(network):return {"status":"rejected","reason":"Session unavailable."}
		if not _online.hosting:
			_travel_pending=bool(network.call("request_guest_garage_travel",identity))
			_travel_pending_identity=identity if _travel_pending else ""
			_travel_pending_at=Time.get_ticks_msec()
			return {"status":"pending" if _travel_pending else "rejected","reason":"Checking arrival with the host..." if _travel_pending else "Travel unavailable. Try again."}
		var result:Dictionary=network.call("host_garage_travel",1,identity)
		if not bool(result.get("accepted",false)):
			return {"status":"rejected","reason":str(result.get("reason","Arrival unavailable."))}
	else:
		var pose:=travel_pose(identity,player)
		if pose.is_empty():return {"status":"rejected","reason":"No safe clear paved parking spot at that garage."}
		apply_owned_travel(player,pose)
	_travel_last_at=Time.get_ticks_msec()
	return {"status":"accepted","reason":""}

func _travel_to(identity:String) -> void:
	if not _owned_travel_open or not _dialog_open:return
	var result:=request_owned_garage_travel(identity)
	if str(result.status)=="accepted":_close_travel()
	else:message.text=str(result.reason)

func guest_travel_result(accepted:bool,reason:String) -> void:
	var identity:=_travel_pending_identity
	_travel_pending_identity=""
	_travel_pending=false
	if accepted:
		_travel_last_at=Time.get_ticks_msec()
		if _owned_travel_open:_close_travel()
	elif _owned_travel_open:message.text=reason
	if not identity.is_empty():owned_travel_completed.emit(identity,accepted,reason)

func _close_travel() -> void:
	if not _dialog_open:return
	panel.visible=false
	_dialog_open=false
	if (_garage_purchase_open or _owned_travel_open) and _garage_dialog_online:
		if is_instance_valid(player):player.external_input=_garage_previous_input
	else:get_tree().paused=false
	_garage_purchase_open=false
	if _owned_travel_open:
		travel_scroll.custom_minimum_size.y=300
		panel.custom_minimum_size=Vector2(480,380)
		panel.offset_top=-210;panel.offset_bottom=210
	_owned_travel_open=false
	_garage_dialog_online=false
