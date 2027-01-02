extends Node2D
@onready var online_session: Node = get_node_or_null("/root/OnlineSession")
const VehicleScene = preload("res://scenes/vehicle.tscn")
const LivingWorldScript=preload("res://scripts/world/living_world.gd")
const GroundScript = preload("res://scripts/world/proving_ground.gd")
const CoastScript = preload("res://scripts/world/morrow_coast.gd")
const WorldPublication=preload("res://scripts/world/world_publication.gd")
const RoadElevation = preload("res://scripts/world/road_elevation.gd")
const TrafficFlowScript = preload("res://scripts/world/traffic_flow.gd")
const WorldHudScript = preload("res://scripts/world/world_map_hud.gd")
const CameraScript = preload("res://scripts/camera/driving_camera.gd")
const RainVisuals = preload("res://scripts/visual/wet_road_effects.gd")
const HudScript = preload("res://scripts/ui/driving_hud.gd")
const VehicleAwarenessScript = preload("res://scripts/ui/offscreen_vehicle_awareness.gd")
const VehicleSelectorScript = preload("res://scripts/ui/vehicle_selector.gd")
const PlayerGarageScript = preload("res://scripts/world/player_garage.gd")
const DealerWorldScript = preload("res://scripts/world/dealership_world.gd")
const DealerMenuScript = preload("res://scripts/ui/dealership_menu.gd")
const OwnershipScript = preload("res://scripts/vehicle/vehicle_ownership.gd")
const AuthoredRaceScript=preload("res://scripts/world/authored_race.gd")
const AuthoredMarkersScript=preload("res://scripts/world/authored_map_markers.gd")
const AudioScript = preload("res://scripts/audio/vehicle_audio.gd")
const AmbientAudio = preload("res://scripts/audio/ambient_audio.gd")
const NearbyVehicleAudio = preload("res://scripts/audio/nearby_vehicle_audio.gd")
const PauseMenuScript = preload("res://scripts/ui/pause_menu.gd")
const QuickUpgradesScript = preload("res://scripts/ui/quick_upgrades_overlay.gd")
const RaceResultsScript=preload("res://scripts/ui/race_results_hud.gd")
const RaceCountdownScript=preload("res://scripts/ui/race_countdown_hud.gd")
const LocalSplitScript = preload("res://scripts/ui/local_split_screen.gd")
const OnlineWorldScript = preload("res://scripts/network/online_world.gd")
const DynamicEventsScript=preload("res://scripts/world/dynamic_events.gd")
const NativeWorldEditorScript = preload("res://scripts/dev/native_world_editor.gd")
const SpeedOverlayScript = preload("res://scripts/visual/speed_overlay.gd")
const VehicleDamageServiceScript = preload("res://scripts/world/vehicle_damage_service.gd")
const PolicePursuitScript = preload("res://scripts/world/police_pursuit.gd")
const DrivingContractScript = preload("res://scripts/world/driving_contracts.gd")
static var pending_launch_mode := ""
var pause_menu
var ambient_audio: Node
var player_garage: Node2D
var dealership_world: Node2D
var dealership_menu: CanvasLayer
# Use the already-preloaded ownership class instead of relying on the
# editor's global class cache during startup on Godot 4.6.x.
var vehicle_ownership: OwnershipScript
var drag_race: Node2D
var circuit_race: Node2D
var street_race: Node2D
var extra_races: Array[Node2D]=[]
var authored_map_markers: Node2D
var progression_hud: CanvasLayer
var quick_upgrades: CanvasLayer
var race_results_hud: CanvasLayer
var race_countdown_hud: CanvasLayer
var offscreen_vehicle_awareness: Control
var local_split_screen
var online_world: Node2D
var dynamic_events: Node
var native_world_editor: CanvasLayer
var vehicle: VehicleController2D
var vehicle_damage_service: CanvasLayer
var police_pursuit: Node2D
var driving_contracts: Node2D
@export var proving_ground := false
var ground: Node2D
var living_world: Node
var custom_test_drive:=false
var map_test_drive:=false
var published_game_world:=false
var test_drive_file: String=""
var validation_drive: Node

var startup_ms:=0.0

