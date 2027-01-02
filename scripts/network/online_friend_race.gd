extends Node2D
## Notifies local presentation/observers only after a reliable host snapshot
## has applied its actual grid, input state and result receipt. No wire or
## authority change; deferred snapshots may be applied in the same frame.
signal authoritative_state_applied(race_number:int,phase:String)
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
const MixedRoute=preload("res://scripts/world/mixed_grade_race.gd")
## Host-authoritative friend drag, circuit and street races. The host stages, times and
## validates vehicles; network peers can only request a ready/forfeit action.
## No multiplayer awards or client-supplied transforms/results are accepted.
const Grid = preload("res://scripts/world/race_start_grid.gd")
const Navigation = preload("res://scripts/world/race_navigation.gd")
const Standings = preload("res://scripts/network/online_race_standings.gd")
const Rewards = preload("res://scripts/network/online_race_rewards.gd")
const ResultsHUD=preload("res://scripts/ui/race_results_hud.gd")
const GuidanceScript = preload("res://scripts/world/race_guidance.gd")
const PPM := 20.0
const RACE_LENGTH_M := 402.336
const DRAG_START_OFFSET_M := 60.0
const LANE_HALF_WIDTH_M := 9.5
const STAGE_RADIUS_M := 35.0
const STAGE_MAX_SPEED_PX := 6.0 * PPM
const Elevation = preload("res://scripts/world/road_elevation.gd")
const FLAT_CONTACT_TOLERANCE_M := 0.06
const ROUTE_CHECK_SPACING_M := 3.0
const START_DELAY_MS := 4500
const TIME_LIMIT_MS := 180000
const RESULTS_SECONDS := 18.0
const START_MOVE_TOLERANCE_M := 2.5
const CIRCUIT_GATE_SPACING_M := 110.0
const CIRCUIT_GATE_RADIUS_M := 16.0
const CIRCUIT_LANE_SPACING_M := 3.0
const CIRCUIT_TIMEOUT_MS := 480000
const CIRCUIT_MIN_FINISH_MS := 25000
const STREET_GATE_SPACING_M := 80.0
const STREET_GATE_RADIUS_M := 10.0
const STREET_GRID_GAP_M := 9.0
const STREET_TIMEOUT_MS := 300000
const STREET_MIN_FINISH_MS := 18000
const STREET_OFF_ROUTE_LIMIT_M := 16.0
const STREET_OFF_ROUTE_GRACE_S := 3.0

var online_world
var session: Node
var start_m := Vector2.ZERO
var active_signup_m:=Vector2.INF
var active_signup_layer:=99
var direction := Vector2.UP
var available := false
var circuit_navigation: RefCounted
var circuit_gates: Array[Dictionary] = []
var circuit_length_m := 0.0
var street_navigation: RefCounted
var street_gates: Array[Dictionary] = []
var street_length_m := 0.0
var event_kind := "drag"
var event_id := ""
var race_events: Dictionary = {} # Trusted local world routes, never guest-supplied.
var active_title := ""
var active_laps := 1
var active_grid: Dictionary = {}
var active_road_layer := 0
var active_mixed_grade := false
var _view_layer := 0
var active_reward_settings: Dictionary = {}
var dynamic_race_events: Dictionary = {}
var dynamic_offer_id := ""
var dynamic_run_id := ""
var dynamic_clean_escape := false
var dynamic_escape_deadline := 0
const DYNAMIC_ESCAPE_GRACE_MS := 180000
const DynamicBonus = preload("res://scripts/world/dynamic_event_bonus.gd")
const GateShape=preload("res://scripts/world/race_gate_shape.gd")
const RaceDefinition=preload("res://scripts/world/authored_race_definition.gd")
var active_start_shape:Dictionary={}
var active_custom_gates:=false
var active_stage_radius_m := STAGE_RADIUS_M
var active_gate_radius_m := STREET_GATE_RADIUS_M
var active_time_limit_ms := TIME_LIMIT_MS
var active_off_route_limit_m := STREET_OFF_ROUTE_LIMIT_M
var authored_event := false
const Contest=preload("res://scripts/world/competition.gd")
var cut_at_ms:=0
var next_cut_ms:=0
var race_guidance: Node2D
var race_id := 0
var state := "idle"
var entries: Dictionary = {} # Int peer ID -> host-owned status/position
var results: Array = []
var standings: Dictionary = {} # Session points, distinct from persistent prizes.
# One settled snapshot per authenticated guest seat, never a new entitlement.
# Kept only for the existing reconnect grace; independent of visible results.
var _reconnect_receipts:Dictionary={}
var _reconnect_state_peers:Dictionary={}
var _reconnect_poll_ms:int=0
var _last_reward_race_id := 0
var _last_reward_message := ""
var _hud_participation_key:=""
var countdown_deadline := 0
var started_ms := 0
var results_until_ms := 0
var _client_countdown_end_ms := 0
var _status := ""
var _progress_elapsed := 0.0
var _sync_elapsed := 0.0
var _ui_elapsed := 0.0
var _host_car_was_external := false
var _client_car_was_external := false
var _locked_grid_cars:Array[VehicleController2D]=[]
var _local_grid_engaged:=false
var _countdown_slots: Dictionary = {}
var panel: PanelContainer
var status_label: Label
var ready_button: Button
var host_button: Button
var cancel_button: Button
var watch_button: Button
var watching:=0
var view_camera:Camera2D

func _ready() -> void:
	name = "FriendDragRace"
	online_world = get_parent()
	session = get_node_or_null("/root/OnlineSession")
	if session == null or not session.active:
		return
	# The selected immutable publication owns the event catalog. Legacy
	# named road probes must not register phantom events in authored maps.
	var dynamic_director:Node=online_world.call("_dynamic_director")
	var authored: Variant = online_world.get_parent().get("extra_races")
	if authored is Array:
		for race_node in authored:
			if not is_instance_valid(race_node) or not bool(race_node.get("available")):
				continue
			var definition: Variant = race_node.get("definition")
			if not definition is Dictionary or not str(definition.get("id","")).begins_with("race-"):
				continue
			var route: RefCounted = race_node.get("navigation") as RefCounted
			# AuthoredRace's initial navigation is a straight checkpoint preview.
			# Elevated events must use its real directed, layer-aware course.
			var authored_points: Array = definition.get("points",[])
			var scored_custom:bool=authored_points.slice(1).any(func(point:Dictionary):return point.has("shape")) or (str(definition.get("mode"))=="circuit" and authored_points[0].has("shape"))
			if not MixedRoute.is_mixed(definition) and (scored_custom or authored_points.any(func(point: Dictionary)->bool:return ObjectiveLayer.point_layer(point)!=0)):
				if not race_node.has_method("preview_course"):
					continue
				var points: PackedVector2Array = race_node.call("preview_course")
				route = Navigation.new()
				route.setup(points, str(definition.get("mode",""))=="circuit")
			var record: Dictionary = authored_event_spec(definition, route, online_world.world, race_node.get("network"))
			if not record.is_empty() and not race_events.has(str(definition.id)):
				race_events[str(definition.id)] = record
				if is_instance_valid(dynamic_director) and str(dynamic_director.get("world_id"))==str(session.world_identity.get("id","")) and bool(dynamic_director.call("eligible_target","race",str(definition.id))):
					var directed := Navigation.new()
					directed.setup(race_node.call("preview_course"),str(definition.get("mode",""))=="circuit")
					var dynamic_spec:=dynamic_event_spec(definition,directed,online_world.world)
					if not dynamic_spec.is_empty():dynamic_race_events[str(definition.id)]=dynamic_spec
	available = not race_events.is_empty()
	if not available:
		push_warning("Friend race unavailable: supported routes not present")
		return
	session.roster_changed.connect(_on_roster)
	session.peer_connection_suspended.connect(_on_peer_suspended)
	session.peer_id_rebound.connect(_on_peer_rebound)
	session.reconnect_finished.connect(_on_reconnect_finished)
	session.reconnect_started.connect(_on_grid_reconnect_started)
	session.session_closed.connect(_on_session_closed)
	if session.hosting and is_instance_valid(online_world.shared_police):
		online_world.shared_police.clean_escape.connect(_dynamic_clean_escape)
		online_world.shared_police.escaped.connect(_dynamic_pursuit_ended)
		online_world.shared_police.busted.connect(_dynamic_busted)
	var overlay := CanvasLayer.new()
	overlay.name = "FriendRaceOverlay"
	overlay.layer = 5
	add_child(overlay)
	panel = PanelContainer.new()
	panel.name = "FriendRacePanel"
	panel.position = Vector2(20, 132)
	panel.custom_minimum_size = Vector2(440, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.08, 0.12, 0.89)
	style.border_color = Color(0.85, 0.42, 0.17, 0.90)
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	overlay.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 7)
	panel.add_child(body)
	status_label = Label.new()
	status_label.name = "FriendRaceStatus"
	status_label.custom_minimum_size = Vector2(415, 72)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_font_size_override("font_size", 15)
	body.add_child(status_label)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	body.add_child(buttons)
	ready_button = _button("JOIN / READY", buttons)
	host_button = _button("OFFER RACE", buttons)
	cancel_button = _button("CANCEL", buttons)
	watch_button = _button("WATCH", buttons)
	watch_button.pressed.connect(_cycle_view)
	ready_button.pressed.connect(_on_ready_pressed)
	host_button.pressed.connect(_on_host_pressed)
	cancel_button.pressed.connect(_on_cancel_pressed)
	race_guidance = Node2D.new()
	race_guidance.name = "FriendCircuitGuidance"
	race_guidance.set_script(GuidanceScript)
	add_child(race_guidance)
	_sync_view_layer(int(online_world.world.get("viewed_road_layer")))
	_refresh_ui()
	queue_redraw()

func _button(title: String, parent: HBoxContainer) -> Button:
	var b := Button.new()
	b.text = title
	b.add_theme_font_size_override("font_size", 14)
	b.custom_minimum_size = Vector2(112, 35)
	parent.add_child(b)
	return b

static func lane_offset_m(count: int, index: int) -> float:
	var safe_count := clampi(count, 2, 4)
	var width := 4.6 if safe_count == 4 else 5.5
	return (float(index) - float(safe_count - 1) * 0.5) * width

static func race_position_m(position_px: Vector2, start: Vector2,
		forward: Vector2) -> Vector2:
	var relative := position_px / PPM - start
	return Vector2(relative.dot(forward), relative.cross(forward))

static func valid_finish(previous_m: Vector2, current_m: Vector2,
		distance_m: float = RACE_LENGTH_M) -> bool:
	return previous_m.x < distance_m and current_m.x >= distance_m and \
		absf(current_m.y) <= LANE_HALF_WIDTH_M

static func legal_step(previous_px: Vector2, current_px: Vector2,
		velocity_px: Vector2, dt: float) -> bool:
	var max_step_m := maxf(5.0, velocity_px.length() / PPM * dt * 2.0 + 3.0)
	return previous_px.distance_to(current_px) / PPM <= max_step_m

static func sorted_finishers(records: Dictionary,drift:=false) -> Array:
	var finished: Array = []
	for id in records:
		var record: Dictionary = records[id]
		if str(record.get("status", "")) == "finished":
			finished.append({"id": int(id),
				"name": str(record.get("name", "Driver")),
				"ms": int(record.get("ms", 0))})
	finished.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if drift and records[a.id].get("score",0)!=records[b.id].get("score",0):
			return records[a.id].get("score",0)>records[b.id].get("score",0)
		return int(a.ms) < int(b.ms) or \
			(int(a.ms) == int(b.ms) and int(a.id) < int(b.id)))
	return finished

func input_locked(peer_id: int) -> bool:
	return state == "countdown" and entries.has(peer_id) and \
		str(entries[peer_id].get("status", "")) == "staged"


