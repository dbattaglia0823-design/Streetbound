extends Node2D
## Single-player physical police pursuit. Police NEVER teleport during a chase,
## receive engine/grip boosts, or spawn ahead in the driver's travel corridor.
## Multiplayer host-authoritative officers remain a separate future feature.
signal busted(reason: String)
signal escaped
signal clean_escape(heat:int)
const Gameplay=preload("res://scripts/world/authored_gameplay_controls.gd")
const PPM := 20.0
const HudStyle = preload("res://scripts/ui/driving_hud.gd")
const VehicleScene = preload("res://scenes/vehicle.tscn")
const DriverScript = preload("res://scripts/world/race_ai_driver.gd")
const PlannerScript = preload("res://scripts/world/road_route_planner.gd")
const PoliceRoadNetwork = preload("res://scripts/world/traffic_network.gd")
const DrivingStyle=preload("res://scripts/world/driver_lane_variation.gd")
const LaneGeometry=preload("res://scripts/world/traffic_lane_geometry.gd")
const WheelsScript=preload("res://scripts/visual/steerable_wheels.gd")
const Containment = preload("res://scripts/world/police_containment.gd")
const Tactics = preload("res://scripts/world/police_tactics.gd")
const DamageState = preload("res://scripts/vehicle/vehicle_damage.gd")
const DamageSmoke = preload("res://scripts/visual/engine_damage_smoke.gd")
const VehicleCatalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const EmergencyEffects = preload("res://scripts/visual/police_emergency_effects.gd")
const REPLACEMENT_DELAY := 40.0
const PATROL_ASSIST_M := 140.0
const POLICE_CATALOG_PATH := "res://data/police_vehicle_catalog.json"
static var _police_models: Array[Dictionary] = []
static var _responder_art_prepared:=false
const ROUTE_INTERVAL := 0.75
const LOCAL_PURSUIT_M := 65.0
const LOCAL_SEARCH_M := 40.0
const SEARCH_SWEEP_INTERVAL := 4.5
const DISPATCH_RETRY_SECONDS := 3.0
const DISPATCH_TIMEOUT_SECONDS := 18.0
const BLOCK_REEVALUATE_M := 100.0
var player: VehicleController2D
var world: Node2D
var traffic: Node2D
var economy: Object
var damage_service: CanvasLayer
var street_races: Array = []
var wanted_level := 0
var units: Array[Dictionary] = []
var planner: RefCounted
var route_clock := 0.0
var next_unit := 0
var search_clock := 0.0
var dispatch_clock := 0.0
var dispatch_retry_clock := 0.0
var lost_sight_clock := 0.0
var search_round := 0
var phase := "clear"
var last_seen_position_m := Vector2.ZERO
var last_seen_velocity_mps := Vector2.ZERO
var last_seen_heading := Vector2.UP
var last_seen_road_layer := 0
var roadblock_position_m := Vector2.INF
var roadblock_reference_m := Vector2.INF
var confirmed_block_sight_seconds := 0.0
var containment_seconds := 0.0
var arrest_seconds := 0.0
var arrest_panel: PanelContainer
var arrest_label: Label
var arrest_meter: ProgressBar
var last_arrest_fee := 0
var bust_timer := 0.0
var bust_reason := ""
var race_active_ids: Dictionary = {}
var message := ""
var message_timer := 0.0
var readout: Label
var status_host: VBoxContainer
var pursuit_panel: PanelContainer
var wanted_stars: Label
var pursuit_meter: ProgressBar
var replacement_timers: Array[float] = []
var reinforcement_clock := 0.0
var _unit_serial := 0
var shared_session := false
var pit_cooldown := 0.0
# Pending dispatch work uses the same legal spawn candidates and model
# ordering as before, but no more than one new responder per rendered frame.
var _dispatch_pending:=false
var _dispatch_options:Array[Dictionary]=[]
var _dispatch_models:Array[Dictionary]=[]
var _dispatch_model_index:=0
var _dispatch_frame:=-1


func _ready() -> void:
	name = "PolicePursuit"
	add_to_group("streetbound_police")
	if not is_instance_valid(player) or not is_instance_valid(world) or not is_instance_valid(traffic):
		return
	planner = PlannerScript.new()
	var archive: Dictionary=world.get("data")
	var route_network: RefCounted=traffic.get("network")
	# Keep ordinary traffic out of alleys without blinding the pursuit planner.
	# Reuse the existing network when no alley exists to avoid extra build work.
	if archive.get("roads",[]).any(func(r: Dictionary)->bool:return str(r.get("kind",""))=="alley"):
		route_network=PoliceRoadNetwork.new()
		route_network.build(archive,false,true)
	planner.call("setup",route_network,archive)
	prepare_responder_art()
	player.vehicle_reset.connect(_on_player_reset)
	if not shared_session:
		player.police_collision_target.connect(_on_player_police_collision, CONNECT_DEFERRED)
	# OnlineWorld presents the target-specific network HUD, not a duplicate solo card.
	if not shared_session:
		var parent: Node = status_host
		if not is_instance_valid(parent):
			var layer := CanvasLayer.new()
			layer.layer = 5
			add_child(layer)
			parent = layer
		pursuit_panel = HudStyle.status_card(parent,Color("#ed796c"))
		if not is_instance_valid(status_host):
			pursuit_panel.position = Vector2(16,16)
		var col := VBoxContainer.new()
		pursuit_panel.add_child(col)
		HudStyle.status_text(col,"POLICE PURSUIT",11,Color("#ed796c"))
		wanted_stars = HudStyle.status_text(col,"",22,Color("#ed796c"))
		readout = HudStyle.status_text(col,"",13,Color("#eaf2e8"))
		pursuit_meter = HudStyle.status_bar(col,Color("#ed796c"))
		var arrest_canvas := CanvasLayer.new()
		arrest_canvas.layer = 9
		add_child(arrest_canvas)
		arrest_panel = HudStyle.status_card(arrest_canvas,Color("#ed796c"))
		arrest_panel.name = "ArrestProgress"
		arrest_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		arrest_panel.offset_left = -165.0
		arrest_panel.offset_right = 165.0
		arrest_panel.offset_top = 84.0
		arrest_panel.offset_bottom = 150.0
		var arrest_col := VBoxContainer.new()
		arrest_panel.add_child(arrest_col)
		arrest_label = HudStyle.status_text(arrest_col,"ARRESTING",18,Color("#ff8b7a"))
		arrest_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		arrest_meter = HudStyle.status_bar(arrest_col,Color("#ed796c"))
		arrest_meter.custom_minimum_size.y = 10.0
	# Heat originates from race and crime controllers; no player debug shortcut.