func _ready() -> void:
	var startup_started:=Time.get_ticks_usec()
	if get_tree().has_meta("streetbound_title_launch_mode"):
		pending_launch_mode=str(get_tree().get_meta("streetbound_title_launch_mode"))
		get_tree().remove_meta("streetbound_title_launch_mode")
	# Custom-map Test Drive is a real gameplay launch, not a separate mini-game.
	# The editor compiled its map to a user:// streamed archive before entry.
	custom_test_drive=not proving_ground and (OS.has_feature("debug") or OS.has_feature("editor")) and \
		get_tree().has_meta("streetbound_test_drive_archive")
	map_test_drive=custom_test_drive or (not proving_ground and (OS.has_feature("debug") or OS.has_feature("editor")) and bool(get_tree().get_meta("streetbound_editor_test_drive",false)))
	test_drive_file=str(get_tree().get_meta("streetbound_test_drive_map","")) if custom_test_drive else ""
	if map_test_drive and is_instance_valid(online_session) and (online_session.active or online_session.joining):
		online_session.leave_session()
		pending_launch_mode=""
	ground = GroundScript.new() if proving_ground else CoastScript.new()
	if map_test_drive:ground.profile_enabled=true
	if custom_test_drive:
		ground.archive_override_path=str(get_tree().get_meta("streetbound_test_drive_archive"))
	elif not proving_ground and not map_test_drive:
		var active_world: Dictionary=WorldPublication.current()
		if bool(active_world.get("published",false)):
			ground.archive_override_path=str(active_world.archive)
	add_child(ground)
	# An invalid/missing compiled package gracefully loads the original
	# Testing Map data without changing a player's progress or map assets.
	published_game_world=not proving_ground and bool(ground.data.get("editor_published_world",false))
	var custom_game_world: bool=custom_test_drive or published_game_world
	if not proving_ground and not ground.initialization_complete:
		# Do not run a broken/partial Test Drive as the default world.
		if custom_test_drive:
			get_tree().set_meta("streetbound_test_drive_error","Custom map failed gameplay world validation.")
			call_deferred("_return_from_test_drive")
			return
		ground.set_performance_debug(true)
		_loading().finish()
		return
	if not proving_ground:
		# Read the player's real owned car, tuning and progression for parity,
		# then turn off writes before any Test Drive gameplay can earn/spend.
		vehicle_ownership = OwnershipScript.new()
		if map_test_drive:vehicle_ownership.persist_enabled=false
		if OwnershipScript.developer_mode_requested():
			vehicle_ownership.enter_developer_mode(is_instance_valid(online_session) and (online_session.active or online_session.joining))
		dynamic_events=Node.new()
		dynamic_events.set_script(DynamicEventsScript)
		dynamic_events.call("configure",ground.data,vehicle_ownership,not online_session.active or online_session.hosting)
		add_child(dynamic_events)
	vehicle = VehicleScene.instantiate()
	vehicle.position = Vector2(0, 500) if proving_ground else ground.spawn_position()
	vehicle.rotation = 0.0 if proving_ground else ground.spawn_rotation()
	vehicle.surface_provider = ground
	# Preferred garage spawn applies to offline career launch, not the
	# editor cursor or the host's authoritative friend-lobby spawn.
	var garage_spawn: Dictionary={}
	if not proving_ground and not map_test_drive and not online_session.active and not online_session.joining:
		garage_spawn=_preferred_garage_spawn()
		if not garage_spawn.is_empty():
			vehicle.position=garage_spawn.position
			vehicle.rotation=garage_spawn.rotation
	var cursor: Dictionary=get_tree().get_meta("streetbound_test_drive_cursor",{}) if map_test_drive else {}
	if get_tree().has_meta("streetbound_test_drive_cursor"):get_tree().remove_meta("streetbound_test_drive_cursor")
	var cursor_contact: Dictionary={}
	if not cursor.is_empty():
		var at: Vector2=cursor.get("position",Vector2.INF)
		var layer: int=int(cursor.get("layer",0))
		if at.is_finite() and Rect2(Vector2.ZERO,Vector2(float(ground.data.size[0]),float(ground.data.size[1]))*20.0).has_point(at) and absi(layer)<=2:
			if layer!=0:cursor_contact=ground.elevation_at(at,-1,float(layer)*6.0)
			if layer==0 or not cursor_contact.is_empty():
				vehicle.position=at
				if cursor.has("validation"):vehicle.rotation=float(cursor.get("rotation",vehicle.rotation))
	# A cursor-spawned Test Drive must have its real collision cell ready
	# before the player enters the tree, not one frame after physics starts.
	if not proving_ground and (not cursor.is_empty() or not garage_spawn.is_empty()):
		ground.stream_at(vehicle.position)
		ground._build_chunk(Vector2i((vehicle.position/20.0/float(ground.chunk_m)).floor()))
	if not proving_ground:vehicle.z_index = RoadElevation.SURFACE_VEHICLE_Z
	add_child(vehicle)
	if not cursor_contact.is_empty():vehicle.reconcile_road_contact(int(cursor_contact.road),float(cursor_contact.height_m))
	vehicle.add_to_group("player_vehicle")
	ground.vehicle = vehicle
	# The weather layer uses the active provider, so authored/published maps
	# get the same visual response without a map-specific scene.
	var rain_fx := Node2D.new()
	rain_fx.name = "WetRoadEffects"
	rain_fx.set_script(RainVisuals)
	rain_fx.world = ground
	rain_fx.focus_vehicle = vehicle
	ground.add_child(rain_fx)
	var traffic: Node2D = null
	if not proving_ground:
		# Traffic uses the same baked road curves/intersections as roads
		# and the map editor. It has no influence on the player's handling.
		traffic = Node2D.new()
		traffic.name = "AmbientTraffic"
		traffic.set_script(TrafficFlowScript)
		traffic.world = ground
		traffic.player = vehicle
		ground.add_child(traffic)
		# Unplaced stock facilities are not spawned off the edges of a custom map.
		# The vehicle menu remains usable anywhere in Test Drive.
		if not custom_game_world:
			player_garage = Node2D.new()
			player_garage.set_script(PlayerGarageScript)
			player_garage.world = ground
			player_garage.player = vehicle
			ground.add_child(player_garage)
		# Marker-only shops need the normal dealership menu, but maps with
		# neither type of shop still avoid creating the dealership system.
		var has_marker_shop: bool=false
		for entry in ground.data.get("editor_markers",[]):
			if entry is Dictionary:
				var point: Dictionary=entry.get("marker",entry)
				if str(point.get("type",""))=="dealership" and point.get("properties",{}).has("dealer_inventory"):has_marker_shop=true;break
		if not custom_game_world or has_marker_shop or not ground.data.get("editor_dealerships",[]).is_empty():
			dealership_world = Node2D.new()
			dealership_world.set_script(DealerWorldScript)
			dealership_world.world = ground
			dealership_world.player = vehicle
			ground.dealerships = dealership_world
			ground.add_child(dealership_world)
		# Authored races must use the navigation graph, not the ambient-only graph.
		# Dedicated track roads remain excluded from civilian traffic.
		var authored_definitions: Array = ground.data.get("editor_races",[])
		var race_network: RefCounted = null
		if not authored_definitions.is_empty():
			race_network = preload("res://scripts/world/traffic_network.gd").new()
			race_network.build(ground.data,true,false,true)
		for definition in authored_definitions:
			var event:=Node2D.new()
			event.set_script(AuthoredRaceScript)
			event.definition=definition;event.world=ground;event.player=vehicle
			event.network=race_network;event.economy=vehicle_ownership
			ground.add_child(event)
			extra_races.append(event)
	var camera := Camera2D.new()
	camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	camera.set_script(CameraScript)
	camera.target = vehicle
	# For older world archives, the spawn can be offset from its
	# garage building and 46m from the nearest houses. Show that neighborhood
	# before accelerating, then return to normal driver-controlled zoom.
	camera.startup_neighborhood_view = not proving_ground and not custom_game_world
	add_child(camera)
	camera.add_to_group("player_camera")
	var speed_layer := CanvasLayer.new()
	speed_layer.name = "SpeedFXLayer"
	speed_layer.layer = 1
	var overlay := Node2D.new()
	overlay.name = "SpeedOverlay"
	overlay.set_script(SpeedOverlayScript)
	overlay.vehicle = vehicle
	overlay.camera = camera
	speed_layer.add_child(overlay)
	add_child(speed_layer)
	var audio := Node.new()
	audio.set_script(AudioScript)
	audio.vehicle = vehicle
	audio.add_to_group("streetbound_player_audio")
	add_child(audio)
	ambient_audio=AmbientAudio.new()
	ambient_audio.world=ground
	ambient_audio.listener=vehicle
	ambient_audio.player_audio=audio
	add_child(ambient_audio)
	var exterior_audio := NearbyVehicleAudio.new()
	exterior_audio.listener = vehicle
	exterior_audio.player_audio = audio
	exterior_audio.acoustics_bus = ambient_audio.acoustics_bus_name
	add_child(exterior_audio)
	var hud := CanvasLayer.new()
	hud.layer = 2
	hud.set_script(HudScript)
	hud.vehicle = vehicle
	hud.economy = vehicle_ownership
	hud.camera = camera
	hud.race = drag_race
	if not proving_ground:
		var world_name: String=str(ground.data.get("name",str(WorldPublication.current().name)))
		hud.environment_title=("TEST DRIVE    /    "+world_name.to_upper()) if map_test_drive else world_name.to_upper()+"    /    OPEN ROAD"
		get_window().title="Streetbound | Test Drive" if map_test_drive else "Streetbound | "+world_name
	add_child(hud)
	if not proving_ground:
		offscreen_vehicle_awareness = Control.new()
		offscreen_vehicle_awareness.set_script(VehicleAwarenessScript)
		offscreen_vehicle_awareness.set("player",vehicle)
		offscreen_vehicle_awareness.set("camera",camera)
		offscreen_vehicle_awareness.set("traffic",traffic)
		hud.add_child(offscreen_vehicle_awareness)
	var world_hud_ref: CanvasLayer
	if not proving_ground:
		var world_hud := CanvasLayer.new()
		world_hud.layer = 3
		world_hud.set_script(WorldHudScript)
		world_hud.world = ground
		world_hud.vehicle = vehicle
		world_hud.economy=vehicle_ownership
		# Solo event menus must not start locally timed/rewarded races
		# during a shared player-hosted friend session.
		if not online_session.active:
			world_hud.races.append_array(extra_races)
		world_hud.driving_hud = hud
		add_child(world_hud)
		world_hud_ref=world_hud
	# CanvasLayer 20 is PROCESS_MODE_ALWAYS; menu controls work while paused.
	pause_menu = PauseMenuScript.new()
	pause_menu.name = "PauseMenu"
	pause_menu.vehicle_audio = audio
	pause_menu.ambient_audio = ambient_audio
	pause_menu.driving_camera = camera
	pause_menu.player_vehicle = vehicle
	pause_menu.vehicle_ownership = vehicle_ownership
	add_child(pause_menu)
	var selector := CanvasLayer.new()
	selector.set_script(VehicleSelectorScript)
	selector.player = vehicle
	selector.driving_hud = hud
	selector.pause_menu = pause_menu
	selector.garage = player_garage
	selector.allow_unrestricted_selection = proving_ground or map_test_drive
	selector.inventory = vehicle_ownership
	add_child(selector)
	pause_menu.garage_selector=selector
	selector.restore_selection()
	if not proving_ground:
		race_countdown_hud=RaceCountdownScript.new()
		race_countdown_hud.game=self;race_countdown_hud.player=vehicle
		add_child(race_countdown_hud)
		race_countdown_hud.layout_changed.connect(_keep_activity_notice_clear)
		race_results_hud=RaceResultsScript.new();add_child(race_results_hud)
		race_results_hud.card_shown.connect(_keep_activity_notice_clear)
		get_viewport().size_changed.connect(_keep_activity_notice_clear,CONNECT_DEFERRED)
	if is_instance_valid(vehicle_ownership) and not map_test_drive:
		vehicle_ownership.career_notice.connect(_career_notice)
		vehicle_ownership.parts_received.connect(_show_loot)
	if online_session.active and not proving_ground:
		online_session.set_local_car(str(vehicle_ownership.active_id),vehicle_ownership)
	if not proving_ground:
		# Accessible from anywhere, not restricted to the physical garage.
		# The live world remains visible behind a pause-safe transparent HUD.
		quick_upgrades = CanvasLayer.new()
		quick_upgrades.set_script(QuickUpgradesScript)
		quick_upgrades.economy = vehicle_ownership
		quick_upgrades.vehicle = vehicle
		add_child(quick_upgrades)
		if is_instance_valid(race_results_hud):race_results_hud.art_provider=quick_upgrades
		pause_menu.quick_upgrades = quick_upgrades
		quick_upgrades.pause_menu=pause_menu
		if is_instance_valid(pause_menu.dashboard):
			pause_menu.dashboard.upgrades = quick_upgrades
	if not proving_ground and is_instance_valid(dealership_world):
		dealership_menu = CanvasLayer.new()
		dealership_menu.set_script(DealerMenuScript)
		dealership_menu.manager = dealership_world
		dealership_menu.player = vehicle
		dealership_menu.economy = vehicle_ownership
		add_child(dealership_menu)
	if not proving_ground:
		authored_map_markers=Node2D.new()
		authored_map_markers.set_script(AuthoredMarkersScript)
		authored_map_markers.world=ground
		authored_map_markers.player=vehicle
		authored_map_markers.economy=vehicle_ownership
		authored_map_markers.selector=selector
		authored_map_markers.dealer_menu=dealership_menu
		authored_map_markers.quick_upgrades=quick_upgrades
		authored_map_markers.traffic=traffic
		authored_map_markers.map_hud=world_hud_ref
		# Keep the script's typed Array[Node2D] intact: assigning []
		# directly coerces it to an untyped Array and breaks world startup.
		authored_map_markers.races = extra_races.duplicate()
		if online_session.active:
			authored_map_markers.races.clear()
		else:
			for builtin_race in [drag_race, circuit_race, street_race]:
				if is_instance_valid(builtin_race):
					authored_map_markers.races.append(builtin_race)
		add_child(authored_map_markers)
		selector.marker_source=authored_map_markers
		if is_instance_valid(world_hud_ref):world_hud_ref.marker_source=authored_map_markers
	# Single-player only: host-authoritative multiplayer damage/police requires
	# its own synchronized state and is excluded from this first vertical slice.
	if not proving_ground and not online_session.active:
		vehicle_damage_service = CanvasLayer.new()
		vehicle_damage_service.set_script(VehicleDamageServiceScript)
		vehicle_damage_service.set("player", vehicle)
		vehicle_damage_service.set("dashboard", hud.dashboard)
		vehicle_damage_service.set("status_host", hud.status_host)
		vehicle_damage_service.set("economy", vehicle_ownership)
		vehicle_damage_service.set("garage", player_garage)
		vehicle_damage_service.set("authored_markers", authored_map_markers)
		vehicle_damage_service.set("persist_enabled", not map_test_drive and vehicle_ownership.persist_enabled)
		add_child(vehicle_damage_service)
		police_pursuit = Node2D.new()
		police_pursuit.set_script(PolicePursuitScript)
		police_pursuit.set("player", vehicle)
		police_pursuit.set("status_host", hud.status_host)
		police_pursuit.set("world", ground)
		police_pursuit.set("traffic", traffic)
		police_pursuit.set("economy", vehicle_ownership)
		police_pursuit.set("damage_service", vehicle_damage_service)
		var career_races: Array = [drag_race,circuit_race,street_race]
		career_races.append_array(extra_races)
		police_pursuit.set("street_races",career_races.filter(func(race):return is_instance_valid(race)))
		add_child(police_pursuit)
		for race in career_races:
			if not is_instance_valid(race):continue
			if race.has_method("configure_underground_career"):
				race.call("configure_underground_career",vehicle_ownership,police_pursuit)
			elif race.has_method("manages_race_heat"):
				race.set("police",police_pursuit)
		vehicle_damage_service.set("police", police_pursuit)
		authored_map_markers.set("resources", vehicle_damage_service)
		driving_contracts = Node2D.new()
		driving_contracts.set_script(DrivingContractScript)
		driving_contracts.set("player", vehicle)
		driving_contracts.set("status_host", hud.status_host)
		driving_contracts.set("world", ground)
		driving_contracts.set("economy", vehicle_ownership)
		driving_contracts.set("police", police_pursuit)
		driving_contracts.set("marker_source", authored_map_markers)
		driving_contracts.set("map_hud", world_hud_ref)
		add_child(driving_contracts)
		authored_map_markers.set("contracts", driving_contracts)
	# One world, two cars, two cameras. This manager never creates a second
	# world instance or touches the single-player career save.
	local_split_screen = CanvasLayer.new()
	local_split_screen.set_script(LocalSplitScript)
	local_split_screen.player_one = vehicle
	local_split_screen.world = ground
	local_split_screen.traffic = traffic
	local_split_screen.inventory = vehicle_ownership
	local_split_screen.main_camera = camera
	var hidden: Array[CanvasLayer] = []
	for node in get_children():
		if node is CanvasLayer and node != pause_menu:
			hidden.append(node)
	local_split_screen.hidden_layers = hidden
	var disabled: Array[Node] = []
	for system in [player_garage,dealership_world,drag_race,circuit_race,street_race,
			police_pursuit,vehicle_damage_service,driving_contracts]:
		if is_instance_valid(system):
			disabled.append(system)
	disabled.append_array(extra_races)
	local_split_screen.disabled_systems = disabled
	add_child(local_split_screen)
	if not proving_ground and not online_session.active and not cursor.has("validation"):
		# Keep validation scenarios isolated from daily traffic and weather.
		living_world=LivingWorldScript.new()
		living_world.host=self;living_world.world=ground;living_world.player=vehicle
		living_world.traffic=traffic;living_world.garage=player_garage;living_world.markers=authored_map_markers
		living_world.persist=not map_test_drive
		add_child(living_world)
	pause_menu.split_screen_requested.connect(_toggle_local_split_screen)
	pause_menu.main_menu_requested.connect(_return_to_main_menu)
	if map_test_drive:
		pause_menu.map_editor_requested.connect(_return_from_test_drive)
		pause_menu.exit_requested.connect(_return_from_test_drive)
		pause_menu.allow_quit=false
	else:
		pause_menu.map_editor_requested.connect(_open_native_map_editor)
	# This is a developer-only transition workspace. It renders the EXISTING
	# current world scene and visualizes the traffic network already built by
	# the game. Release players cannot open it, and it never writes map files.
	if not proving_ground and not map_test_drive and (OS.has_feature("debug") or OS.has_feature("editor")):
		native_world_editor = CanvasLayer.new()
		native_world_editor.set_script(NativeWorldEditorScript)
		native_world_editor.world = ground
		native_world_editor.player = vehicle
		native_world_editor.driving_camera = camera
		var ambient_traffic: Node = ground.get_node_or_null("AmbientTraffic")
		if is_instance_valid(ambient_traffic):
			native_world_editor.traffic_network = ambient_traffic.get("network")
		add_child(native_world_editor)
	# The title screen supplies one explicit launch target. Tests that
	# instantiate main.tscn directly still start in normal single-player.
	pause_menu.set_map_editor_available((is_instance_valid(native_world_editor) and not online_session.active and not online_session.joining) or map_test_drive)
	if map_test_drive:
		_add_test_drive_return_button()
		if cursor.has("validation") and not online_session.active:
			validation_drive=preload("res://scripts/dev/world_validation_drive.gd").new()
			validation_drive.host=self;validation_drive.car=vehicle;validation_drive.flow=traffic
			validation_drive.police=police_pursuit;validation_drive.spec=cursor.validation
			add_child(validation_drive)
	if online_session.active and not proving_ground and not map_test_drive:
		# Race controllers supply navigation to the host-authoritative
		# online event catalog on both bundled and published maps. Local
		# payouts must never run during a shared multiplayer session.
		var solo_events: Array = [drag_race, circuit_race, street_race]
		solo_events.append_array(extra_races)
		for solo in solo_events:
			if not is_instance_valid(solo):
				continue
			solo.set_process_unhandled_input(false)
			solo.set_physics_process(false)
			solo.hide()
			# HUD CanvasLayers are separate nodes; hiding the race world
			# marker alone does not hide their on-screen race prompts.
			for child in solo.get_children():
				if child is CanvasLayer:
					child.hide()
		online_world = Node2D.new()
		online_world.name = "OnlineWorld"
		online_world.set_script(OnlineWorldScript)
		online_world.local_vehicle = vehicle
		online_world.world = ground
		add_child(online_world)
	startup_ms=(Time.get_ticks_usec()-startup_started)/1000.0
	print("STREETBOUND STARTUP MS: ",startup_ms)
	if not pending_launch_mode.is_empty():
		call_deferred("_apply_title_launch_mode")
	else:
		if online_session.active and not online_session.hosting:
			_loading().set_stage("Synchronizing your vehicle with the host…")
			_loading().set_cancel(_cancel_initial_sync,30000)
		else:call_deferred("_finish_initial_world_load")