static func make_circuit_gates(nav: RefCounted,
		spacing_m: float = CIRCUIT_GATE_SPACING_M, min_length_m: float = 1000.0) -> Array[Dictionary]:
	var gates: Array[Dictionary] = []
	if nav == null:
		return gates
	var length: float = float(nav.get("length_m"))
	if length < min_length_m or not bool(nav.get("closed")):
		return gates
	var count := clampi(ceili(length / maxf(50.0, spacing_m)), 8, 128)
	for index in range(1, count + 1):
		var station := length * float(index) / float(count)
		var center: Vector2 = nav.call("point_at", station)
		var prior: Vector2 = nav.call("point_at", station - 5.0)
		var next: Vector2 = nav.call("point_at", station + 5.0)
		var tangent := (next - prior).normalized()
		if tangent.length_squared() < 0.9:
			return []
		gates.append({"position": center, "forward": tangent, "station":station})
	return gates

## A street sprint is an open route: each gate must be crossed in order and
## only in the direction of traffic. The final gate is the physical finish.
static func make_street_gates(nav: RefCounted,
		spacing_m: float = STREET_GATE_SPACING_M, min_length_m: float = 600.0) -> Array[Dictionary]:
	var gates: Array[Dictionary] = []
	if nav == null or bool(nav.get("closed")):
		return gates
	var length: float = float(nav.get("length_m"))
	if length < min_length_m:
		return gates
	var count := clampi(ceili(length / maxf(50.0, spacing_m)), 8, 128)
	for index in range(1, count + 1):
		var station := (length - 5.0) * float(index) / float(count)
		var center: Vector2 = nav.call("point_at", station)
		var forward: Vector2 = (nav.call("point_at", minf(length, station + 4.0)) -
			nav.call("point_at", maxf(0.0, station - 4.0))).normalized()
		if forward.length_squared() < 0.9:
			return []
		gates.append({"position": center, "forward": forward, "station":station})
	return gates

## Convert a map-authored route into a host-verifiable multiplayer event.
## Coordinates are taken from the locally loaded map, never from an RPC.
## Only explicitly authored underground events carry heat. Legal street
## layouts and sanctioned races do not become crimes by road type alone.
## Preserve generated anti-shortcut gates and insert required author polygons
## at their actual ordered navigation station. A custom finish replaces the
## old generated finish. In a mixed-grade route each gate is authored already.
## Find the first actual forward plane intersection after the preceding
## authored gate, not the globally nearest XY point (loops/crossovers may
## traverse the same coordinate more than once).
static func _ordered_crossing(nav:RefCounted,point:Dictionary,forward:Vector2,after:float,radius:float)->float:
	if forward.length_squared()<.9:return -1.0
	var center:=Vector2(point.x,point.y)
	var path:PackedVector2Array=nav.points_m
	var stations:PackedFloat64Array=nav.stations_m
	for i in range(1,path.size()):
		if stations[i]<=after+.01:continue
		var a:float=(path[i-1]-center).dot(forward)
		var b:float=(path[i]-center).dot(forward)
		if a>=0.0 or b<0.0 or b-a<=.00001:continue
		var t:float=-a/(b-a)
		var station:=lerpf(stations[i-1],stations[i],t)
		if station<=after+.01:continue
		if GateShape.contains(point,path[i-1].lerp(path[i],t),radius):return station
	return -1.0

static func _custom_gates(definition:Dictionary,nav:RefCounted,gates:Array[Dictionary],mixed:bool)->Array[Dictionary]:
	var points:Array=definition.points
	var custom:Array[Dictionary]=[]
	var closed:bool=definition.mode=="circuit"
	var length:float=nav.length_m
	var radius:float=float(definition.get("checkpoint_radius",16))
	if mixed:
		# MixedRoute has already validated the exact gate road/layer and
		# directed leg. Preserve its physical tangent and contact constraints.
		for i in gates.size():
			var point:Dictionary=points[(i+1)%points.size()]
			if point.has("shape"):
				var at:float=float(gates[i].station)
				var crossed:=_ordered_crossing(nav,point,gates[i].forward,maxf(0.0,at-18.0),0.0)
				if crossed<0.0 or crossed>at+18.0:return []
				gates[i]["shape"]=point.shape.duplicate(true)
		return gates
	var last_custom:=0
	for i in range(1,points.size()+(1 if closed else 0)):
		if points[i%points.size()].has("shape"):last_custom=i
	if last_custom==0:return gates
	var previous_station:=0.0
	var custom_finish:=false
	for i in range(1,last_custom+1):
		var index:=i%points.size()
		var point:Dictionary=points[index]
		var center:=Vector2(point.x,point.y)
		var finish:=i==points.size() or (not closed and i==points.size()-1)
		var forward:=GateShape.forward_for(points,index,closed)
		var station:=_ordered_crossing(nav,point,forward,previous_station,radius)
		if station<0.0:return []
		# A route's last authored point is the actual finish, not an
		# earlier crossing of the start area on a self-intersecting route.
		if finish and station<length-12.0:return []
		previous_station=station
		if not point.has("shape"):continue
		custom.append({"position":center,"forward":forward,"shape":point.shape.duplicate(true),"station":station})
		if finish:custom_finish=true
	if custom.is_empty():return gates
	var merged:Array[Dictionary]=[]
	for i in gates.size():
		var gate:=gates[i]
		# A shaped finish replaces only the former synthetic finish. Keep
		# every other anti-shortcut check unless its plane is coincident
		# within a single legal movement sample.
		if custom_finish and i==gates.size()-1:continue
		var overlaps:=false
		for point in custom:
			if absf(float(point.station)-float(gate.station))<2.0:overlaps=true;break
		if not overlaps:merged.append(gate)
	merged.append_array(custom)
	merged.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return float(a.station)<float(b.station))
	if merged.size()<8:return []
	return merged

static func authored_race_heat(definition: Dictionary) -> int:
	var heat: Variant = definition.get("race_heat", 0)
	if not (heat is int or heat is float) or not is_finite(float(heat)):
		return 0
	if float(heat) != floorf(float(heat)) or float(heat) < 1.0 or float(heat) > 5.0:
		return 0
	return int(heat)

## A nonzero-layer friend event initially supports only a single, flat,
## physically connected deck/interior and standard gate-scored racing.
## Navigation and stage slots are derived from the same local baked world;
## nothing about elevation or checkpoint progress is accepted from guests.
static func flat_contact(world: Node2D, point_m: Vector2, layer: int) -> Dictionary:
	if layer == 0 or not point_m.is_finite() or not is_instance_valid(world):
		return {}
	var grade: Dictionary = ObjectiveLayer.contact(world, point_m, layer)
	if grade.is_empty() or absf(float(grade.get("height_m", INF)) - float(layer) * Elevation.HEIGHT_M) > FLAT_CONTACT_TOLERANCE_M:
		return {}
	var gradient: Vector2 = grade.get("gradient", Vector2.INF)
	if not gradient.is_finite() or gradient.length() > 0.001:
		return {}
	return grade

static func flat_route_supported(world: Node2D, nav: RefCounted, layer: int) -> bool:
	if not is_instance_valid(world) or nav == null:
		return false
	var path: PackedVector2Array = nav.get("points_m")
	if path.size() < 2:
		return false
	for i in range(1, path.size()):
		var a: Vector2 = path[i-1]
		var b: Vector2 = path[i]
		if not a.is_finite() or not b.is_finite():
			return false
		var samples := maxi(1, ceili(a.distance_to(b) / ROUTE_CHECK_SPACING_M))
		for k in samples:
			if flat_contact(world, a.lerp(b, float(k) / samples), layer).is_empty():
				return false
	return not flat_contact(world, path[-1], layer).is_empty()

static func supported_grid_contact(world: Node2D, pose: Dictionary, layer: int) -> Dictionary:
	if not is_instance_valid(world) or pose.is_empty():
		return {}
	var archive: Variant = world.get("data")
	if not archive is Dictionary:
		return {}
	var size: Array = archive.get("size",[])
	if size.size() < 2 or not Grid.valid_pose(pose, float(size[0]), float(size[1])):
		return {}
	var center := Grid.point(pose)
	var heading := Vector2.UP.rotated(Grid.angle(pose))
	var side := heading.orthogonal()
	# Check the standard start-grid vehicle footprint, not just its center.
	var grade := flat_contact(world, center, layer)
	if grade.is_empty():
		return {}
	for along in [-Grid.CAR_SIZE_M.y * 0.5, Grid.CAR_SIZE_M.y * 0.5]:
		for across in [-Grid.CAR_SIZE_M.x * 0.5, Grid.CAR_SIZE_M.x * 0.5]:
			if flat_contact(world, center + heading * float(along) + side * float(across), layer).is_empty():
				return {}
	return grade

static func authored_event_spec(definition: Dictionary, nav: RefCounted, world: Node2D = null, graph:RefCounted=null) -> Dictionary:
	var points: Variant = definition.get("points", [])
	if not points is Array or points.size() < 2 or not points[0] is Dictionary or not ObjectiveLayer.valid_layer(points[0].get("road_layer",0)):
		return {}
	var layer := ObjectiveLayer.point_layer(points[0])
	var size:Array=world.data.size if is_instance_valid(world) else [1.0e9,1.0e9]
	if not RaceDefinition.valid_signup(definition,float(size[0]),float(size[1])):return {}
	var signup:=RaceDefinition.signup_point(definition)
	var mixed:=MixedRoute.is_mixed(definition)
	for point in points:
		if not point is Dictionary or not ObjectiveLayer.valid_layer(point.get("road_layer",0)):
			return {}
		if point.has("shape"):
			if not GateShape.valid(point,float(size[0]),float(size[1])):return {}
	var mixed_spec:Dictionary={}
	if mixed:
		mixed_spec=MixedRoute.build(definition,world,graph)
		if mixed_spec.is_empty():return {}
		nav=mixed_spec.navigation
	elif layer != 0:
		if str(definition.get("competition", "standard")) != "standard" or definition.get("race_heat",0) != 0 or not flat_route_supported(world, nav, layer):
			return {}
		for point in points:
			if flat_contact(world, Grid.point(point), layer).is_empty():
				return {}
		var poses: Array[Dictionary] = []
		for index in 4:
			var pose := authored_grid_pose(definition, index)
			if supported_grid_contact(world, pose, layer).is_empty():
				return {}
			for prior in poses:
				if not Grid.separated(prior, pose):
					return {}
			poses.append(pose)
	if not Contest.valid(definition) or not Rewards.valid_settings(definition):
		return {}
	if nav == null or not str(definition.get("id","")).begins_with("race-"):
		return {}
	var mode: String = str(definition.get("mode",""))
	if mode not in ["circuit","sprint"] or bool(nav.get("closed")) != (mode=="circuit"):
		return {}
	var length: float = float(nav.get("length_m"))
	if not is_finite(length) or length < 120.0:
		return {}
	var kind := "circuit" if mode == "circuit" else "street"
	var gates: Array[Dictionary] = []
	if mixed:
		gates.assign(mixed_spec.gates)
	elif mode=="circuit":
		gates=make_circuit_gates(nav,CIRCUIT_GATE_SPACING_M,120.0)
	else:
		gates=make_street_gates(nav,STREET_GATE_SPACING_M,120.0)
	if gates.size() < 8:
		return {}
	if points.any(func(p:Dictionary):return p.has("shape")):
		gates=_custom_gates(definition,nav,gates,mixed)
		if gates.is_empty():return {}
	var grid: Dictionary = definition.duplicate(true)
	var start_pose: Dictionary = Grid.player_slot(grid)
	var start: Vector2 = Grid.point(start_pose)
	var direction: Vector2 = Vector2.UP.rotated(Grid.angle(start_pose))
	if not start.is_finite() or direction.length_squared() < 0.9:
		return {}
	var laps: int = clampi(int(definition.get("laps",1)), 1, 20) if mode=="circuit" else 1
	var requested_limit: float = float(definition.get("time_limit",0))
	var allowed_limit_ms: int = clampi(roundi(requested_limit * 1000.0),
		30000, 7200000) if requested_limit > 0.0 else clampi(
		roundi(length * float(laps) / 12.0 * 1000.0), 90000, 7200000)
	var checkpoint_radius: float = clampf(
		float(definition.get("checkpoint_radius",16)), 4.0, 60.0)
	return {"kind":kind, "title":str(definition.get("name","Custom Race")).left(80),
		"start":start, "direction":direction, "navigation":nav, "gates":gates,
		"signup":RaceDefinition.signup_position(definition) if definition.has("signup") else start,
		"signup_layer":RaceDefinition.signup_layer(definition),
		"road_layer":layer,"mixed_grade":mixed,
		"length":length, "grid":grid, "laps":laps,
		"reward_settings": definition.duplicate(true),
		"race_heat": authored_race_heat(definition),
		"stage_radius":RaceDefinition.signup_radius(definition) if definition.has("signup") else maxf(STAGE_RADIUS_M,float(definition.get("start_radius",8))),
		"start_shape":signup.duplicate(true) if signup.has("shape") else {},
		"custom_gates":gates.any(func(g:Dictionary):return g.has("shape")),
		"gate_radius":checkpoint_radius,
		"off_route_limit":maxf(STREET_OFF_ROUTE_LIMIT_M, checkpoint_radius * 1.35),
		"limit_ms":allowed_limit_ms}