func set_shared_target(target: VehicleController2D) -> bool:
	if not shared_session or wanted_level > 0 or not is_instance_valid(target):
		return false
	if is_instance_valid(player) and player.vehicle_reset.is_connected(_on_player_reset):
		player.vehicle_reset.disconnect(_on_player_reset)
	player = target
	player.vehicle_reset.connect(_on_player_reset)
	return true

func _on_player_police_collision(closing_speed_mps: float, collider_id: int = 0) -> void:
	if shared_session or bust_timer > 0.0 or not is_physics_processing():
		return
	if not is_finite(closing_speed_mps) or closing_speed_mps < VehicleController2D.POLICE_CRASH_THRESHOLD_MPS:
		return
	var struck: Node2D = instance_from_id(collider_id) as Node2D if is_instance_id_valid(collider_id) else null
	if wanted_level > 0:
		# A fresh confirmed contact may recruit a patrol even during search;
		# it never raises heat or creates more units than the existing cap.
		if is_instance_valid(struck) and struck.is_in_group("police_patrol"):
			_update_search_state(0.0,true)
			_try_recruit_patrol(struck,true)
		return
	if start_pursuit(1,struck):
		message = "POLICE VEHICLE COLLISION"
		message_timer = 3.0

func _on_player_reset() -> void:
	# Reset cannot erase an active pursuit or repair the suspect's car.
	if wanted_level > 0 and bust_timer <= 0.0:
		_bust("VEHICLE RESET DURING PURSUIT")

func _race_trigger() -> void:
	# Each street-race run may alert dispatch once, not once per frame.
	for race in street_races:
		if not is_instance_valid(race):
			continue
		var identity: int = race.get_instance_id()
		var running: bool = str(race.get("state")) == "running"
		if not running:
			race_active_ids.erase(identity)
			continue
		if race_active_ids.has(identity):
			continue
		race_active_ids[identity] = true
		# The race director alone declares heat. Ordinary sanctioned
		# races are not criminal merely because their course uses streets.
		continue

func _travel_heading() -> Vector2:
	if player.linear_velocity.length() > 3.0:
		return player.linear_velocity.normalized()
	return Vector2.UP.rotated(player.rotation)

func _camera_sees(position_px: Vector2) -> bool:
	if is_instance_valid(traffic) and traffic.has_method("_visible_to_any_player") and traffic.call("_visible_to_any_player", position_px):
		return true
	var camera: Camera2D = get_viewport().get_camera_2d()
	if camera == null:
		return false
	var center := camera.get_screen_center_position()
	var viewport_px := get_viewport().get_visible_rect().size
	var zoom_x := maxf(0.01,absf(camera.zoom.x))
	var zoom_y := maxf(0.01,absf(camera.zoom.y))
	var delta := position_px - center
	# Conservative margin: never pop cruisers into or just outside the view.
	return absf(delta.x) <= viewport_px.x / (zoom_x * 2.0) + PPM * 12.0 and \
		absf(delta.y) <= viewport_px.y / (zoom_y * 2.0) + PPM * 12.0

func _space_is_free(position_px: Vector2) -> bool:
	# Check physical occupancy on both world and vehicle collision layers.
	# A visually drivable lane may still hold a building or another car.
	var shape := CircleShape2D.new()
	shape.radius = PPM * 3.0
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, position_px)
	query.collision_mask = 3
	query.collide_with_areas = false
	query.exclude = [player.get_rid()]
	if not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
		return false
	for node in get_tree().get_nodes_in_group("traffic_vehicle"):
		if node is Node2D and (node as Node2D).global_position.distance_to(position_px) < PPM * 18.0:
			return false
	return true

func _spawn_candidates() -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	if not is_instance_valid(player) or not is_instance_valid(traffic):
		return options
	var network: RefCounted = traffic.get("network")
	if network == null:
		return options
	var edges: Array = network.get("edges")
	var origin_m := player.global_position / PPM
	var direction := _travel_heading()
	var nearby: Array = network.call("nearby_edges", player.global_position, 260.0)
	for raw_id in nearby:
		var edge_id := int(raw_id)
		if edge_id < 0 or edge_id >= edges.size():
			continue
		var edge: Dictionary = edges[edge_id]
		if bool(edge.get("connector",false)) or not bool(edge.get("through_route",true)):
			continue
		var length_px := float(edge.get("length_px",0.0))
		if length_px < PPM * 24.0:
			continue
		for fraction in [0.27,0.50,0.73]:
			var sample: Dictionary = network.call("point_on_edge", edge_id, length_px * fraction)
			if absf(float(sample.get("height_m",0.0)))>.05:continue
			var point_px: Vector2 = sample.get("position", Vector2.INF)
			if not point_px.is_finite() or _camera_sees(point_px):
				continue
			var point_m := point_px / PPM
			var unused: Array[Vector2] = []
			if not Tactics.safe_spawn(point_m, origin_m, direction, unused):
				continue
			if is_instance_valid(world) and world.has_method("surface_at") and \
					str(world.call("surface_at",point_px).get("name","")) != "ASPHALT":
				continue
			if not _space_is_free(point_px):
				continue
			var behind := (point_m-origin_m).normalized().dot(direction)
			options.append({"position":point_px,"position_m":point_m,
				"heading":sample.get("tangent",Vector2.UP),
				"score":absf(origin_m.distance_to(point_m)-175.0)+maxf(0.0,behind+0.3)*45.0})
	options.sort_custom(func(a: Dictionary,b: Dictionary)->bool:
		return float(a["score"])<float(b["score"]))
	return options

func _roadblock_candidates() -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	var network: RefCounted = traffic.get("network")
	if network == null:
		return candidates
	var edges: Array = network.get("edges")
	var nearby: Array = network.call("nearby_edges",last_seen_position_m*PPM,210.0)
	for raw_id in nearby:
		var edge_id := int(raw_id)
		if edge_id < 0 or edge_id >= edges.size():
			continue
		var edge: Dictionary=edges[edge_id]
		if bool(edge.get("connector",false)) or not bool(edge.get("through_route",true)):
			continue
		if absf(float(edge.get("start_height_m",0.0)))>.05 or absf(float(edge.get("end_height_m",0.0)))>.05:continue
		var length_px := float(edge.get("length_px",0.0))
		if length_px < PPM * 22.0:
			continue
		for fraction in [0.25,0.5,0.75]:
			var sample: Dictionary=network.call("point_on_edge",edge_id,length_px*fraction)
			if absf(float(sample.get("height_m",0.0)))>.05:continue
			var point_px: Vector2=sample.get("position",Vector2.INF)
			if point_px.is_finite():
				candidates.append({"position_m":point_px/PPM,"edge_id":edge_id})
	return candidates