## Keep expensive first-use art/collision work behind the already-visible
## loading shield. No artificial wait, and no changes to network launch.
func _finish_initial_world_load() -> void:
	var overlay:=_loading()
	if overlay.busy() and not proving_ground and not online_session.active and is_instance_valid(ground) and is_instance_valid(vehicle):
		var token:int=overlay.generation
		var driving:bool=vehicle.is_physics_processing()
		vehicle.set_physics_process(false)
		while overlay.busy() and overlay.generation==token and not ground.pending.is_empty():
			overlay.set_stage("Preparing nearby roads and scenery…",token)
			await get_tree().process_frame
		vehicle.set_physics_process(driving)
		if not overlay.busy() or overlay.generation!=token:return
	_loading().scene_ready("res://scenes/main.tscn")


func _cancel_initial_sync()->void:
	online_session.leave_session("Vehicle synchronization cancelled or timed out.")

func _apply_title_launch_mode() -> void:
	var mode := pending_launch_mode
	pending_launch_mode = ""
	match mode:
		"multiplayer":
			if is_instance_valid(local_split_screen) and local_split_screen.start_split():
				pause_menu.set_split_screen_active(true)
			else:
				pause_menu.pause_game()
				pause_menu.show_split_screen_error(
					local_split_screen.warning if is_instance_valid(local_split_screen) else
					"Local split-screen is unavailable.")
		"map_editor":
			_begin_native_map_editor()
	_loading().scene_ready("res://scenes/main.tscn")