# Dynamic ground races must have actual flat paved route and separated
# grid footprints on the same surface, not merely a checkpoint preview.
static func dynamic_ground_paved(world:Node2D,point:Vector2)->bool:
	if not point.is_finite() or not is_instance_valid(world) or not world.has_method("surface_at"):
		return false
	var surface:Dictionary=world.surface_at(point*PPM)
	return str(surface.get("name",""))=="ASPHALT" and float(surface.get("grip",0))>=0.99

static func dynamic_event_spec(definition:Dictionary,nav:RefCounted,world:Node2D)->Dictionary:
	var record:=authored_event_spec(definition,nav,world)
	if record.is_empty() or bool(record.get("mixed_grade",false)) or int(record.road_layer)!=0 or int(record.race_heat)>1 or str(definition.get("competition","standard"))!="standard":
		return {}
	var path:PackedVector2Array=nav.get("points_m")
	for i in range(1,path.size()):
		var a:=path[i-1]
		var b:=path[i]
		var samples:=maxi(1,ceili(a.distance_to(b)/ROUTE_CHECK_SPACING_M))
		for k in samples:
			if not dynamic_ground_paved(world,a.lerp(b,float(k)/samples)):return {}
	if not dynamic_ground_paved(world,path[-1]):return {}
	var poses:Array[Dictionary]=[]
	for i in 4:
		var pose:=authored_grid_pose(definition,i)
		if pose.is_empty():return {}
		for prior in poses:
			if not Grid.separated(prior,pose):return {}
		var center:=Grid.point(pose)
		var forward:=Vector2.UP.rotated(Grid.angle(pose))
		for longitudinal in [-2.5,0.0,2.5]:
			for lateral in [-1.2,0.0,1.2]:
				if not dynamic_ground_paved(world,center+forward*longitudinal+forward.orthogonal()*lateral):return {}
		poses.append(pose)
	return record

## Prefer player/enemy start poses authored in the map. Fill absent AI
## positions with the editor's formation rules for time-trial friend races.
static func authored_grid_pose(definition: Dictionary, index: int) -> Dictionary:
	var player_pose: Dictionary = Grid.player_slot(definition)
	if index == 0:
		return player_pose
	var opponents: Array = definition.get("enemy_starts",[])
	if index - 1 < opponents.size() and opponents[index - 1] is Dictionary:
		return opponents[index - 1]
	return Grid.default_enemy(player_pose, index - 1,
		str(definition.get("formation","single_file")))

## Centerline-only safe stagger, never four cars abreast on narrow streets.
static func street_grid_pose(nav: RefCounted, index: int, count: int) -> Dictionary:
	if nav == null or index < 0 or count < 2 or count > 4 or index >= count:
		return {}
	if float(nav.get("length_m")) < 600.0:
		return {}
	var station := 2.0 + float(index) * STREET_GRID_GAP_M
	var center: Vector2 = nav.call("point_at", station)
	var tangent: Vector2 = (nav.call("point_at", station + 2.0) -
		nav.call("point_at", station - 1.5)).normalized()
	if tangent.length_squared() < 0.9:
		return {}
	return Grid.pose(center, tangent)

static func passed_directional_gate(previous_m: Vector2, current_m: Vector2,
		gate: Dictionary, radius_m: float = CIRCUIT_GATE_RADIUS_M) -> bool:
	if not (gate.get("position") is Vector2) or not \
			(gate.get("forward") is Vector2):
		return false
	var center: Vector2 = gate["position"]
	var forward: Vector2 = gate["forward"]
	if forward.length_squared() < 0.9:
		return false
	if gate.has("shape"):return GateShape.crosses({"x":center.x,"y":center.y,"shape":gate.shape},previous_m,current_m,forward)
	if (current_m - previous_m).dot(forward) <= 0.01:
		return false
	if (previous_m - center).dot(forward) >= 0.0 or \
			(current_m - center).dot(forward) < 0.0:
		return false
	return Geometry2D.get_closest_point_to_segment(
		center, previous_m, current_m).distance_to(center) <= radius_m

static func next_circuit_gate_index(current_gate: int, previous_m: Vector2,
		current_m: Vector2, gates: Array[Dictionary]) -> int:
	if current_gate < 0 or current_gate >= gates.size():
		return current_gate
	return current_gate + 1 if passed_directional_gate(previous_m, current_m,
		gates[current_gate]) else current_gate

func _nearest_available_event(car: VehicleController2D) -> String:
	if not is_instance_valid(car):
		return ""
	var nearest := ""
	var distance := INF
	for key in race_events:
		var record: Dictionary = race_events[key]
		if not _layer_eligible(car, int(record.get("signup_layer",record.get("road_layer",0)))) or (bool(record.get("mixed_grade",false)) and MixedRoute.flat_vehicle_contact(online_world.world,car).is_empty()):
			continue
		var stage_radius: float = float(record.get("stage_radius",STAGE_RADIUS_M))
		var gap: float = car.global_position.distance_to(
			(record.get("signup",record["start"]) as Vector2) * PPM)
		var shape:Dictionary=record.get("start_shape",{})
		if (GateShape.contains(shape,car.global_position/PPM,stage_radius) if not shape.is_empty() else gap<=stage_radius*PPM) and gap<distance:
			nearest = str(key)
			distance = gap
	return nearest

func _configure_event(key: String, dynamic:=false) -> bool:
	if not race_events.has(key):
		return false
	var record: Dictionary = dynamic_race_events.get(key,{}) if dynamic else race_events[key]
	if record.is_empty():return false
	event_id = key
	event_kind = str(record["kind"])
	active_title = str(record["title"])
	start_m = record["start"]
	active_signup_m=record.get("signup",start_m)
	active_signup_layer=int(record.get("signup_layer",record.get("road_layer",0)))
	direction = record["direction"]
	active_laps = int(record.get("laps",1))
	active_grid = record.get("grid",{})
	active_road_layer = int(record.get("road_layer",0))
	active_mixed_grade = bool(record.get("mixed_grade",false))
	active_reward_settings = record.get("reward_settings",{})
	authored_event = not active_grid.is_empty()
	active_stage_radius_m = float(record.get("stage_radius",STAGE_RADIUS_M))
	active_start_shape=record.get("start_shape",{})
	active_custom_gates=bool(record.get("custom_gates",false))
	active_gate_radius_m = float(record.get("gate_radius",
		CIRCUIT_GATE_RADIUS_M if event_kind=="circuit" else STREET_GATE_RADIUS_M))
	active_off_route_limit_m = float(record.get("off_route_limit",STREET_OFF_ROUTE_LIMIT_M))
	active_time_limit_ms = int(record.get("limit_ms",TIME_LIMIT_MS))
	if event_kind == "circuit":
		circuit_navigation = record["navigation"]
		circuit_gates = record["gates"]
		circuit_length_m = float(record["length"])
	elif event_kind == "street":
		street_navigation = record["navigation"]
		street_gates = record["gates"]
		street_length_m = float(record["length"])
	queue_redraw()
	return true

func _event_title(key: String) -> String:
	return str(race_events.get(key,{}).get("title","FRIEND RACE"))

func _time_limit_ms() -> int:
	return active_time_limit_ms

func _minimum_finish_ms() -> int:
	if not authored_event:
		return CIRCUIT_MIN_FINISH_MS if event_kind=="circuit" else STREET_MIN_FINISH_MS
	var length: float = circuit_length_m if event_kind=="circuit" else street_length_m
	return maxi(1200, roundi(length * float(active_laps) / 150.0 * 1000.0))

func _car_for(id: int) -> VehicleController2D:
	if id == 1:
		return online_world.local_vehicle as VehicleController2D
	return online_world.peer_cars.get(id) as VehicleController2D

func _eligible_model(id:int,key:String) -> bool:
	var event:Dictionary=race_events.get(key,{}).get("grid",{})
	var models:Array=event.get("required_vehicle_ids",[])
	var model:=str(session.players.get(id,{}).get("car_id",""))
	if not models.is_empty() and not models.has(model):return false
	var mode:=str(event.get("class_rule","none"))
	if mode=="none":return true
	var car:=_car_for(id)
	if not is_instance_valid(car):return false
	var grade:=str(event.get("recommended_grade",""))
	if mode=="current":return preload("res://scripts/vehicle/upgrade_parts.gd").rating(car.config)["class"]==grade
	const Cars=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
	var entry:=Cars.find_by_id(model)
	if entry.is_empty():return false
	return preload("res://scripts/vehicle/upgrade_parts.gd").rating(Cars.make_configuration(entry))["class"]==grade

## The authoritative host uses real simulated cars. Ground jumps retain
## their prior rules; cars on an overlapping bridge or tunnel cannot count
## toward either a ground gate or an elevated one.
func _layer_eligible(car: VehicleController2D, layer: int) -> bool:
	if not is_instance_valid(car):
		return false
	if layer == 0:
		return is_finite(car.elevation_m) and absf(car.elevation_m) < 0.65
	if not ObjectiveLayer.matches(car, layer) or car.road_contact_id() < 0:
		return false
	if not is_instance_valid(car.surface_provider) or car.surface_provider != online_world.world:
		return false
	var grade: Dictionary = car.surface_provider.elevation_at(car.global_position, car.road_contact_id(), car.elevation_m)
	return not grade.is_empty() and int(grade.get("road_layer",0)) == layer and absf(float(grade.get("height_m",INF))-float(layer)*Elevation.HEIGHT_M) <= FLAT_CONTACT_TOLERANCE_M

func _stage_pose(car: VehicleController2D, pose: Dictionary) -> bool:
	if not is_instance_valid(car) or pose.is_empty():
		return false
	if active_road_layer == 0:
		if active_mixed_grade and (car.surface_provider!=online_world.world or MixedRoute.grid_contact(online_world.world,pose).is_empty()):return false
		Grid.teleport(car, pose)
		# Clear stale authoritative road contact left by a nearby approach.
		return car.reconcile_road_contact(-1, 0.0)
	if car.surface_provider != online_world.world:
		return false
	var grade := supported_grid_contact(online_world.world, pose, active_road_layer)
	if grade.is_empty():
		return false
	Grid.teleport(car, pose)
	return car.reconcile_road_contact(int(grade.road), float(grade.height_m)) and _layer_eligible(car, active_road_layer)