func _clear_blocking_target()->void:
	roadblock_position_m=Vector2.INF
	roadblock_reference_m=Vector2.INF
	for i in units.size():
		if str(units[i].get("role",""))=="roadblock":
			units[i].blocking=false;next_unit=i;route_clock=0.0

func _choose_roadblock() -> void:
	var previous:=roadblock_position_m
	if not Tactics.blockade_ready(wanted_level,confirmed_block_sight_seconds) or last_seen_road_layer!=0:
		_clear_blocking_target()
		return
	roadblock_reference_m = last_seen_position_m
	roadblock_position_m = Vector2.INF
	var chosen: Dictionary=Tactics.roadblock_candidate(_roadblock_candidates(),
		last_seen_position_m,last_seen_heading)
	if not chosen.is_empty():
		roadblock_position_m = chosen["position_m"]
	if previous!=roadblock_position_m:
		# Moving the existing assignment must release a physically parked car,
		# otherwise its early route-refresh brake would keep it here forever.
		for i in units.size():
			if units[i].role=="roadblock":
				units[i].blocking=false;next_unit=i;route_clock=0.0
		_rebalance_blocker()

func _rebalance_blocker()->void:
	# Only on a new assignment or a real reinforcement opportunity. At most
	# the existing ten actors are inspected; no extra spawn or global query.
	if not roadblock_position_m.is_finite() or units.size()<4:return
	var assigned:=-1
	var best:=-1
	var best_distance:=INF
	var assigned_distance:=INF
	for i in units.size():
		var entry:Dictionary=units[i]
		var officer:Variant=entry.get("car")
		var role:String=entry.role
		if role=="roadblock":
			assigned=i
			if bool(entry.get("blocking",false)):return
		if not is_instance_valid(officer) or not officer is VehicleController2D or officer.damage_drive_fraction<=0.0 or officer.road_layer!=0 or absf(officer.elevation_m)>.1:continue
		var distance:float=officer.global_position.distance_to(roadblock_position_m*PPM)/PPM
		if role=="roadblock":assigned_distance=distance
		elif role in ["intercept","flank_left","flank_right"] and distance<best_distance:
			best_distance=distance;best=i
	if assigned<0 or best<0 or best_distance+Tactics.BLOCKER_REASSIGN_MARGIN_M>=assigned_distance:return
	# Preserve the exact role count: a nearby existing eligible officer may
	# take the existing role; the previous one resumes that officer's role.
	units[assigned].role=units[best].role
	units[assigned].blocking=false
	units[best].role="roadblock"
	units[best].blocking=false
	_refresh_unit_route(assigned)
	next_unit=best;route_clock=0.0

## Police-only roster; never added to dealership or player saves.
static func vehicle_pool(level: int) -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	if level <= 0:
		return pool
	if _police_models.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(POLICE_CATALOG_PATH))
		if parsed is Dictionary:
			for model in parsed.get("vehicles", []):
				if model is Dictionary:
					_police_models.append(model)
	for model in _police_models:
		if int(model["min_wanted"]) <= level:
			pool.append(model.duplicate(true))
	return pool

## Prefer one newly unlocked responder, then sample the cumulative fleet
## without replacement. At levels 4 and 5 the first responder is armored.
static func response_order(level: int) -> Array[Dictionary]:
	var pool := vehicle_pool(level)
	pool.shuffle()
	var newest := mini(level, 4)
	for index in pool.size():
		if int(pool[index]["min_wanted"]) == newest:
			var priority: Dictionary = pool.pop_at(index)
			pool.push_front(priority)
			break
	return pool

# Prepare the fixed seven-model police fleet and exact wheel measurements
# behind the ordinary loading overlay, never during the first pursuit.
static func prepare_responder_art()->void:
	if _responder_art_prepared:return
	for model in vehicle_pool(5):
		var appearance:=VehicleCatalog.prepare_appearance(model,true)
		if appearance!=null:WheelsScript.prepare_profile(appearance)
	EmergencyEffects._stream()
	_responder_art_prepared=true

static func apply_police_model(car: VehicleController2D, model: Dictionary) -> bool:
	if model.is_empty() or not ResourceLoader.exists(str(model["texture"]), "Texture2D"):
		return false
	if not VehicleCatalog.select(car, model):
		return false
	# The armored artwork already contains tires; don't draw a second set.
	var wheels := car.get_node_or_null("Art/Wheels") as Node2D
	if wheels != null:
		wheels.visible = not bool(model.get("baked_wheels", false))
	return true

func active_limit() -> int:
	var base:=int(Tactics.profile(wanted_level)["units"]) if wanted_level > 0 else 0
	if base==0 or not is_instance_valid(world) or not is_instance_valid(player):return base
	var data: Variant=world.get("data")
	if not data is Dictionary:return base
	var z:=Gameplay.zone(data,player.global_position/PPM)
	return base if z.is_empty() else clampi(roundi(float(base)*float(z.get("response",100))/100.0),1,maxi(base,8))

func available_slots() -> int:
	return maxi(0, active_limit() - units.size() - replacement_timers.size())

func _advance_replacements(dt: float) -> void:
	for index in range(replacement_timers.size()-1,-1,-1):
		replacement_timers[index] -= dt
		if replacement_timers[index] <= 0.0:
			replacement_timers.remove_at(index)

func _remove_destroyed_units() -> void:
	for index in range(units.size()-1,-1,-1):
		var entry: Dictionary = units[index]
		var car: VehicleController2D = entry["car"]
		if is_instance_valid(car) and not entry["damage"].call("is_disabled"):
			continue
		if is_instance_valid(entry["driver"]):
			entry["driver"].queue_free()
		if is_instance_valid(car):
			car.queue_free()
		units.remove_at(index)
		replacement_timers.append(REPLACEMENT_DELAY)
	if not units.is_empty():
		next_unit = posmod(next_unit, units.size())