func _open_native_map_editor() -> void:
	if not is_instance_valid(native_world_editor) or online_session.active or online_session.joining or \
			(is_instance_valid(local_split_screen) and local_split_screen.active):
		return
	# The pause-menu editor uses the same isolated authoring scene as title.
	# Do not leave simulation objects running behind the editor interface.
	pause_menu.resume_game()
	_loading().change_scene("res://scenes/world_editor.tscn","Map Builder","Opening the authoring workspace…")


func _begin_native_map_editor() -> void:
	if is_instance_valid(native_world_editor):
		native_world_editor.open_editor()


func _return_to_main_menu() -> void:
	if map_test_drive:
		_return_from_test_drive()
		return
	# Restore the single player state, including its camera and HUD, before
	# destroying the gameplay scene. Career data stays in the normal save.
	if is_instance_valid(local_split_screen) and local_split_screen.active:
		local_split_screen.stop_split()
	pause_menu.resume_game()
	pending_launch_mode = ""
	if online_session.active or online_session.joining:
		online_session.leave_session()
	_loading().change_scene("res://scenes/title_menu.tscn","Returning to menu","Opening the main menu…")


func _toggle_local_split_screen() -> void:
	if online_session.active:
		pause_menu.show_split_screen_error("Leave the online session before starting local split-screen.")
		return
	if not is_instance_valid(local_split_screen):
		return
	if local_split_screen.active:
		local_split_screen.stop_split()
		pause_menu.set_split_screen_active(false)
		pause_menu.resume_game()
	elif local_split_screen.start_split():
		pause_menu.set_split_screen_active(true)
		pause_menu.resume_game()
	else:
		pause_menu.show_split_screen_error(local_split_screen.warning)