## Ownership is local to this race controller and to actual staged cars.
## The physical vehicle lock also covers external inputs, slope and impacts.
func _hold_grid_car(car:VehicleController2D)->bool:
	if not is_instance_valid(car) or not car.lock_race_grid(self):return false
	if not _locked_grid_cars.has(car):
		_locked_grid_cars.append(car)
		car.vehicle_reset.connect(_on_staged_vehicle_reset.bind(car))
	if car==online_world.local_vehicle and not _local_grid_engaged:
		_local_grid_engaged=true
		if session.hosting:_host_car_was_external=car.external_input
		else:_client_car_was_external=car.external_input
		car.external_input=true
	return true

func _release_grid_car(car:VehicleController2D)->void:
	_locked_grid_cars.erase(car)
	if not is_instance_valid(car):return
	var callback:=_on_staged_vehicle_reset.bind(car)
	if car.vehicle_reset.is_connected(callback):car.vehicle_reset.disconnect(callback)
	car.unlock_race_grid(self)
	if is_instance_valid(online_world) and car==online_world.local_vehicle and _local_grid_engaged:
		_local_grid_engaged=false
		var prior:=_host_car_was_external if is_instance_valid(session) and session.hosting else _client_car_was_external
		car.external_input=prior or (get_tree()!=null and get_tree().paused) or (is_instance_valid(session) and session.reconnecting)

func _release_grid_cars()->void:
	for car in _locked_grid_cars.duplicate():_release_grid_car(car)
	_locked_grid_cars.clear()
	_local_grid_engaged=false

func _on_staged_vehicle_reset(_car:VehicleController2D)->void:
	if state!="countdown":return
	if session.hosting:_host_cancel()
	elif session.active:_request_forfeit.rpc_id(1,race_id)

func _on_grid_reconnect_started()->void:
	if not session.hosting:_release_grid_cars()

func _record_level_pair(record: Dictionary, car: VehicleController2D) -> bool:
	var current := _layer_eligible(car, active_road_layer)
	var previous := bool(record.get("prev_level_ok", active_road_layer == 0))
	record["prev_level_ok"] = current
	return current and previous

func _stage_level_ok(car:VehicleController2D)->bool:
	return _layer_eligible(car,active_road_layer) and (not active_mixed_grade or not MixedRoute.flat_vehicle_contact(online_world.world,car).is_empty())

func _near_start(car: VehicleController2D) -> bool:
	return is_instance_valid(car) and not car.garage_ghost and not car.race_grid_locked() and _layer_eligible(car,active_signup_layer if active_signup_layer!=99 else active_road_layer) and (not active_mixed_grade or not MixedRoute.flat_vehicle_contact(online_world.world,car).is_empty()) and \
		(GateShape.contains(active_start_shape,car.global_position/PPM,active_stage_radius_m) if not active_start_shape.is_empty() else car.global_position.distance_to((active_signup_m if active_signup_m.is_finite() else start_m) * PPM) <= active_stage_radius_m * PPM) and \
		car.linear_velocity.length() <= STAGE_MAX_SPEED_PX

func _is_connected(id: int) -> bool:
	return session.players.has(id) and not session.disconnected_since.has(id) and \
		(id == 1 or session.world_ready_peers.has(id))

func _on_ready_pressed() -> void:
	if not available or not session.active or state != "lobby":
		return
	var me := int(session.own_id())
	var currently_ready := entries.has(me) and bool(entries[me].get("ready", false))
	if session.hosting:
		_host_set_ready(1, not currently_ready)
	else:
		_request_ready.rpc_id(1, race_id, not currently_ready)

func _on_host_pressed() -> void:
	if not session.hosting or not available:
		return
	if state in ["idle", "results", "aborted"]:
		_host_offer()
	elif state == "lobby":
		_host_start()

func _on_cancel_pressed() -> void:
	if session.hosting:
		_host_cancel()
	elif state == "running":
		_request_forfeit.rpc_id(1, race_id)

func _host_offer() -> void:
	if is_instance_valid(online_world.friend_robbery) and online_world.friend_robbery.call("busy"):
		return
	if not session.hosting or not session.active or not available or \
			state not in ["idle", "results", "aborted"]:
		return
	var chosen := _nearest_available_event(_car_for(1))
	var offered:Dictionary=online_world.dynamic_active("race",chosen) if dynamic_race_events.has(chosen) else {}
	if chosen.is_empty() or not _eligible_model(1,chosen) or not _configure_event(chosen,not offered.is_empty()) or \
			not _near_start(_car_for(1)):
		return
	dynamic_offer_id = str(offered.get("id",""))
	dynamic_run_id = ""
	dynamic_clean_escape = false
	dynamic_escape_deadline = 0
	race_id += 1
	state = "lobby"
	entries = {1: {"name": str(session.players[1].get("name", "Host")),
		"ready": true, "status": "ready"}}
	results.clear()
	_last_reward_message = ""
	_status = "%s opened. Park nearby and select JOIN / READY." % \
		_event_title(event_id)
	_publish()

func _host_set_ready(id: int, ready: bool) -> void:
	if state != "lobby" or not _is_connected(id) or \
			(ready and (not _eligible_model(id,event_id) or not _near_start(_car_for(id)))):
		return
	if ready:
		if not entries.has(id) and entries.size() >= session.MAX_PLAYERS:
			return
		entries[id] = {"name": str(session.players[id].get("name", "Driver")),
			"ready": true, "status": "ready"}
	else:
		if id == 1:
			entries[1] = {"name": str(session.players[1].get("name", "Host")),
				"ready": false, "status": "waiting"}
		else:
			entries.erase(id)
	_status = "Drivers ready: %d / %d" % [_ready_count(), session.players.size()]
	_publish()

@rpc("any_peer", "reliable")
func _request_ready(requested_race: int, ready: bool) -> void:
	if not session.hosting or requested_race != race_id:
		return
	var sender := multiplayer.get_remote_sender_id()
	_host_set_ready(sender, ready)

func _ready_count() -> int:
	var n := 0
	for id in entries:
		if bool(entries[id].get("ready", false)):
			n += 1
	return n

func _host_start() -> void:
	if is_instance_valid(online_world.friend_robbery) and online_world.friend_robbery.call("busy"):
		return
	if not session.hosting or state != "lobby" or entries.size() < 2 or \
			not bool(entries.get(1, {}).get("ready", false)):
		return
	for id in entries:
		if not bool(entries[id].get("ready", false)) or \
				not _eligible_model(int(id),event_id) or not _is_connected(int(id)) or not _near_start(_car_for(int(id))):
			_status = "All racers must be parked at the event start, ready, and connected."
			_publish()
			return
	if not dynamic_offer_id.is_empty() and (str(online_world.dynamic_active("race", event_id).get("id","")) != dynamic_offer_id or not online_world.dynamic_police_clear()):
		_host_cancel()
		return
	var ids: Array = entries.keys()
	ids.sort()
	_countdown_slots.clear()
	# Verify every actual slot before teleporting any participant.
	if active_road_layer != 0 or active_mixed_grade:
		for index in ids.size():
			var car := _car_for(int(ids[index]))
			var pose:=authored_grid_pose(active_grid,index)
			var grade:=MixedRoute.grid_contact(online_world.world,pose) if active_mixed_grade else supported_grid_contact(online_world.world,pose,active_road_layer)
			if car.surface_provider != online_world.world or grade.is_empty():
				_status = "Start grid has no verified pavement on the event level."
				_publish()
				return
	for index in ids.size():
		var id := int(ids[index])
		var car := _car_for(id)
		if authored_event or event_kind == "street":
			var spawn_pose: Dictionary = authored_grid_pose(active_grid, index) if (
				authored_event) else street_grid_pose(street_navigation, index, ids.size())
			if spawn_pose.is_empty():
				_host_cancel()
				return
			_countdown_slots[id] = spawn_pose
			if not _stage_pose(car, spawn_pose):
				_host_cancel()
				return
		else:
			var offset := (float(index) - float(ids.size() - 1) * 0.5) * (
				CIRCUIT_LANE_SPACING_M if event_kind == "circuit" else
				lane_offset_m(ids.size(), index))
			var slot_m := start_m + direction.orthogonal().normalized() * offset
			_countdown_slots[id] = slot_m
			if not _stage_pose(car, Grid.pose(slot_m, direction)):
				_host_cancel()
				return
		if not _hold_grid_car(car):
			_host_cancel();return
		entries[id]["status"] = "staged"
		entries[id]["car_id"] = str(session.players.get(id,{}).get("car_id",""))
		entries[id]["prev_position"] = car.global_position
		entries[id]["prev_level_ok"] = _layer_eligible(car, active_road_layer)
		if active_mixed_grade:entries[id]["prev_mixed_contact"]=MixedRoute.flat_vehicle_contact(online_world.world,car)
		entries[id]["prev_progress"] = 0.0
		entries[id]["next_gate"] = 0
		entries[id]["lap"] = 1
		entries[id]["off_route_seconds"] = 0.0
		entries[id]["ms"] = 0
	countdown_deadline = Time.get_ticks_msec() + START_DELAY_MS
	state = "countdown"
	_status = "All cars staged. Race starts in 4.5 seconds."
	_publish()

func _host_green() -> void:
	if state != "countdown":
		return
	for id in entries:
		if str(entries[id].get("status", "")) == "staged" and (not _stage_level_ok(_car_for(int(id))) or not _car_for(int(id)).race_grid_owned_by(self)):
			_host_cancel()
			return
	if not dynamic_offer_id.is_empty():
		if not online_world.dynamic_police_clear() or not online_world.dynamic_claim(dynamic_offer_id,"race",event_id):
			_host_cancel()
			return
		dynamic_run_id = dynamic_offer_id
	state = "running"
	started_ms = Time.get_ticks_msec()
	cut_at_ms=started_ms+1000*int(active_reward_settings.get("cut_seconds",30))
	next_cut_ms=cut_at_ms
	for id in entries:
		if str(entries[id].get("status", "")) != "staged":
			continue
		var car := _car_for(int(id))
		if _contest()=="drift":entries[id].meter=Contest.new()
		entries[id]["status"] = "racing"
		entries[id]["prev_position"] = car.global_position
		entries[id]["prev_level_ok"] = _layer_eligible(car, active_road_layer)
		if active_mixed_grade:entries[id]["prev_mixed_contact"]=MixedRoute.flat_vehicle_contact(online_world.world,car)
		entries[id]["prev_progress"] = 0.0
	if not dynamic_run_id.is_empty():
		var base_heat := int(race_events[event_id].get("race_heat",0))
		if not online_world.call("_start_verified_police_pursuit",1,DynamicBonus.heat(base_heat)):
			_host_cancel()
			return
	elif session.hosting and online_world.has_method("on_illegal_race_started"):
		online_world.call("on_illegal_race_started")
	match event_kind:
		"circuit": _status = "GREEN! Complete every circuit checkpoint!"
		"street": _status = "GREEN! Follow the streets and cross every checkpoint!"
		_: _status = "GREEN! Quarter-mile sprint to the finish."
	if not dynamic_run_id.is_empty():
		_status += " TEAM PURSUIT: host must finish and escape."
	_release_grid_cars()
	_publish()

func _dynamic_clean_escape(_heat: int) -> void:
	if state == "running" and not dynamic_run_id.is_empty() and int(online_world.police_target_peer)==1:
		dynamic_clean_escape = true

func _dynamic_pursuit_ended() -> void:
	if state == "running" and not dynamic_run_id.is_empty():
		if not dynamic_clean_escape:
			_host_cancel()
		else:
			_host_check_done()

func _dynamic_busted(_reason: String) -> void:
	if state == "running" and not dynamic_run_id.is_empty() and not dynamic_clean_escape:
		_host_cancel()