func _attach_responder(model: Dictionary, pose: Transform2D, speed_mps: float = 0.0) -> bool:
	var car := VehicleScene.instantiate() as VehicleController2D
	if car == null:
		return false
	car.name = "PoliceUnit%d" % _unit_serial
	_unit_serial += 1
	car.external_input = true
	car.surface_provider = world
	car.collision_layer = 1
	car.collision_mask = 7 if shared_session else 3
	car.transform = pose
	car.z_index = 8
	car.add_to_group("police_vehicle")
	add_child(car)
	if not apply_police_model(car, model):
		remove_child(car)
		car.queue_free()
		return false
	car.linear_velocity = Vector2.UP.rotated(car.rotation) * speed_mps
	car.velocity = car.linear_velocity * PPM
	car.longitudinal_speed = speed_mps
	var health = DamageState.new()
	health.max_health_points = car.config.max_health_points
	var smoke := Node2D.new()
	smoke.set_script(DamageSmoke)
	smoke.set("vehicle", car)
	car.add_child(smoke)
	car.damage_contact.connect(_on_officer_impact.bind(car, health, smoke))
	EmergencyEffects.attach(car, model)
	var profile: Dictionary = Tactics.profile(wanted_level)
	var ai := Node.new()
	ai.set_script(DriverScript)
	var style:=DrivingStyle.profile(_unit_serial)
	ai.set("reaction_seconds",.16+.025*float(posmod(_unit_serial,6)))
	ai.set("pursuit_mode",true)
	ai.set("throttle_limit",float(profile["throttle"])*float(style.pace))
	ai.set("cruise_speed_mps",float(profile["cruise_mps"]))
	add_child(ai)
	var role := Tactics.role(units.size(), wanted_level)
	if wanted_level >= 3:
		var has_block := false
		for entry in units:
			if entry["role"] == "roadblock":
				has_block = true
		if units.size() >= 3 and not has_block:
			role = "roadblock"
		elif role == "roadblock" and has_block:
			role = "intercept"
	units.append({"car":car,"driver":ai,"role":role,"blocking":false,
		"damage":health,"model_id":model["id"],"serial":_unit_serial,"driver_style":style})
	_refresh_unit_route(units.size()-1)
	return true

func _try_recruit_patrol(node: Node2D, direct_contact: bool = false) -> bool:
	if available_slots() <= 0 or not is_instance_valid(traffic) or not traffic.has_method("has_patrol") or not is_inside_tree():
		return false
	if not is_instance_valid(node) or node.is_queued_for_deletion() or not traffic.call("has_patrol",node):
		return false
	var patrol := node as CharacterBody2D
	if patrol == null:
		return false
	var model: Dictionary = patrol.get("patrol_model")
	if model.is_empty() or bool(patrol.call("patrol_disabled")):
		return false
	# A directly struck officer has witnessed the offence. Neither impact
	# recovery nor its model's reinforcement tier may prevent it responding.
	# Uninvolved officers still use normal visibility and tier restrictions.
	if not direct_contact:
		if bool(patrol.get("recovering")) or int(model["min_wanted"]) > wanted_level:
			return false
		var distance_m := patrol.global_position.distance_to(player.global_position)/PPM
		if distance_m > PATROL_ASSIST_M or absf(float(patrol.get_meta("traffic_height_m",0.0)))>.05:
			return false
		var excluded: Array[RID] = [player.get_rid(), patrol.get_rid()]
		var ray := PhysicsRayQueryParameters2D.create(patrol.global_position, player.global_position, 1, excluded)
		var visible_now := absf(player.elevation_m)<2.4 and get_world_2d().direct_space_state.intersect_ray(ray).is_empty()
		if not visible_now and (phase != "chase" or patrol.global_position.distance_to(last_seen_position_m*PPM) > 65.0*PPM):
			return false
	var pose: Transform2D = patrol.global_transform
	var speed := float(patrol.get("motion_speed_mps"))
	var recoil: Vector2 = patrol.get("recovery_velocity")
	if not _attach_responder(model,global_transform.affine_inverse()*pose,speed):
		return false
	# Maintain the post-impact pose and momentum. Remove the ambient agent
	# immediately so lane recovery cannot move it or leave a duplicate body.
	var responder: VehicleController2D=units[-1]["car"]
	# A patrol promoted while on a ramp must retain its physical road band.
	var patrol_road := int(patrol.get("_grade_road"))
	var patrol_height := float(patrol.get_meta("traffic_height_m",0.0))
	if patrol_road>=0:
		responder.reconcile_road_contact(patrol_road,patrol_height)
	var state: RefCounted = units[-1]["damage"]
	var prior: RefCounted = patrol.get("patrol_damage")
	if prior!=null:
		state.set("integrity",prior.get("integrity"))
		state.set("last_impact_at",prior.get("last_impact_at"))
		responder.damage_drive_fraction = float(state.call("drive_fraction"))
		var smoke := responder.get_node_or_null("EngineDamageSmoke")
		if smoke!=null:smoke.call("set_health_percentage",state.call("health_percentage"))
	responder.linear_velocity=(Vector2.UP.rotated(pose.get_rotation())*speed+recoil/PPM).limit_length(35.0)
	responder.velocity=responder.linear_velocity*PPM
	responder.longitudinal_speed=responder.linear_velocity.dot(Vector2.UP.rotated(pose.get_rotation()))
	responder.lateral_speed=responder.linear_velocity.dot(Vector2.RIGHT.rotated(pose.get_rotation()))
	traffic.call("release_patrol",patrol)
	return true

# One recruited patrol (itself a physical responder creation) consumes the
# same dispatch budget. A directly struck patrol is still promoted immediately.
func _recruit_patrols() -> bool:
	if not is_instance_valid(traffic) or not is_inside_tree():return false
	for node in get_tree().get_nodes_in_group("police_patrol"):
		if available_slots()<=0:break
		if node is Node2D and _try_recruit_patrol(node):return true
	return false

func _clear_dispatch()->void:
	_dispatch_pending=false
	_dispatch_options.clear()
	_dispatch_models.clear()
	_dispatch_model_index=0

func _request_response(immediate:bool=true)->void:
	if available_slots()<=0:return
	if not _dispatch_pending:
		_clear_dispatch()
		_dispatch_pending=true
	if immediate:_dispatch_step()

func _dispatch_step()->void:
	if not _dispatch_pending:return
	if available_slots()<=0 or phase not in ["chase","dispatch"]:
		_clear_dispatch();return
	# Even if physics catches up several ticks in one rendered frame, the
	# heavy responder setup cannot collapse into a single large CPU spike.
	var frame:=Engine.get_process_frames()
	if frame==_dispatch_frame:return
	_dispatch_frame=frame
	var attached:=_recruit_patrols()
	if not attached:attached=_spawn_units()
	if attached:
		if phase=="dispatch":
			phase="chase";lost_sight_clock=0.0
		_rebalance_blocker()
	if available_slots()<=0 or (not attached and _dispatch_options.is_empty()):
		_clear_dispatch()

func _spawn_units() -> bool:
	if available_slots()<=0:return false
	if _dispatch_models.is_empty():
		_dispatch_options=_spawn_candidates()
		_dispatch_models=response_order(wanted_level)
		_dispatch_model_index=0
	if _dispatch_models.is_empty():return false
	var selected:Array[Vector2]=[]
	for entry in units:
		if is_instance_valid(entry.car):selected.append(entry.car.global_position/PPM)
	while not _dispatch_options.is_empty():
		var option:Dictionary=_dispatch_options.pop_front()
		var position_m:Vector2=option.position_m
		var position_px:Vector2=option.position
		# Candidate data may be a frame old. Re-check the physical space,
		# visibility and direction against the current player/traffic before
		# attaching, with the original separation and grade safety intact.
		if not Tactics.safe_spawn(position_m,player.global_position/PPM,_travel_heading(),selected) or _camera_sees(position_px) or not _space_is_free(position_px):continue
		var model:Dictionary=_dispatch_models[_dispatch_model_index%_dispatch_models.size()]
		_dispatch_model_index+=1
		var pose:=Transform2D(Vector2.UP.angle_to(Vector2(option.heading)),position_px)
		if _attach_responder(model,pose):return true
	return false