func _add_test_drive_return_button() -> void:
	# The full main HUD, menus and map remain active. Only this developer
	# shortcut distinguishes a temporary map playtest from normal gameplay.
	var layer_node:=CanvasLayer.new()
	layer_node.name="TestDriveReturn"
	layer_node.layer=4
	add_child(layer_node)
	var button:=Button.new()
	button.name="ReturnToMapEditor"
	button.text="MAP BUILDER [F6]"
	button.tooltip_text="Return to Map Builder [F6] — restore the saved draft"
	button.pressed.connect(_return_from_test_drive)
	layer_node.add_child(button)
	preload("res://scripts/ui/racing_menu_style.gd").button(button,false,14)
	get_viewport().size_changed.connect(_layout_test_drive_return)
	_layout_test_drive_return()
	# Like the other solo CanvasLayers, hide this shortcut when local
	# split-screen takes over; the existing F6 input path remains available.
	if is_instance_valid(local_split_screen):local_split_screen.hidden_layers.append(layer_node)


func _layout_test_drive_return() -> void:
	var button:=get_node_or_null("TestDriveReturn/ReturnToMapEditor") as Button
	var dock=preload("res://scripts/ui/drive_action_dock.gd")
	dock.place(button,get_viewport().get_visible_rect().size,dock.BUILDER)