func _host_forfeit(id: int, reason: String) -> void:
	if state not in ["countdown", "running"] or not entries.has(id):
		return
	if str(entries[id].get("status", "")) in ["finished", "dnf"]:
		return
	entries[id]["status"] = "dnf"
	entries[id]["reason"] = reason
	if state=="countdown":_release_grid_car(_car_for(id))
	_publish()
	_host_check_done()

@rpc("any_peer", "reliable")
func _request_forfeit(requested_race: int) -> void:
	if session.hosting and requested_race == race_id:
		var sender := multiplayer.get_remote_sender_id()
		if _is_connected(sender):
			_host_forfeit(sender, "Forfeit")

func _host_check_done() -> void:
	if state != "running":
		return
	for id in entries:
		if str(entries[id].get("status", "")) not in ["finished", "dnf"]:
			return
	if not dynamic_run_id.is_empty():
		if str(entries.get(1,{}).get("status","")) != "finished":
			_host_cancel()
			return
		if not dynamic_clean_escape:
			if dynamic_escape_deadline==0:
				dynamic_escape_deadline=Time.get_ticks_msec()+DYNAMIC_ESCAPE_GRACE_MS
				_status="FINISH VERIFIED / Host must escape police for team payout."
				_publish()
			return
		online_world.dynamic_finish(dynamic_run_id,true)
	state = "results"
	results = sorted_finishers(entries,_contest()=="drift")
	var world_id: String = str(session.world_identity.get("id","unknown"))
	var world_digest: String = str(session.world_identity.get("sha256","")).substr(0,12)
	standings = Standings.settle(standings, entries, results, event_kind, race_id,
		"%s/%s/%s" % [world_id, world_digest, event_id])
	results_until_ms = Time.get_ticks_msec() + roundi(RESULTS_SECONDS * 1000)
	_status = "RACE COMPLETE - host results verified. Career prizes available."
	_cache_reconnect_receipts()
	_award_own_finish()
	_publish()

func _host_cancel() -> void:
	if not session.hosting or state == "idle":
		return
	_release_grid_cars()
	if not dynamic_run_id.is_empty():
		online_world.dynamic_finish(dynamic_run_id,false)
	state = "aborted"
	_status = "Friend race cancelled. No rewards were granted."
	results_until_ms = Time.get_ticks_msec() + 6000
	_publish()

func _contest()->String:
	return str(active_reward_settings.get("competition","standard"))

func _host_contest(dt:float)->void:
	var mode:=_contest()
	if mode not in ["drift","elimination"]:return
	var nav:=circuit_navigation if event_kind=="circuit" else street_navigation
	var order:Dictionary={}
	var finished:=0
	for id in entries:
		var row:Dictionary=entries[id]
		if row.status=="finished":finished+=1
		if row.status!="racing":continue
		var car:=_car_for(id)
		if not is_instance_valid(car):continue
		if mode=="drift":
			var meter:RefCounted=row.meter
			meter.tick(car,nav,active_reward_settings,int(row.get("lap",1)),dt)
			row.score=floori(meter.total)
			row.combo=meter.hud()
		else:
			var gates:Array=circuit_gates if event_kind=="circuit" else street_gates
			var index:=int(row.get("next_gate",0))
			if index<0 or index>=gates.size():continue
			var distance:=car.global_position.distance_to(gates[index].position*PPM)
			order[id]=(int(row.get("lap",1))-1)*gates.size()+index+1.0/(1.0+distance)
	if mode!="elimination":return
	var ranking:=Contest.order(order)
	for i in ranking.size():
		entries[ranking[i]].combo="P%d   /   %d racing"%[finished+i+1,ranking.size()]
	if ranking.size()<=1:
		next_cut_ms=0
	elif Time.get_ticks_msec()>=cut_at_ms:
		cut_at_ms+=1000*int(active_reward_settings.get("cut_seconds",30))
		next_cut_ms=cut_at_ms
		var last:=int(ranking.back())
		var row:Dictionary=entries[last]
		row.cut_place=finished+ranking.size()
		row.cut_ms=Time.get_ticks_msec()-started_ms
		row.gate_cleared=int(row.get("next_gate",0))>0 or int(row.get("lap",1))>1
		if ranking.size()==2:next_cut_ms=0
		_host_forfeit(last,"Eliminated P%d"%row.cut_place+("" if row.gate_cleared else " / no checkpoint"))

func _host_evaluate(dt: float) -> void:
	# Reject illegal jumps and count crossings on the deadline before ranking.
	if _contest()=="drift":_host_contest(dt)
	if state!="running":return
	if event_kind == "circuit":
		_host_evaluate_circuit(dt)
		if state=="running" and _contest()=="elimination":_host_contest(dt)
		return
	if event_kind == "street":
		_host_evaluate_street(dt)
		if state=="running" and _contest()=="elimination":_host_contest(dt)
		return
	var now := Time.get_ticks_msec()
	for id in entries.keys():
		var record: Dictionary = entries[id]
		if str(record.get("status", "")) != "racing":
			continue
		var car := _car_for(int(id))
		if not is_instance_valid(car):
			_host_forfeit(int(id), "Vehicle unavailable")
			continue
		var prior: Vector2 = record["prev_position"]
		var current: Vector2 = car.global_position
		if not legal_step(prior, current, car.linear_velocity, dt):
			_host_forfeit(int(id), "Invalid vehicle position jump")
			continue
		var previous_m := race_position_m(prior, start_m, direction)
		var current_m := race_position_m(current, start_m, direction)
		record["prev_position"] = current
		if not _record_level_pair(record, car):
			continue
		record["prev_progress"] = maxf(float(record.get("prev_progress", 0.0)),
			current_m.x)
		if not valid_finish(previous_m, current_m):
			continue
		var current_elapsed := now - started_ms
		if current_elapsed < 7000:
			_host_forfeit(int(id), "Invalid early finish")
			continue
		var covered := current_m.x - previous_m.x
		var fraction := clampf((RACE_LENGTH_M - previous_m.x) / \
			maxf(0.0001, covered), 0.0, 1.0)
		record["status"] = "finished"
		record["ms"] = maxi(0, current_elapsed - roundi((1.0 - fraction) * \
			dt * 1000.0))
		_publish()
	_host_check_done()


func _host_evaluate_circuit(dt: float) -> void:
	if circuit_navigation == null or circuit_gates.is_empty():
		_host_cancel()
		return
	var now := Time.get_ticks_msec()
	for id in entries.keys():
		var record: Dictionary = entries[id]
		if str(record.get("status", "")) != "racing":
			continue
		var car := _car_for(int(id))
		if not is_instance_valid(car):
			_host_forfeit(int(id), "Vehicle unavailable")
			continue
		var previous_px: Vector2 = record.get("prev_position", car.global_position)
		var current_px: Vector2 = car.global_position
		if not legal_step(previous_px, current_px, car.linear_velocity, dt):
			_host_forfeit(int(id), "Invalid position jump")
			continue
		record["prev_position"] = current_px
		var next_gate := int(record.get("next_gate", 0))
		if next_gate < 0 or next_gate >= circuit_gates.size():
			_host_forfeit(int(id), "Invalid checkpoint progress")
			continue
		var current_m := current_px / PPM
		var previous_m := previous_px / PPM
		var new_gate:=next_gate
		if active_mixed_grade:
			var gate:Dictionary=circuit_gates[next_gate]
			# Keep an authoritative previous contact at each physical tick.
			# A wrong bridge/tunnel sample cannot be relabelled at crossing.
			var previous:Dictionary=record.get("prev_mixed_contact",{})
			var current:=MixedRoute.flat_vehicle_contact(online_world.world,car)
			record.prev_mixed_contact=current
			var road:=MixedRoute.vehicle_road(online_world.world,car,current)
			if not gate.leg_roads.has(road):
				record.off_route_seconds=float(record.get("off_route_seconds",0))+dt
				if float(record.off_route_seconds)>=STREET_OFF_ROUTE_GRACE_S:
					_host_forfeit(int(id),"Left mixed-grade circuit route")
				continue
			record.off_route_seconds=0.0
			if int(previous.get("road",-1))!=int(gate.road_id) or int(current.get("road",-1))!=int(gate.road_id) or int(previous.get("layer",-1))!=int(gate.road_layer) or int(current.get("layer",-1))!=int(gate.road_layer):continue
			if passed_directional_gate(previous_m,current_m,gate,float(gate.radius)):
				new_gate=next_gate+1
		else:
			if not _record_level_pair(record,car):continue
			var station := float(circuit_navigation.call("station_at", current_m))
			var nearest: Vector2 = circuit_navigation.call("point_at", station)
			# Route gates, not shortcut-prone station projection, determine
			# completion. Leaving the track cannot silently award a checkpoint.
			if current_m.distance_to(nearest) > active_gate_radius_m:
				continue
			new_gate = next_circuit_gate_index(next_gate, previous_m,current_m,circuit_gates)
		if new_gate==next_gate:continue
		record["next_gate"] = new_gate
		var lap: int = int(record.get("lap",1))
		record["prev_progress"] = circuit_length_m*float(lap-1)+float(circuit_gates[next_gate].get("station",circuit_length_m)) if active_mixed_grade or active_custom_gates else circuit_length_m * (float(lap-1) + float(next_gate + 1) / float(circuit_gates.size()))
		if next_gate != circuit_gates.size() - 1:
			if active_mixed_grade or active_custom_gates:_publish();queue_redraw()
			continue
		if lap < active_laps:
			record["lap"] = lap + 1
			record["next_gate"] = 0
			if active_mixed_grade or active_custom_gates:_publish();queue_redraw()
			continue
		var elapsed_ms := now - started_ms
		if elapsed_ms < _minimum_finish_ms():
			_host_forfeit(int(id), "Impossible circuit lap time")
			continue
		if _contest()=="drift" and record.get("score",0)<active_reward_settings.get("drift_goal",500):
			_host_forfeit(int(id),"Drift target missed")
			continue
		var center: Vector2 = circuit_gates[next_gate]["position"]
		var tangent: Vector2 = circuit_gates[next_gate]["forward"]
		var moved := current_m - previous_m
		var crossing_fraction := clampf(-(previous_m - center).dot(tangent) / \
			maxf(0.0001, moved.dot(tangent)), 0.0, 1.0)
		record["status"] = "finished"
		record["ms"] = maxi(0, elapsed_ms - roundi((1.0 - crossing_fraction) * \
			dt * 1000.0))
		_publish()
	_host_check_done()

func _host_evaluate_street(dt: float) -> void:
	if street_navigation == null or street_gates.is_empty():
		_host_cancel()
		return
	var now := Time.get_ticks_msec()
	for id in entries.keys():
		var record: Dictionary = entries[id]
		if str(record.get("status", "")) != "racing":
			continue
		var car := _car_for(int(id))
		if not is_instance_valid(car):
			_host_forfeit(int(id), "Vehicle unavailable")
			continue
		var prior_px: Vector2 = record.get("prev_position", car.global_position)
		var current_px: Vector2 = car.global_position
		if not legal_step(prior_px, current_px, car.linear_velocity, dt):
			_host_forfeit(int(id), "Invalid position jump")
			continue
		record["prev_position"] = current_px
		var level_pair := _record_level_pair(record, car)
		var current_m := current_px / PPM
		var prior_m := prior_px / PPM
		var station := float(street_navigation.call("station_at", current_m))
		var nearest: Vector2 = street_navigation.call("point_at", station)
		if not level_pair or current_m.distance_to(nearest) > active_off_route_limit_m:
			record["off_route_seconds"] = float(record.get("off_route_seconds", 0.0)) + dt
			if float(record["off_route_seconds"]) >= STREET_OFF_ROUTE_GRACE_S:
				_host_forfeit(int(id), "Left street race route")
			continue
		record["off_route_seconds"] = 0.0
		var next_gate := int(record.get("next_gate", 0))
		if next_gate < 0 or next_gate >= street_gates.size():
			_host_forfeit(int(id), "Invalid checkpoint state")
			continue
		if not passed_directional_gate(prior_m, current_m, street_gates[next_gate],
				active_gate_radius_m):
			continue
		record["next_gate"] = next_gate + 1
		record["prev_progress"] = float(street_gates[next_gate].get("station",street_length_m)) if active_custom_gates else street_length_m * float(next_gate + 1) / float(street_gates.size())
		if next_gate < street_gates.size() - 1:
			if active_custom_gates:_publish();queue_redraw()
			continue
		var elapsed_ms := now - started_ms
		if elapsed_ms < _minimum_finish_ms():
			_host_forfeit(int(id), "Impossible street race finish")
			continue
		if _contest()=="drift" and record.get("score",0)<active_reward_settings.get("drift_goal",500):
			_host_forfeit(int(id),"Drift target missed")
			continue
		var center: Vector2 = street_gates[next_gate]["position"]
		var forward: Vector2 = street_gates[next_gate]["forward"]
		var crossed := current_m - prior_m
		var fraction := clampf(-(prior_m - center).dot(forward) /
			maxf(0.0001, crossed.dot(forward)), 0.0, 1.0)
		record["status"] = "finished"
		record["ms"] = maxi(0, elapsed_ms - roundi((1.0 - fraction) * dt * 1000.0))
		_publish()
	_host_check_done()