func _on_officer_impact(speed_mps: float, _contact: Vector2, _normal: Vector2,
		_velocity: Vector2, car: VehicleController2D, health: RefCounted, smoke: Node2D) -> void:
	if not is_instance_valid(car):
		return
	var applied: float = health.call("register_impact", speed_mps, Time.get_ticks_msec() / 1000.0)
	if applied <= 0.0:
		return
	car.damage_drive_fraction = float(health.call("drive_fraction"))
	if is_instance_valid(smoke):
		smoke.call("set_health_percentage", health.call("health_percentage"))
	DamageState.show_damage_number(car, applied, true, _contact)

## A local approach is only allowed on the same elevation and through a
## car-width clear corridor. Buildings/traffic still collide normally.
func _local_corridor_clear(car: VehicleController2D, goal_m: Vector2, goal_layer: int) -> bool:
	if car.road_layer!=goal_layer or not goal_m.is_finite():
		return false
	var goal_px:=goal_m*PPM
	var delta:=goal_px-car.global_position
	if delta.length()>LOCAL_PURSUIT_M*PPM:
		return false
	if delta.length_squared()<1.0:
		return true
	# Use directed lane routes on graded roads. A direct chase chord can
	# leave the curved pavement at a portal even when a ray is unobstructed.
	if car.road_contact_id()>=0 or goal_layer!=0:
		return false
	var side:=delta.normalized().orthogonal()*PPM*1.15
	var excluded: Array[RID]=[car.get_rid()]
	if is_instance_valid(player):
		excluded.append(player.get_rid())
	for offset in [Vector2.ZERO,side,-side]:
		var ray:=PhysicsRayQueryParameters2D.create(car.global_position+offset,goal_px+offset,car.collision_mask,excluded)
		if not get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
			return false
	return true


# Preserve the route planner's directed edges, exact endpoints, connectors,
# elevation profile, and lane allocation. Sample extra points only within
# long eligible road spans; a stable physical-station bias survives refresh.
func _styled_route(entry:Dictionary,route:Dictionary)->PackedVector2Array:
	var original:=PackedVector2Array()
	for point in route.get("points_m",PackedVector2Array()):original.append(point*PPM)
	var style:Dictionary=entry.get("driver_style",{})
	var car:VehicleController2D=entry.car
	var graph:RefCounted=planner.get("network")
	var spans:Array=route.get("spans",[])
	if style.is_empty() or graph==null or spans.is_empty() or original.size()<2:return original
	var shape_node:=car.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var capsule:=shape_node.shape as CapsuleShape2D if shape_node!=null else null
	if capsule==null:return original
	var result:=PackedVector2Array()
	var archive:Dictionary=world.data
	for span_index in spans.size():
		var span:Dictionary=spans[span_index]
		var id:=int(span.edge)
		var edge:Dictionary=graph.edges[id]
		var begin:=float(span.begin);var end:=float(span.end)
		if bool(edge.connector) or bool(edge.get("grade_road",false)) or str(edge.get("kind","")) not in ["local","arterial","highway","rural","mountain"]:
			for point in LaneGeometry.slice_path(edge.points,edge.stations,begin,end):
				if result.is_empty() or result[-1].distance_to(point)>.20:result.append(point)
			continue
		var road:Dictionary=archive.roads[int(edge.road)]
		if str(road.get("surface",""))!="ASPHALT":
			for point in LaneGeometry.slice_path(edge.points,edge.stations,begin,end):
				if result.is_empty() or result[-1].distance_to(point)>.20:result.append(point)
			continue
		var width:=float(LaneGeometry.layout(road).width)
		var stations:=PackedFloat64Array([begin,end])
		for station in edge.stations:
			if station>begin and station<end:stations.append(station)
		# Long straight source segments need intermediate, station-stable
		# samples so distinct drivers are visible without random jitter.
		var at:=ceilf(begin/(PPM*9.0))*(PPM*9.0)
		while at<end:
			if at>begin:stations.append(at)
			at+=PPM*9.0
		stations.sort()
		for station in stations:
			var sample:Dictionary=graph.point_on_edge(id,station)
			var base:Vector2=sample.position
			var gain:=1.0
			if span_index==0:gain*=smoothstep(0.0,PPM*10.0,station-begin)
			if span_index==spans.size()-1:gain*=smoothstep(0.0,PPM*14.0,end-station)
			sample=DrivingStyle.apply(sample,edge,station,width,capsule.radius,style,gain)
			var point:Vector2=sample.position
			# Validate the modified portion of the approaching corridor in
			# actual streamed physics. If a prop or oncoming body denies it,
			# fall back to the original lawful route, never invent side paths.
			if point.distance_squared_to(base)>.01 and point.distance_squared_to(car.global_position)<pow(PPM*75.0,2):
				var tangent:Vector2=sample.tangent
				var side:=Vector2(-tangent.y,tangent.x)*(capsule.radius+.12*PPM)
				for side_offset in [Vector2.ZERO,side,-side]:
					if str(world.surface_at(point+side_offset).get("name",""))!="ASPHALT":return original
					if not result.is_empty():
						var exclude:Array[RID]=[car.get_rid()]
						if is_instance_valid(player):exclude.append(player.get_rid())
						var query:=PhysicsRayQueryParameters2D.create(result[-1]+side_offset,point+side_offset,car.collision_mask,exclude)
						if not get_world_2d().direct_space_state.intersect_ray(query).is_empty():return original
			if result.is_empty() or result[-1].distance_to(point)>.20:result.append(point)
	return result if result.size()>=2 else original