func _input(event: InputEvent) -> void:
	# F6 normally opens tooling; while test driving it always returns to the
	# authoring session. Escape retains the normal pause/settings behavior.
	if not map_test_drive or not event is InputEventKey or _loading().busy():return
	var key: InputEventKey=event
	if key.pressed and not key.echo and (key.keycode==KEY_F6 or key.physical_keycode==KEY_F6):
		get_viewport().set_input_as_handled()
		call_deferred("_return_from_test_drive")


func _return_from_test_drive() -> void:
	if not map_test_drive:return
	if is_instance_valid(validation_drive):validation_drive.call("cancel")
	if is_instance_valid(ground) and bool(ground.get("initialization_complete")):
		get_tree().set_meta("streetbound_editor_performance_report",{"source_hash":str(get_tree().get_meta("streetbound_test_drive_source_hash","")),"chunk_m":float(ground.get("chunk_m")),"cells":ground.get("profile_cells").duplicate(true)})
	map_test_drive=false
	custom_test_drive=false
	if is_instance_valid(pause_menu):
		pause_menu.resume_game()
	if is_instance_valid(local_split_screen) and local_split_screen.active:
		local_split_screen.stop_split()
	get_tree().paused=false
	if not test_drive_file.is_empty():
		get_tree().set_meta("streetbound_editor_resume_map",test_drive_file)
	# The original map builder saved its camera before launching Test Drive.
	# Never write the temporary world into the production source archive.
	for marker in ["streetbound_test_drive_archive","streetbound_test_drive_map","streetbound_editor_test_drive","streetbound_test_drive_cursor","streetbound_test_drive_source_hash"]:
		if get_tree().has_meta(marker):get_tree().remove_meta(marker)
	_loading().change_scene("res://scenes/world_editor.tscn","Returning to Map Builder","Restoring the saved draft and editor view…")