func _can_watch()->bool:
	if state!="running" or session==null or not session.active or _contest()!="elimination":return false
	var row:Dictionary=entries.get(session.own_id(),{})
	return int(row.get("cut_place",0))>0 and is_instance_valid(online_world.local_vehicle) and online_world.local_vehicle.linear_velocity.length()<1.0

func _return_view()->void:
	if watching!=0 and is_instance_valid(view_camera):view_camera.call("watch_car",null)
	view_camera=null
	watching=0

func _cycle_view()->void:
	if not _can_watch():
		_return_view()
		return
	var ids:=entries.keys()
	ids.sort()
	for id in ids:
		if id<=watching or entries[id].get("status")!="racing":continue
		var car:=online_world.peer_cars.get(id) as VehicleController2D
		if not is_instance_valid(car):continue
		var camera:=get_tree().get_first_node_in_group("player_camera") as Camera2D
		if camera==null or not camera.has_method("watch_car") or camera.get("target")!=online_world.local_vehicle:break
		watching=id
		view_camera=camera
		camera.call("watch_car",car)
		return
	_return_view()

func _exit_tree()->void:
	_release_grid_cars()
	_return_view()

func _sync_view_layer(layer: int) -> void:
	_view_layer = layer
	z_index = Elevation.UNDERGROUND_VEHICLE_OFFSET + 6 if layer < 0 else 6 + layer * 16
	if is_instance_valid(race_guidance):
		race_guidance.z_index = z_index
	queue_redraw()

func _physics_process(dt: float) -> void:
	if watching!=0 and (not _can_watch() or entries.get(watching,{}).get("status")!="racing" or not is_instance_valid(online_world.peer_cars.get(watching)) or Input.is_action_pressed("throttle")):
		_return_view()
	if not available or session == null or not session.active:
		return
	if session.hosting:
		var now:=Time.get_ticks_msec()
		if now>=_reconnect_poll_ms:
			_reconnect_poll_ms=now+100
			_flush_reconnect_receipts()
		match state:
			"lobby":
				if not dynamic_offer_id.is_empty() and str(online_world.dynamic_active("race",event_id).get("id","")) != dynamic_offer_id:
					_host_cancel()
			"countdown":
				for id in entries:
					if str(entries[id].get("status",""))!="staged":continue
					var car := _car_for(int(id))
					if not is_instance_valid(car) or not car.race_grid_owned_by(self):
						_host_cancel();return
					car.command = Vector4.ZERO
					car.nitrous_requested = false
					if not _stage_level_ok(car) or car.global_position.distance_to(
							(Grid.point(_countdown_slots[id]) if
							_countdown_slots[id] is Dictionary else
							_countdown_slots.get(id, car.global_position)) * PPM) > \
							START_MOVE_TOLERANCE_M * PPM:
						_host_cancel()
						return
				if Time.get_ticks_msec() >= countdown_deadline:
					_host_green()
			"running":
				_host_evaluate(dt)
				if dynamic_escape_deadline>0 and not dynamic_clean_escape and Time.get_ticks_msec()>=dynamic_escape_deadline:
					_host_cancel()
				if state == "running" and Time.get_ticks_msec() - started_ms >= \
						_time_limit_ms():
					for id in entries.keys():
						if str(entries[id].get("status", "")) == "racing":
							entries[id]["status"] = "dnf"
							entries[id]["reason"] = "Time limit"
					_host_check_done()
			"results", "aborted":
				if results_until_ms > 0 and \
						Time.get_ticks_msec() >= results_until_ms:
					state = "idle"
					entries.clear()
					_status = ""
					_publish()
		_progress_elapsed += dt
		_sync_elapsed += dt
		if state == "running" and _progress_elapsed >= (0.16 if _contest() in ["drift","elimination"] else 0.5):
			_progress_elapsed = 0.0
			_send_progress()
		if state in ["lobby", "countdown", "running", "results", "aborted"] and \
				_sync_elapsed >= 2.0:
			_sync_elapsed = 0.0
			_publish()
	var next_view: int = int(online_world.world.get("viewed_road_layer"))
	if next_view != _view_layer:
		_sync_view_layer(next_view)
	if is_instance_valid(race_guidance):
		race_guidance.call("set_guidance",
			street_navigation if event_kind == "street" else circuit_navigation,
			online_world.local_vehicle, event_kind in ["circuit", "street"] and
			state in ["countdown", "running"] and not active_mixed_grade and _view_layer == active_road_layer)
	_ui_elapsed += dt
	if _ui_elapsed >= 0.16:
		_ui_elapsed = 0.0
		_refresh_ui()

func _send_progress() -> void:
	var progress: Dictionary = {}
	for id in entries:
		if not entries[id].has("prev_progress"):
			continue
		progress[id] = roundi(maxf(0.0,
			float(entries[id]["prev_progress"])))
		if _contest() in ["drift","elimination"]:
			progress[id]=[progress[id],int(entries[id].get("score",0)),str(entries[id].get("combo",""))]
	for id in session.world_ready_peers:
		if _is_connected(int(id)):
			_race_progress.rpc_id(int(id), race_id, progress)

@rpc("authority", "unreliable_ordered")
func _race_progress(received_race: int, progress: Dictionary) -> void:
	if session.hosting or received_race != race_id or state != "running":
		return
	for id in progress:
		if not entries.has(id) or entries[id].get("status")!="racing":continue
		var row:Variant=progress[id]
		if row is Array and row.size()==3 and _contest() in ["drift","elimination"]:
			if not row[1] is int or not row[2] is String:continue
			if row[1]<int(entries[id].get("score",0)) or row[1]>2147483647:continue
			entries[id].score=row[1]
			entries[id].combo=row[2].left(96)
			row=row[0]
		if typeof(row)==TYPE_INT:
			entries[id]["prev_progress"] = clampi(int(row), 0, ceili(maxf(500.0, maxf(street_length_m, circuit_length_m*float(active_laps if active_mixed_grade else 1)))))

func _public_entries() -> Dictionary:
	var safe: Dictionary = {}
	for id in entries:
		var data: Dictionary = entries[id]
		safe[id] = {"name": str(data.get("name", "Driver")),
			"ready": bool(data.get("ready", false)),
			"status": str(data.get("status", "waiting")),
			"ms": int(data.get("ms", 0)),
			"score":int(data.get("score",0)),
			"cut_place":int(data.get("cut_place",0)),
			"cut_ms":int(data.get("cut_ms",0)),
			"gate_cleared":bool(data.get("gate_cleared",false)),
			"combo":str(data.get("combo","")),
			"reason": str(data.get("reason", "")),
			"car_id": str(data.get("car_id", "")),
			"prev_progress": roundi(float(data.get("prev_progress", 0.0)))}
		if active_mixed_grade:
			safe[id]["next_gate"]=int(data.get("next_gate",0))
			safe[id]["lap"]=int(data.get("lap",1))
	return safe

func _race_state_payload()->Dictionary:
	return {
		"race": race_id,
		"event": event_id,
		"dynamic_offer": dynamic_offer_id,
		"dynamic_run": dynamic_run_id,
		"state": state,
		"entries": _public_entries(),
		"results": results.duplicate(true),
		"standings": standings.duplicate(true),
		"slots": _countdown_slots.duplicate(true) if state == "countdown" else {},
		"remaining_ms": maxi(0, countdown_deadline - Time.get_ticks_msec())
			if state == "countdown" else 0,
		"cut":maxi(0,next_cut_ms-Time.get_ticks_msec()) if state=="running" and _contest()=="elimination" else 0,
		"status": _status}

func _publish() -> void:
	if not session.hosting or not session.active:
		return
	# Replay an earned, older receipt before any newer live race state.
	_flush_reconnect_receipts()
	_sync_custom_guidance()
	var payload:=_race_state_payload()
	for id in session.world_ready_peers:
		if _is_connected(int(id)):
			_race_state.rpc_id(int(id), payload)
	_report_result_state()
	_refresh_ui()

@rpc("authority", "reliable")
func _race_state(payload: Dictionary) -> void:
	if session.hosting or not session.active or payload.size() > 14:
		return
	# Applying a grid teleport, input mode and HUD during ENet's RPC poll
	# can re-enter physics/scene updates. Defer all mutations to the main
	# SceneTree phase while preserving reliable host packet ordering.
	call_deferred("_apply_race_state", payload.duplicate(true))

func _apply_race_state(payload: Dictionary) -> void:
	if session == null or session.hosting or not session.active:
		return
	# Optional authority-only receipt message. Older clients safely ignore
	# the unfamiliar state; it never mutates a current race or its grid.
	if payload.get("state","")=="receipt":
		_award_reconnect_receipt(payload)
		return
	var new_race := int(payload.get("race", -1))
	if new_race < race_id:
		return
	var next_state := str(payload.get("state", ""))
	if next_state not in ["idle", "lobby", "countdown", "running",
			"results", "aborted"]:
		return
	var incoming_event := str(payload.get("event", ""))
	var incoming_offer:=str(payload.get("dynamic_offer",""))
	var incoming_run:=str(payload.get("dynamic_run",""))
	if not incoming_offer.is_empty() and not online_world.valid_dynamic_id(incoming_offer,"race",incoming_event):return
	if not incoming_run.is_empty() and incoming_run!=incoming_offer:return
	if new_race==race_id and not dynamic_run_id.is_empty() and incoming_run!=dynamic_run_id:return
	if not _configure_event(incoming_event,not incoming_offer.is_empty()):
		return
	var previous := state
	var old_race := race_id
	race_id = new_race
	dynamic_offer_id = str(payload.get("dynamic_offer","")).left(128)
	dynamic_run_id = str(payload.get("dynamic_run","")).left(128)
	state = next_state
	var cut:=clampi(int(payload.get("cut",0)),0,300000)
	next_cut_ms=Time.get_ticks_msec()+cut if cut>0 else 0
	entries = (payload.get("entries", {}) as Dictionary).duplicate(true)
	_sync_custom_guidance()
	if active_mixed_grade or active_custom_gates:queue_redraw()
	results = (payload.get("results", []) as Array).duplicate(true)
	if payload.get("standings", {}) is Dictionary:
		standings = (payload.get("standings", {}) as Dictionary).duplicate(true)
	if new_race != old_race:
		_last_reward_message = ""
	_status = str(payload.get("status", "")).substr(0, 220)
	if next_state == "results":
		# The authority RPC settles the final results. All reward values
		# are recomputed on each driver's own installation, never trusted
		# from network payout numbers.
		_award_own_finish()
	_report_result_state()
	var local:=online_world.local_vehicle as VehicleController2D
	var me:=int(session.own_id())
	var staged:bool=next_state=="countdown" and str(entries.get(me,{}).get("status",""))=="staged"
	if staged:
		if previous!="countdown" or old_race!=race_id or not local.race_grid_owned_by(self):
			# Only actual participants snap; spectators never lose input.
			var slots:Dictionary=payload.get("slots",{})
			var my_slot:Variant=slots.get(me)
			var valid_pose:bool=false
			if my_slot is Dictionary:valid_pose=_stage_pose(local,my_slot)
			elif my_slot is Vector2:valid_pose=_stage_pose(local,Grid.pose(my_slot,direction))
			if not valid_pose or not _hold_grid_car(local):
				_status="Start grid unsupported on this level; requesting forfeit."
				_request_forfeit.rpc_id(1,race_id)
		var half_rtt:=clampi(int(session.network_stats().get("rtt_ms",0))/2,0,200)
		_client_countdown_end_ms=Time.get_ticks_msec()+maxi(0,int(payload.get("remaining_ms",0))-half_rtt)
	elif _local_grid_engaged:_release_grid_cars()
	_refresh_ui()
	authoritative_state_applied.emit(race_id,state)