func _refresh_unit_route(index: int) -> void:
	if planner == null or index < 0 or index >= units.size():
		return
	var entry: Dictionary = units[index]
	var car: VehicleController2D = entry["car"]
	var driver: Node = entry["driver"]
	if not is_instance_valid(car) or not is_instance_valid(driver):
		return
	if car.damage_drive_fraction <= 0.0 or bool(entry.get("blocking",false)):
		driver.call("stop")
		car.command = Vector4(0.0,1.0,0.0,0.0)
		return
	var role_name := str(entry.get("role","pursuer"))
	var approach_distance_m := car.global_position.distance_to(last_seen_position_m*PPM)/PPM
	var boxing := phase=="chase" and wanted_level>=3 and role_name!="roadblock" and \
		last_seen_velocity_mps.length()<5.0 and approach_distance_m<28.0
	var profile: Dictionary=Tactics.profile(wanted_level)
	# Search and box-in are careful low-speed maneuvers. Never boost engines.
	driver.set("cruise_speed_mps",5.5 if boxing else \
		(13.0 if phase=="search" else float(profile["cruise_mps"])*sqrt(clampf(car.surface_grip,.48,1.0))))
	var goal_m := last_seen_position_m
	var goal_layer := last_seen_road_layer
	driver.set("pit_target", null)
	driver.set("pursuit_target_velocity",last_seen_velocity_mps if phase=="chase" and lost_sight_clock<=0.0 and not boxing and role_name!="roadblock" else Vector2.ZERO)
	if car.has_meta("police_pit_target"):
		car.remove_meta("police_pit_target")
	if role_name == "pit" and phase == "chase" and absf(car.elevation_m-player.elevation_m)<1.2 and Tactics.pit_allowed(wanted_level, lost_sight_clock <= 0.0, approach_distance_m, last_seen_velocity_mps.length(), pit_cooldown):
		driver.set("pit_target", player)
		car.set_meta("police_pit_target", player.get_instance_id())
		car.set_meta("police_pit_owner", self)
	if boxing:
		goal_m=Tactics.containment_target(last_seen_position_m,last_seen_heading,role_name)
	elif phase == "search":
		goal_m = Tactics.search_target(last_seen_position_m,last_seen_heading,index,search_round)
	elif str(entry.get("role","pursuer"))=="roadblock":
		if roadblock_position_m.is_finite():
			goal_m = roadblock_position_m
			goal_layer = 0
		else:
			goal_m = Tactics.intercept_target(last_seen_position_m,
				last_seen_velocity_mps,last_seen_heading,"flank_right",wanted_level)
	else:
		goal_m = Tactics.intercept_target(last_seen_position_m,
			last_seen_velocity_mps,last_seen_heading,str(entry.get("role","pursuer")),wanted_level)
		# Use a bounded lead only for a distant, visible intercept. A
		# stale sighting must never reveal a suspect's next turn.
		if role_name=="intercept" and phase=="chase" and wanted_level>=2 and lost_sight_clock<=0.0:
			var horizon:=.7*smoothstep(34.0,115.0,approach_distance_m)
			goal_m+=(last_seen_velocity_mps*horizon).limit_length(26.0)
	# Nearby visible suspects may leave the pavement; use the same physical
	# car to follow them over clear ground instead of parking at the curb.
	# During search the goal is still exclusively derived from last sighting.
	if role_name!="roadblock" and (phase=="chase" or car.global_position.distance_to(goal_m*PPM)<=LOCAL_SEARCH_M*PPM):
		var local_goal:=goal_m
		var style:Dictionary=entry.get("driver_style",{})
		if phase=="chase" and not boxing and role_name!="pit" and approach_distance_m>18.0 and not style.is_empty():
			var side:=Vector2(-last_seen_heading.y,last_seen_heading.x).normalized()
			var varied:=local_goal+side*float(style.bias_m)
			if _local_corridor_clear(car,varied,goal_layer):local_goal=varied
		if phase=="chase" and not boxing and not _local_corridor_clear(car,local_goal,goal_layer):
			local_goal=last_seen_position_m
		if _local_corridor_clear(car,local_goal,goal_layer):
			driver.call("update_pursuit_route",car,PackedVector2Array([car.global_position,local_goal*PPM]),true)
			return
	var route: Dictionary=planner.call("plan",car.global_position/PPM,goal_m,
		Vector2.UP.rotated(car.rotation),"","",car.road_layer,goal_layer)
	if route.is_empty():
		# A transient route failure must not discard an existing usable path.
		# A new search sweep can recover from an unreachable destination.
		if not bool(driver.get("active")) or bool(driver.get("pursuit_local")):
			# A local corridor may have become blocked. Do not keep following
			# a now-invalid direct path into a building or another officer.
			driver.call("stop")
			car.command=Vector4(0.0,1.0,0.0,1.0)
		return
	var points_px:=_styled_route(entry,route)
	# Road fallback approaches the nearest reachable road destination even
	# when the suspect is well off-road. Local clearance is checked again
	# on subsequent updates as the officer closes the distance.
	driver.call("update_pursuit_route",car,points_px,false)

func _line_of_sight() -> bool:
	var sight_m: float=float(Tactics.profile(wanted_level)["sight_m"])
	var exclusion: Array[RID]=[player.get_rid()]
	for item in units:
		var officer: VehicleController2D=item["car"]
		if is_instance_valid(officer):
			exclusion.append(officer.get_rid())
	for item in units:
		var officer: VehicleController2D=item["car"]
		if not is_instance_valid(officer) or officer.damage_drive_fraction <= 0.0:
			continue
		var distance_m:=officer.global_position.distance_to(player.global_position)/PPM
		if distance_m>sight_m or absf(officer.elevation_m-player.elevation_m)>2.4:
			continue
		# Only confirmed unobstructed sightings may update the suspect's
		# last known location. Buildings, walls and traffic can hide the car.
		var params:=PhysicsRayQueryParameters2D.create(
			officer.global_position,player.global_position,officer.collision_mask,exclusion)
		var hit: Dictionary=get_world_2d().direct_space_state.intersect_ray(params)
		if Tactics.visible(distance_m,wanted_level,not hit.is_empty()):
			return true
	return false

func start_pursuit(level: int = 1, struck_patrol: Node2D = null) -> bool:
	if wanted_level > 0 or not is_instance_valid(player) or not is_instance_valid(traffic):
		return false
	wanted_level = clampi(level,1,5)
	replacement_timers.clear()
	reinforcement_clock = DISPATCH_RETRY_SECONDS
	pit_cooldown = 0.0
	phase = "chase"
	last_seen_position_m = player.global_position / PPM
	last_seen_road_layer = player.road_layer
	last_seen_velocity_mps = player.linear_velocity
	last_seen_heading = _travel_heading()
	lost_sight_clock = 0.0
	search_clock = 0.0
	dispatch_clock = 0.0
	dispatch_retry_clock = DISPATCH_RETRY_SECONDS
	search_round = 0
	containment_seconds = 0.0
	arrest_seconds = 0.0
	route_clock = 0.0
	next_unit = 0
	roadblock_position_m = Vector2.INF
	roadblock_reference_m = Vector2.INF
	confirmed_block_sight_seconds=0.0
	_clear_dispatch()
	_choose_roadblock()
	var directly_recruited:=is_instance_valid(struck_patrol) and _try_recruit_patrol(struck_patrol,true)
	if directly_recruited:_dispatch_frame=Engine.get_process_frames()
	_request_response(not directly_recruited)
	if units.is_empty():
		# Do not cancel a robbery or materialize an ambush simply because
		# the local roads/camera offer no safe initial response lane.
		phase = "dispatch"
		message = "POLICE DISPATCH / UNITS RESPONDING"
		message_timer = 3.0
	return true