## Conservative ground-road spawn. A bad/deleted property cannot strand a
## player: the compiled map's original spawn remains the fallback.
var _notice_layer:CanvasLayer
var _loot_panel:PanelContainer
var _loot_timer:Tween

func _show_loot(items:Array,held:int,excess:int)->void:
	if is_instance_valid(race_results_hud) and race_results_hud.capture_loot(items,held,excess):return
	if not is_instance_valid(quick_upgrades):return
	if is_instance_valid(_loot_timer):_loot_timer.kill()
	if is_instance_valid(_loot_panel):_loot_panel.queue_free()
	_loot_panel=PanelContainer.new()
	_loot_panel.name="EventDrops"
	quick_upgrades.add_child(_loot_panel)
	_loot_panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_loot_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_loot_panel.position=Vector2(18,146)
	var style:=StyleBoxFlat.new()
	style.bg_color=Color("#09121bef")
	style.border_color=Color("#67ded7")
	style.border_width_left=3
	style.set_content_margin_all(12.0)
	_loot_panel.add_theme_stylebox_override("panel",style)
	var rows:=VBoxContainer.new()
	rows.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_loot_panel.add_child(rows)
	var title:=Label.new()
	title.text="PARTS  +%d     /     COMPARE"%items.size()+get_node("/root/Controls").shortcut_suffix("upgrades")
	title.add_theme_font_size_override("font_size",13)
	title.mouse_filter=Control.MOUSE_FILTER_IGNORE
	rows.add_child(title)
	var current:=int(UpgradeParts.rating(vehicle.config).score)
	for item in items:
		var line:=HBoxContainer.new()
		line.mouse_filter=Control.MOUSE_FILTER_IGNORE
		rows.add_child(line)
		var art:=TextureRect.new()
		art.texture=quick_upgrades._part_icon(quick_upgrades._part_art_slot(item))
		art.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		art.modulate=quick_upgrades._part_finish(item)
		art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.custom_minimum_size=Vector2(48,44)
		art.mouse_filter=Control.MOUSE_FILTER_IGNORE
		line.add_child(art)
		var info:=Label.new()
		var comparison:=UpgradeParts.rating(quick_upgrades._candidate_config(item))
		var required:=int(RaceProgression.RARITY_THRESHOLDS[item.rarity])
		info.text="%s   %s\nRoad %+d   ·   Car LV %d"%[str(item.rarity).to_upper(),item.name,int(comparison.score)-current,required]
		info.add_theme_color_override("font_color",UpgradeParts.rarity_color(item.rarity))
		info.add_theme_font_size_override("font_size",14)
		info.mouse_filter=Control.MOUSE_FILTER_IGNORE
		line.add_child(info)
	if held>0 or excess>0 or vehicle_ownership.upgrade_inventory.size()>=2450:
		var warning:=Label.new()
		warning.text="Space left %d · Held %d"%[2500-vehicle_ownership.upgrade_inventory.size(),held]
		if excess>0:warning.text+=(" · %d in Inbox"%excess)+get_node("/root/Controls").shortcut_suffix("upgrades")
		warning.mouse_filter=Control.MOUSE_FILTER_IGNORE
		rows.add_child(warning)
	_loot_timer=create_tween()
	_loot_timer.tween_interval(5.5)
	_loot_timer.tween_property(_loot_panel,"modulate:a",0.0,.35)
	_loot_timer.tween_callback(_loot_panel.queue_free)