## Exactly one local, durable career prize for each host-verified finish.
## Results are replicated reliably and can be retried after a save failure.
func _race_hud_key()->String:
	return "mp:"+str(session.reward_session_id).sha256_text()+":"+str(race_id) if is_instance_valid(session) and session.active and race_id>0 and session.valid_secret(session.reward_session_id) else ""

func _show_race_result(phase:String,outcome:String,place:int=0,receipt:Dictionary={},note:String="",metadata:Dictionary={})->void:
	var hud:=ResultsHUD.find_for(self);var key:=_race_hud_key()
	if is_instance_valid(hud) and not key.is_empty():hud.present(key,phase,_event_title(event_id),outcome,place,receipt,note,metadata)

func _report_result_state()->void:
	if session==null or not session.active:return
	var me:=int(session.own_id())
	if not entries.has(me):return # Spectators never receive result cards.
	var key:=_race_hud_key()
	if state in ["countdown","running"]:_hud_participation_key=key
	if state=="aborted" and not key.is_empty() and _hud_participation_key==key:
		_show_race_result("final","RACE CANCELLED",0,{},"NO REWARDS")
	elif state=="running" and str(entries[me].get("status",""))=="finished":
		if not dynamic_run_id.is_empty() and str(entries.get(1,{}).get("status",""))=="finished" and entries.values().all(func(row:Variant):return row is Dictionary and str(row.get("status","")) in ["finished","dnf"]):
			_show_race_result("pending","FINISH VERIFIED",0,{},"HOST MUST ESCAPE POLICE · NO REWARDS YET")
		else:_show_race_result("awaiting","FINISH VERIFIED",0,{},"AWAITING RESULTS · NO REWARDS YET")

func _award_own_finish() -> void:
	if state != "results" or session == null or not session.active or \
			not session.valid_secret(session.reward_session_id):
		return
	if _last_reward_race_id == race_id and not _last_reward_message.is_empty() and \
			not _last_reward_message.begins_with("REWARD SAVE FAILED"):
		return
	var personal_id: int = int(session.own_id())
	var finisher: Dictionary = Rewards.confirmed_finisher(entries,results,personal_id,_contest()=="drift")
	if finisher.is_empty() and _contest()=="elimination":
		finisher=Rewards.confirmed_cut(entries,results,personal_id,int(active_reward_settings.get("cut_seconds",30)))
	if finisher.is_empty():
		# Only a host-confirmed own entry marked DNF receives a no-reward
		# result. A spectator or malformed/incomplete set gets nothing.
		if entries.has(personal_id) and str(entries[personal_id].get("status",""))=="dnf":
			_show_race_result("final","DNF",0,{},str(entries[personal_id].get("reason","Did not finish"))+" · NO REWARDS")
		return
	var game: Node = online_world.get_parent()
	var owned: VehicleOwnership = game.get("vehicle_ownership") as VehicleOwnership
	if not is_instance_valid(owned):
		return
	var hud:=ResultsHUD.find_for(self)
	var car_id:=str(finisher.car_id)
	var before:=ResultsHUD.snapshot(owned,car_id)
	if is_instance_valid(hud):hud.begin_receipt()
	var receipt: Dictionary = owned.record_multiplayer_race(
		session.reward_session_id,race_id,int(finisher.place),int(finisher.ms),
		event_kind,str(finisher.car_id),active_reward_settings,int(entries[personal_id].get("score",0)),str(session.world_identity.get("id","unknown")),bool(finisher.get("cut",false)),not dynamic_run_id.is_empty())
	var metadata:Dictionary=hud.end_receipt() if is_instance_valid(hud) else {}
	var display:=ResultsHUD.actual_receipt(receipt,before,owned,car_id)
	var place:=int(finisher.place)
	var outcome:="ELIMINATED" if bool(finisher.get("cut",false)) else ("VICTORY" if place==1 else "DEFEAT")
	var note:="%.2f SECONDS"%(float(finisher.ms)/1000.0)
	if _contest()=="drift":note+=" · %d DRIFT POINTS"%int(entries[personal_id].get("score",0))
	_last_reward_race_id = race_id
	match str(receipt.get("result","")):
		"completed":
			_show_race_result("final",outcome,place,display,note,metadata)
			var part: Dictionary = receipt.get("part",{})
			_last_reward_message = "CAREER +%s  +%d DRIVER XP  +%d CAR XP" % [
				VehicleOwnership.dollars(int(receipt.get("cash",0))),
				int(receipt.get("player_xp",0)),int(receipt.get("car_xp",0))]
			_last_reward_message += " / +%d REP" % int(receipt.get("underground_rep",0))
			if not part.is_empty():
				_last_reward_message += "  /  PART: %s" % str(part.get("name","UPGRADE"))
		"already_claimed":
			_last_reward_message = "CAREER REWARD ALREADY COLLECTED"
		"save_failed":
			_show_race_result("saving",outcome,place,{},"SAVING REWARD · NO REWARDS YET")
			_last_reward_message = "REWARD SAVE FAILED - RETRYING"
		_:
			_show_race_result("final",outcome,place,{},"REWARD NOT PAID")
			_last_reward_message = "REWARD NOT PAID: " + str(receipt.get("result","invalid"))

## Keep only host-verified terminal result sets. An authenticated resumed
## seat retains its original peer ID inside the historical standings so a
## new ENet ID cannot change a tied placing or select another driver's prize.
func _cache_reconnect_receipts()->void:
	if not session.hosting or state!="results":return
	var now:=Time.get_ticks_msec()
	for id in entries:
		if int(id)==1:continue
		var seat:String=session.reconnect_seat_key(int(id))
		if seat.is_empty():continue
		var confirmed:=Rewards.confirmed_finisher(entries,results,int(id),_contest()=="drift")
		if confirmed.is_empty() and _contest()=="elimination":
			confirmed=Rewards.confirmed_cut(entries,results,int(id),int(active_reward_settings.get("cut_seconds",30)))
		if confirmed.is_empty():continue
		var payload:Dictionary={"state":"receipt","race":race_id,"event":event_id,
			"dynamic_offer":dynamic_offer_id,"dynamic_run":dynamic_run_id,
			"receipt_session":session.reward_session_id,"receipt_for":int(id),
			"entries":_public_entries(),"results":results.duplicate(true)}
		_reconnect_receipts[seat]={"peer":int(id),"payload":payload,
			"expires":now+session.RECONNECT_GRACE_MS,
			"hard_expiry":results_until_ms+session.RECONNECT_GRACE_MS,"next_ms":0,
			"replay":session.disconnected_since.has(id)}

func _flush_reconnect_receipts()->void:
	if not session.hosting or not session.active:return
	var now:=Time.get_ticks_msec()
	for seat in _reconnect_receipts.keys():
		var row:Dictionary=_reconnect_receipts[seat]
		var id:=int(row.peer)
		if int(row.expires)<=now or not session.players.has(id) or session.reconnect_seat_key(id)!=seat:
			_reconnect_receipts.erase(seat)
			continue
		if bool(row.replay) and now>=int(row.next_ms) and _is_connected(id):
			_race_state.rpc_id(id,row.payload)
			# A failed local save may be retried, but durable career claims
			# make repeated receipts inert. No guest acknowledgement is trusted.
			row.next_ms=now+2000
	# A reconnect after the visible result has expired must still receive
	# today's actual idle/active state rather than remain stuck in old green.
	for id in _reconnect_state_peers.keys():
		if now>=int(_reconnect_state_peers[id]) or not session.players.has(id):
			_reconnect_state_peers.erase(id)
		elif _is_connected(int(id)):
			_race_state.rpc_id(int(id),_race_state_payload())
			_reconnect_state_peers.erase(id)

func _award_reconnect_receipt(payload:Dictionary)->void:
	if session==null or session.hosting or not session.active or not session.valid_secret(session.reward_session_id) or payload.get("receipt_session","")!=session.reward_session_id:return
	var number:Variant=payload.get("race")
	var original_peer:Variant=payload.get("receipt_for")
	if not number is int or number<1 or number>1000000000 or not original_peer is int or original_peer<=1 or not session.is_previous_authenticated_peer(original_peer):return
	var key:=str(payload.get("event",""))
	var offer:=str(payload.get("dynamic_offer",""))
	var run:=str(payload.get("dynamic_run",""))
	if offer!=run or (not run.is_empty() and not online_world.valid_dynamic_id(run,"race",key)):return
	var event:Dictionary=(dynamic_race_events if not run.is_empty() else race_events).get(key,{})
	if event.is_empty():return
	var rows:Variant=payload.get("entries")
	var finishers:Variant=payload.get("results")
	if not rows is Dictionary or not finishers is Array or rows.size()>4 or finishers.size()>4:return
	for id in rows:
		if not id is int or id<=0 or not rows[id] is Dictionary:return
	var settings:Dictionary=event.get("reward_settings",{})
	var contest:=str(settings.get("competition","standard"))
	var confirmed:=Rewards.confirmed_finisher(rows,finishers,original_peer,contest=="drift")
	if confirmed.is_empty() and contest=="elimination":
		confirmed=Rewards.confirmed_cut(rows,finishers,original_peer,int(settings.get("cut_seconds",30)))
	if confirmed.is_empty():return
	var game:Node=online_world.get_parent()
	var owned:VehicleOwnership=game.get("vehicle_ownership") as VehicleOwnership
	if not is_instance_valid(owned):return
	var car_id:=str(confirmed.car_id)
	# High-water is persisted by the exact same ordinary receipt function.
	if int(owned.multiplayer_claims.get(session.reward_session_id,0))>=int(number):return
	var hud:=ResultsHUD.find_for(self)
	var before:=ResultsHUD.snapshot(owned,car_id)
	if is_instance_valid(hud):hud.begin_receipt()
	var receipt:=owned.record_multiplayer_race(session.reward_session_id,int(number),
		int(confirmed.place),int(confirmed.ms),str(event.kind),car_id,settings,
		int(rows[original_peer].get("score",0)),str(session.world_identity.get("id","unknown")),
		bool(confirmed.get("cut",false)),not run.is_empty())
	var metadata:Dictionary=hud.end_receipt() if is_instance_valid(hud) else {}
	# Do not overwrite the information for a newer live activity.
	if str(receipt.get("result",""))!="completed" or not is_instance_valid(hud) or (race_id>int(number) and state in ["countdown","running"]):return
	var place:=int(confirmed.place)
	var outcome:="ELIMINATED" if bool(confirmed.get("cut",false)) else ("VICTORY" if place==1 else "DEFEAT")
	var display:=ResultsHUD.actual_receipt(receipt,before,owned,car_id)
	var hud_key:="mp:"+str(session.reward_session_id).sha256_text()+":"+str(number)
	hud.present(hud_key,"final",str(event.title),outcome,place,display,
		"RECONNECTED · %.2f SECONDS"%(float(confirmed.ms)/1000.0),metadata)