func _despawn_units() -> void:
	_clear_dispatch()
	for entry in units:
		var driver: Node = entry["driver"]
		var car: VehicleController2D = entry["car"]
		if is_instance_valid(driver):
			driver.queue_free()
		if is_instance_valid(car):
			car.queue_free()
	units.clear()
	replacement_timers.clear()

## Only the completed search branch calls this. Generic dispatch failure,
## disconnect and forced cleanup still clear through _escape without credit.
func _confirm_clean_escape() -> void:
	if wanted_level<=0 or bust_timer>0.0:return
	clean_escape.emit(wanted_level)
	if not shared_session and is_instance_valid(economy) and economy.has_method("first_activity"):
		economy.call("first_activity","escapes",str(wanted_level),wanted_level)
	_escape()

func _escape() -> void:
	wanted_level = 0
	phase = "clear"
	containment_seconds = 0.0
	arrest_seconds = 0.0
	search_clock = 0.0
	lost_sight_clock = 0.0
	dispatch_clock = 0.0
	message = "ESCAPED / POLICE LOST CONTACT"
	message_timer = 3.0
	escaped.emit()
	_despawn_units()

func _bust(reason: String) -> void:
	if wanted_level <= 0 or bust_timer > 0.0:
		return
	bust_reason = reason
	_clear_dispatch()
	for race in street_races:
		if is_instance_valid(race) and str(race.get("state")) in ["countdown","running"] and \
				race.has_method("quit_race"):
			race.call("quit_race")
	bust_timer = 2.0
	busted.emit(reason)
	message = "BUSTED / "+reason
	message_timer = 4.0
	for entry in units:
		if is_instance_valid(entry["driver"]):
			entry["driver"].call("stop")
	player.damage_drive_fraction = 0.0

# Nearest enabled authored HQ spawn. Legacy maps fall back to their normal
# spawn, not a fabricated station position. Rotation is authored in degrees.
static func arrest_spawn(markers: Array, at_m: Vector2) -> Dictionary:
	var result: Dictionary = {}
	var nearest := INF
	for entry in markers:
		if not entry is Dictionary:continue
		var marker: Dictionary=entry.get("marker",entry)
		if str(marker.get("type",""))!="arrested_spawn":continue
		var props: Dictionary=marker.get("properties",{})
		if not bool(props.get("enabled",true)) or int(props.get("road_layer",0))!=0:continue
		if not marker.has("x") or not marker.has("y"):continue
		var pos := Vector2(float(marker.x),float(marker.y))
		if not pos.is_finite():continue
		var distance := at_m.distance_squared_to(pos)
		if distance<nearest:
			nearest=distance
			result=marker
	return result

func _recover_busted() -> void:
	var prior_level := wanted_level
	wanted_level = 0
	phase = "clear"
	_despawn_units()
	last_arrest_fee=0
	if is_instance_valid(economy):
		var fee := mini(int(economy.balance),1500*prior_level)
		if fee > 0:
			economy.balance -= fee
			if economy.save():
				last_arrest_fee=fee
				economy.changed.emit()
			else:
				economy.balance += fee
	var station: Dictionary={}
	if not shared_session and is_instance_valid(world):
		var archive: Dictionary=world.get("data")
		station=arrest_spawn(archive.get("editor_markers",[]),player.global_position/PPM)
	player.reset_vehicle()
	if not station.is_empty():
		player.global_position=Vector2(float(station.x),float(station.y))*PPM
		player.global_rotation=deg_to_rad(float(station.get("rotation",0.0)))
		if world.has_method("stream_at"):world.call("stream_at",player.global_position)
		player.reset_physics_interpolation()
	message="ARRESTED / FINE $%d"%last_arrest_fee
	message_timer=4.0
	if shared_session:
		player.damage_drive_fraction = 1.0
	if is_instance_valid(damage_service):
		damage_service.impound_recovery()
	containment_seconds = 0.0
	arrest_seconds = 0.0
	search_clock = 0.0
	lost_sight_clock = 0.0
	dispatch_clock = 0.0

func _update_search_state(dt: float, seen: bool) -> void:
	if seen:
		# Confirmed police sighting; only here can dispatch refresh its
		# knowledge of the suspect's position, speed and travel direction.
		last_seen_position_m = player.global_position / PPM
		var previous_layer:=last_seen_road_layer
		last_seen_road_layer = player.road_layer
		if previous_layer!=last_seen_road_layer:
			_clear_blocking_target();route_clock=0.0
		confirmed_block_sight_seconds=minf(Tactics.MEDIUM_BLOCK_SIGHT_SECONDS,confirmed_block_sight_seconds+dt) if last_seen_road_layer==0 else 0.0
		last_seen_velocity_mps = player.linear_velocity
		last_seen_heading = _travel_heading()
		lost_sight_clock = 0.0
		if phase == "search":
			phase = "chase"
			search_clock = 0.0
			search_round = 0
			roadblock_position_m = Vector2.INF
			_choose_roadblock()
			route_clock = 0.0
	else:
		confirmed_block_sight_seconds=0.0
		lost_sight_clock += dt
		if phase == "chase" and lost_sight_clock >= Tactics.LOST_SIGHT_GRACE_SECONDS:
			phase = "search"
			_clear_dispatch()
			search_clock = 0.0
			search_round = 0
			containment_seconds = 0.0
			arrest_seconds = 0.0
			route_clock = 0.0
		if phase == "search":
			search_clock += dt
			var next_round := int(floorf(search_clock/SEARCH_SWEEP_INTERVAL))
			if next_round != search_round:
				search_round = next_round
				route_clock = 0.0