var _notice_tween:Tween

func _keep_activity_notice_clear()->void:
	# Escape/discovery are real separate notices. Move them below either
	# active top-center race card, and restore their ordinary position.
	if not is_instance_valid(_notice_layer):return
	var top:=108.0
	if is_instance_valid(race_countdown_hud) and race_countdown_hud.card_visible():
		top=maxf(top,race_countdown_hud.panel.position.y+race_countdown_hud.panel.size.y+8.0)
	elif is_instance_valid(race_results_hud) and race_results_hud.panel.visible:
		top=maxf(top,race_results_hud.panel.position.y+race_results_hud.panel.get_combined_minimum_size().y+8.0)
	for child in _notice_layer.get_children():
		if child is Label:
			child.offset_top=top
			child.offset_bottom=top+maxf(22.0,child.get_combined_minimum_size().y)

func _career_notice(message:String) -> void:
	if is_instance_valid(race_results_hud) and race_results_hud.capture_notice(message):return
	if is_instance_valid(_notice_tween):_notice_tween.kill()
	if is_instance_valid(_notice_layer):_notice_layer.queue_free()
	_notice_layer=CanvasLayer.new()
	_notice_layer.layer=8
	add_child(_notice_layer)
	var label:=Label.new()
	label.text=message
	label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	label.offset_top=108
	label.offset_left=-250
	label.offset_right=250
	label.add_theme_color_override("font_color",Color("#ffe088"))
	label.add_theme_constant_override("outline_size",6)
	label.add_theme_color_override("font_outline_color",Color("#10151c"))
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_notice_layer.add_child(label)
	_keep_activity_notice_clear()
	_notice_tween=create_tween()
	_notice_tween.tween_interval(2.5)
	_notice_tween.tween_property(label,"modulate:a",0.0,.45)
	_notice_tween.tween_callback(_notice_layer.queue_free)

func _preferred_garage_spawn() -> Dictionary:
	var world_id:=str(ground.data.get("editor_world_id",str(WorldPublication.current().id)))
	var marker: Dictionary=vehicle_ownership.preferred_garage(world_id,ground.data.get("editor_markers",[]))
	if marker.is_empty() or int(marker.get("properties",{}).get("road_layer",0))!=0:return {}
	var centre:=Vector2(float(marker.x),float(marker.y))
	var road: Dictionary=ground.nearest_road_at(centre*20.0,40.0)
	if road.is_empty() or float(road.road_width_m)<6.0:return {}
	var tangent: Vector2=road.tangent
	for offset in [0.0,6.0,-6.0,12.0,-12.0,18.0,-18.0]:
		var at: Vector2=road.closest_point_px+tangent*float(offset)*20.0+road.normal*float(road.road_width_m)*5.0
		var point:=at/20.0
		if point.distance_to(centre)>45.0 or not Rect2(Vector2(4,4),Vector2(float(ground.data.size[0])-8,float(ground.data.size[1])-8)).has_point(point):continue
		var nearest: Dictionary=ground.nearest_road_at(at,8.0)
		if nearest.is_empty() or int(nearest.road_id)!=int(road.road_id) or float(nearest.distance_to_center_m)>float(nearest.road_width_m)*.5-1.8:continue
		var grade: Dictionary=ground.elevation_at(at,-1,0.0)
		if not grade.is_empty() and absf(float(grade.get("height_m",0)))>.25:continue
		if str(ground.surface_at(at).get("name","")) not in ["ASPHALT","CONCRETE","GRAVEL","DIRT","SAND"]:continue
		var clear:=true
		for prop in ground.data.get("props",[]):
			if not bool(prop.get("solid",false)):continue
			var prop_point:=Vector2(float(prop.p[0]),float(prop.p[1]))
			var radius:=maxf(float(prop.get("radius",0)),Vector2(float(prop.size[0]),float(prop.size[1])).length()*.5)
			if prop_point.distance_to(point)<radius+3.5:clear=false;break
		if clear:return {"position":at,"rotation":tangent.angle()+PI*.5}
	return {}

const LoadingScreen=preload("res://scripts/ui/loading_overlay.gd")
func _loading()->LoadingScreen:
	return get_node("/root/LoadingOverlay") as LoadingScreen