func _on_roster() -> void:
	if session.hosting and state != "idle":
		for id in entries.keys():
			if not session.players.has(id) and state == "lobby":
				entries.erase(id)
		_publish()

func _on_peer_suspended(id: int) -> void:
	if not session.hosting:
		return
	var now:=Time.get_ticks_msec()
	_reconnect_state_peers[id]=now+session.RECONNECT_GRACE_MS
	var seat:String=session.reconnect_seat_key(id)
	if _reconnect_receipts.has(seat):
		var receipt:Dictionary=_reconnect_receipts[seat]
		receipt.replay=true;receipt.next_ms=0
		receipt.expires=mini(int(receipt.hard_expiry),maxi(int(receipt.expires),now+session.RECONNECT_GRACE_MS))
	if state == "lobby" and entries.erase(id):
		_publish()
	elif state == "countdown" and entries.has(id):
		# Do not go green with a racer who vanished before the start.
		_host_cancel()
	elif state == "running":
		_host_forfeit(id, "Connection lost")

func _on_peer_rebound(previous_id: int, new_id: int) -> void:
	if not session.hosting:return
	_reconnect_state_peers.erase(previous_id)
	_reconnect_state_peers[new_id]=Time.get_ticks_msec()+session.RECONNECT_GRACE_MS
	var seat:String=session.reconnect_seat_key(new_id)
	if _reconnect_receipts.has(seat):
		var receipt:Dictionary=_reconnect_receipts[seat]
		receipt.peer=new_id;receipt.replay=true;receipt.next_ms=0
	# Session points belong to the authenticated driver even when the
	# transient results table has already been cleared.
	if standings.has(previous_id):
		standings[new_id] = standings[previous_id]
		standings.erase(previous_id)
	if not entries.has(previous_id):return
	var record: Dictionary = entries[previous_id]
	entries.erase(previous_id)
	entries[new_id] = record
	if state=="results":results=sorted_finishers(entries,_contest()=="drift")
	_publish()

func _on_reconnect_finished() -> void:
	# The host repeats race state periodically; the reconnecting guest is
	# never permitted to resume a forfeited run or fabricate a finish time.
	if not session.hosting:
		_refresh_ui()

func _on_session_closed(_reason: String) -> void:
	_release_grid_cars()
	_return_view()
	_reconnect_receipts.clear()
	_reconnect_state_peers.clear()
	_reconnect_poll_ms=0
	state = "idle"
	dynamic_offer_id=""
	dynamic_run_id=""
	entries.clear()

## Show the prizes actually active on this route, including authored
## overrides. Every peer calculates this from its installed world archive.
func _reward_preview(key: String) -> String:
	var event: Dictionary = race_events.get(key,{})
	if event.is_empty():
		return ""
	var rules: Dictionary = event.get("reward_settings",{})
	var kind: String = str(event.get("kind",""))
	var top: Dictionary = Rewards.payouts(kind,1,rules)
	if top.is_empty():
		return ""
	return "1st: %s / %d DRIVER XP / %d CAR XP / %s" % [
		VehicleOwnership.dollars(int(top.get("cash",0))),
		int(top.get("player_xp",0)),int(top.get("car_xp",0)),
		preload("res://scripts/vehicle/activity_loot.gd").preview(rules,kind,true,Rewards.part_chance(1,rules))]

func _session_standings_line() -> String:
	var ranked: Array = Standings.ranked(standings)
	if ranked.is_empty():
		return "FRIEND POINTS: 10 / 7 / 5 / 3 by finishing position."
	var lines: Array[String] = []
	for i in mini(4, ranked.size()):
		var item: Dictionary = ranked[i]
		lines.append("%s %d pts" % [
			str(item.get("name", "Driver")), int(item.get("points", 0))])
	return "SESSION STANDINGS: " + " / ".join(lines)

func _refresh_ui() -> void:
	if not available or not is_instance_valid(panel) or session == null:
		return
	var me := int(session.own_id())
	var car := _car_for(1 if session.hosting else me)
	var nearby_event := _nearest_available_event(car) if state == "idle" else event_id
	var can_stage := not nearby_event.is_empty() if state == "idle" else \
		_near_start(car)
	panel.visible = can_stage or state != "idle"
	if not panel.visible:
		return
	watch_button.visible=_can_watch()
	watch_button.text="WATCH" if watching==0 else "NEXT / RETURN"
	host_button.visible = session.hosting
	ready_button.visible = state == "lobby"
	cancel_button.visible = session.hosting and state in ["lobby", "countdown",
		"running"] or not session.hosting and state == "running" and entries.has(me)
	host_button.text = "START RACE" if state == "lobby" else "NEW FRIEND RACE"
	host_button.disabled = (state not in ["idle", "lobby", "results", "aborted"]) or \
		(state == "lobby" and (_ready_count() < 2 or not can_stage)) or \
		(state != "lobby" and not can_stage)
	ready_button.disabled = session.reconnecting or (not can_stage and \
		not entries.has(me))
	ready_button.text = "LEAVE GRID" if entries.has(me) else "JOIN / READY"
	cancel_button.text = "CANCEL" if session.hosting else "FORFEIT"
	var header := "%s / %d-%d FRIENDS" % [
		_event_title(nearby_event), 2, session.MAX_PLAYERS]
	if (state=="idle" and dynamic_race_events.has(nearby_event) and not online_world.dynamic_active("race",nearby_event).is_empty()) or not dynamic_offer_id.is_empty() and state!="idle":
		header = "LIMITED EVENT / "+header+"\n"+DynamicBonus.summary()+" / Host is pursuit target."
	if state in ["idle","lobby"] and not _eligible_model(me,nearby_event):
		host_button.disabled=true
		ready_button.disabled=true
		status_label.text=header+"\nThis event requires a different vehicle model."
		return
	match state:
		"idle":
			status_label.text = header + \
				"\nPark by the race start. Host: NEW FRIEND RACE." + \
				"\nDrag, circuit or street sprint. " + _session_standings_line() + \
				"\n" + _reward_preview(nearby_event)
		"lobby":
			var listed := []
			for id in entries:
				listed.append("%s: %s" % [str(entries[id].get("name", "Driver")),
					"READY" if bool(entries[id].get("ready", false)) else "WAITING"])
			status_label.text = header + "\n" + ", ".join(listed) + \
				"\n" + _status + "\n" + _reward_preview(event_id)
		"countdown":
			status_label.text=header+"\nWAIT FOR GREEN / RACERS HELD"
		"running":
			var listing := []
			for id in entries:
				var driver: Dictionary = entries[id]
				listing.append("%s: %s" % [str(driver.get("name", "Driver")),
					"%.0f m" % float(driver.get("prev_progress", 0))
					if str(driver.get("status", "")) == "racing" else
					str(driver.get("status", "")).to_upper()])
			status_label.text = header + "\nRACE LIVE / " + \
				", ".join(listing) + \
				("\nAll circuit checkpoints required." if event_kind in \
				["circuit", "street"] else "\nHost validates each finish.")
			var mine:Dictionary=entries.get(me,{})
			if dynamic_escape_deadline>0 or not dynamic_run_id.is_empty():status_label.text+="\n"+_status
			if watching!=0:status_label.text+="\nWatching "+str(entries.get(watching,{}).get("name","rival"))+"   /   Throttle to return"
			if _contest()=="drift":
				var wallet:=online_world.get_parent().get("vehicle_ownership") as VehicleOwnership
				var key:="online/%s/%s@%s"%[session.world_identity.get("id","unknown"),active_reward_settings.get("id",event_kind),mine.get("car_id","")]
				var best:=int(wallet.tour.drift.get(key,0)) if is_instance_valid(wallet) else 0
				status_label.text+="\n%s   /   Target %d   /   PB %d"%[mine.get("combo",""),active_reward_settings.get("drift_goal",500),best]
			elif _contest()=="elimination":
				status_label.text+="\n"+(str(mine.get("reason","Spectating")) if mine.get("status","")!="racing" else str(mine.get("combo",""))+("   /   Cut in %ds"%ceili((next_cut_ms-Time.get_ticks_msec())*.001) if next_cut_ms>0 else "   /   Finish the course"))
		"results":
			# Preserve public match standings and series points for friends;
			# the private career receipt displays only in the timed HUD.
			var lines:=[]
			for i in results.size():
				var finish:Dictionary=results[i]
				var points:=int(standings.get(int(finish.get("id",0)),{}).get("last_points",0))
				lines.append("%d. %s - %.3fs  +%d pts"%[i+1,str(finish.get("name","Driver")),float(finish.get("ms",0))/1000.0,points])
				if _contest()=="drift":lines[-1]+=" (%d drift)"%entries[finish.id].get("score",0)
			for id in entries:
				if str(entries[id].get("status",""))=="dnf":lines.append("%s - %s"%[str(entries[id].get("name","Driver")),str(entries[id].get("reason","DNF")) if _contest()=="elimination" else "DNF"])
			status_label.text=header+"\n"+", ".join(lines)+"\n"+_session_standings_line()
		_:
			status_label.text = header + "\n" + _status

func _local_pending_gate()->Dictionary:
	if state!="running" or event_kind not in ["street","circuit"] or not is_instance_valid(session):return {}
	var row:Dictionary=entries.get(session.own_id(),{})
	var next_gate:=int(row.get("next_gate",-1))
	var gates:Array=circuit_gates if event_kind=="circuit" else street_gates
	if str(row.get("status",""))!="racing" or next_gate<0 or next_gate>=gates.size():return {}
	return gates[next_gate]

func _sync_custom_guidance()->void:
	var route:RefCounted=circuit_navigation if event_kind=="circuit" else street_navigation if event_kind=="street" else null
	if route==null:return
	var gate:=_local_pending_gate() if active_custom_gates else {}
	if gate.has("shape"):
		route.active_gate_shape={"x":gate.position.x,"y":gate.position.y,"shape":gate.shape,"road_layer":int(gate.get("road_layer",active_road_layer))}
	else:route.active_gate_shape={}

func _draw() -> void:
	if not available:
		return
	if active_custom_gates or active_mixed_grade:
		var gate:=_local_pending_gate()
		if not gate.is_empty():
			if int(gate.get("road_layer",active_road_layer))==_view_layer and gate.has("shape"):
				GateShape.draw_gate(self,{"x":gate.position.x,"y":gate.position.y,"shape":gate.shape},PPM,Color("#4ee8dc"),4)
			elif active_mixed_grade and int(gate.road_layer)==_view_layer:
				var center:Vector2=gate.position*PPM
				var side:Vector2=Vector2(gate.forward).orthogonal()*float(gate.radius)*PPM
				draw_line(center-side,center+side,Color(0.18,.92,.98,.95),4.0,true)
				draw_circle(center-side,6.0,Color(0.18,.92,.98,.95));draw_circle(center+side,6.0,Color(0.18,.92,.98,.95))
	# Every placed Map Builder race becomes visible in the shared world.
	for key in race_events:
		var record:Dictionary=race_events[key]
		if int(record.get("signup_layer",record.get("road_layer",0))) != _view_layer:continue
		var shape:Dictionary=record.get("start_shape",{})
		if not shape.is_empty():
			GateShape.draw_gate(self,shape,PPM,Color("#ef7929"),3)
		else:
			var x:Vector2=Vector2(record.get("signup",record["start"]))*PPM
			var radius:=float(record.get("stage_radius",STAGE_RADIUS_M))*PPM
			draw_circle(x,radius,Color(0.98,0.48,0.16,0.04))
			draw_arc(x,radius,0,TAU,72,Color(0.92,0.44,0.16,0.65),2.0,true)