func _physics_process(dt: float) -> void:
	if not is_instance_valid(player):
		return
	_race_trigger()
	if bust_timer > 0.0:
		bust_timer -= dt
		if bust_timer <= 0.0:
			_recover_busted()
		return
	if wanted_level <= 0 or dt <= 0.0:
		return
	_advance_replacements(dt)
	_remove_destroyed_units()
	_dispatch_step()
	if units.is_empty():arrest_seconds=0.0
	pit_cooldown = maxf(0.0, pit_cooldown-dt)
	if units.is_empty() and not replacement_timers.is_empty() and available_slots() <= 0:
		phase = "dispatch"
		dispatch_clock = 0.0
		return
	if units.is_empty() and phase != "dispatch":
		phase = "dispatch"
		dispatch_clock = 0.0
		dispatch_retry_clock = 0.0
	if units.is_empty():
		if phase == "dispatch":
			dispatch_clock += dt
			dispatch_retry_clock -= dt
			if dispatch_retry_clock <= 0.0:
				dispatch_retry_clock = DISPATCH_RETRY_SECONDS
				_request_response()
				if not units.is_empty():
					phase = "chase"
					lost_sight_clock = 0.0
			if units.is_empty() and dispatch_clock >= DISPATCH_TIMEOUT_SECONDS:
				_escape()
			return
		_escape()
		return
	var seen := _line_of_sight()
	_update_search_state(dt,seen)
	reinforcement_clock -= dt
	if reinforcement_clock <= 0.0 and phase == "chase":
		reinforcement_clock = DISPATCH_RETRY_SECONDS
		_request_response()
	if phase == "search" and search_clock >= float(Tactics.profile(wanted_level)["search_seconds"]):
		# Failed dispatch, disconnect cleanup and forced resets are not wins.
		_confirm_clean_escape()
		return
	if phase == "chase" and Tactics.blockade_ready(wanted_level,confirmed_block_sight_seconds) and seen and last_seen_road_layer==0 and \
			last_seen_position_m.distance_to(roadblock_reference_m)>BLOCK_REEVALUATE_M:
		# Existing roadblock unit must physically reroute to the new location.
		# Never spawn a substitute ahead of the player.
		_choose_roadblock()
		route_clock = 0.0
	route_clock -= dt
	if route_clock <= 0.0:
		route_clock = ROUTE_INTERVAL
		_refresh_unit_route(next_unit)
		next_unit = (next_unit+1)%units.size()
	var officers: Array[Vector2] = []
	var nearest := INF
	var arrest_near := false
	for index in units.size():
		var entry: Dictionary=units[index]
		var officer: VehicleController2D=entry["car"]
		if not is_instance_valid(officer):
			continue
		if officer.damage_drive_fraction <= 0.0:
			entry["driver"].call("stop")
			officer.command = Vector4(0.0, 1.0, 0.0, 0.0)
			continue
		var distance_m:=officer.global_position.distance_to(player.global_position)/PPM
		if absf(officer.elevation_m-player.elevation_m)<=1.2:
			nearest = minf(nearest,distance_m)
			officers.append(officer.global_position/PPM)
			if distance_m<=Containment.ARREST_RADIUS_M:
				var ray:=PhysicsRayQueryParameters2D.create(officer.global_position,player.global_position,officer.collision_mask,[officer.get_rid(),player.get_rid()])
				arrest_near=arrest_near or get_world_2d().direct_space_state.intersect_ray(ray).is_empty()
		# A displaced or grade-transitioning former blocker must drive again
		# rather than hold an invisible/stale assignment indefinitely.
		if bool(entry.get("blocking",false)) and phase=="chase" and (not roadblock_position_m.is_finite() or officer.road_layer!=0 or absf(officer.elevation_m)>.1 or officer.global_position.distance_to(roadblock_position_m*PPM)>14.0*PPM):
			units[index].blocking=false;next_unit=index;route_clock=0.0
		if phase == "chase" and str(entry.get("role",""))=="roadblock" and \
				roadblock_position_m.is_finite() and officer.road_layer==0 and absf(officer.elevation_m)<=.1:
			var to_block:=officer.global_position.distance_to(roadblock_position_m*PPM)/PPM
			if to_block<20.0 and officer.linear_velocity.length()>5.0:
				entry["driver"].call("stop")
				officer.command=Vector4(0.0,1.0,0.0,0.0)
			if to_block<11.0 and officer.linear_velocity.length()<3.0:
				units[index]["blocking"]=true
		if bool(entry.get("blocking",false)) and phase=="chase":
			entry["driver"].call("stop")
			officer.command=Vector4(0.0,1.0,0.0,0.0)
		elif bool(entry.get("blocking",false)) and phase=="search":
			units[index]["blocking"]=false
	if phase == "chase" and seen:
		containment_seconds = Containment.progress(containment_seconds,dt,
			player.global_position/PPM,player.linear_velocity.length(),
			maxf(player.command.x,player.command.y),officers)
	else:
		containment_seconds = 0.0
	if shared_session:
		if Containment.is_busted(containment_seconds):
			_bust("BOXED IN")
		elif seen and nearest<=24.0 and is_instance_valid(damage_service) and bool(damage_service.get("damage").call("is_disabled")):
			_bust("VEHICLE DISABLED")
		return
	# One close, operational officer can arrest a stopped suspect; boxing
	# in accelerates the same visible countdown. Moving away drains it.
	arrest_seconds=Containment.arrest_progress(arrest_seconds,dt,phase=="chase" and seen and arrest_near,player.linear_velocity.length(),containment_seconds>0.0)
	if arrest_seconds>=Containment.ARREST_SECONDS:
		_bust("ARRESTED")

func _process(dt: float) -> void:
	message_timer = maxf(0.0,message_timer-dt)
	if is_instance_valid(arrest_panel):
		arrest_panel.visible = (wanted_level>0 and (arrest_seconds>0.0 or bust_timer>0.0)) or (wanted_level==0 and message_timer>0.0 and message.begins_with("ARRESTED"))
		arrest_label.text = message if wanted_level==0 else ("ARRESTED" if bust_timer>0.0 else "ARRESTING")
		arrest_meter.visible = wanted_level>0
		arrest_meter.value = 100.0 if bust_timer>0.0 else arrest_seconds/Containment.ARREST_SECONDS*100.0
	if not is_instance_valid(readout):
		return
	pursuit_panel.visible = wanted_level>0
	if wanted_level<=0:
		return
	var heat := clampi(wanted_level,0,5)
	wanted_stars.text = "★".repeat(heat)+"☆".repeat(5-heat)
	pursuit_meter.visible = false
	if bust_timer > 0.0:
		readout.text = message
	elif phase == "dispatch":
		readout.text = "DISPATCHING RESPONDERS"
	elif phase == "search":
		var duration := maxf(0.1,float(Tactics.profile(wanted_level)["search_seconds"]))
		readout.text = "EVADING  /  %ds REMAINING\n%d RESPONDERS" % [ceili(maxf(0.0,duration-search_clock)),units.size()]
		pursuit_meter.visible = true
		pursuit_meter.value = clampf(search_clock/duration*100.0,0.0,100.0)
	else:
		readout.text = "PURSUIT ACTIVE  /  %d RESPONDERS" % units.size()
		if shared_session and containment_seconds>0.0:
			readout.text += "\nBOXED IN  /  BREAK FREE"
			pursuit_meter.visible = true
			pursuit_meter.value = clampf(containment_seconds/Containment.CAPTURE_SECONDS*100.0,0.0,100.0)
