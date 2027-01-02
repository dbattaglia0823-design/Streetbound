class_name MorrowCoast
extends Node2D
## Metre-authored world; cached 192m chunks, a 64m surface index and local blockers.
const Guardrails=preload("res://scripts/world/guardrail_geometry.gd")
const RoadJump = preload("res://scripts/world/road_jump.gd")
const Elevation = preload("res://scripts/world/road_elevation.gd")
const TunnelTerrainArt = preload("res://scripts/world/coast_tunnel_terrain.gd")
const Chunk = preload("res://scripts/world/coast_chunk.gd")
const ExteriorTerrain = preload("res://scripts/world/map_edge_terrain.gd")
const TireMarks = preload("res://scripts/world/tire_marks.gd")
const TireTrailSampler = preload("res://scripts/world/vehicle_tire_trails.gd")
const MapGeometry = preload("res://scripts/world/map_geometry.gd")
const GarageGeometry = preload("res://scripts/world/garage_geometry.gd")
const ParkingAccess = preload("res://scripts/world/parking_access.gd")
const DowntownPilot = preload("res://scripts/world/downtown_block_pilot.gd")
const RoadWidthAdaptation = preload("res://scripts/world/road_width_adaptation.gd")
const WalkwayDimensions = preload("res://scripts/world/urban_walkways.gd")
const AutomaticBridges=preload("res://scripts/world/automatic_road_bridges.gd")
const Mountains=preload("res://scripts/world/mountain_barrier_world.gd")
const RenderHealth = preload("res://scripts/world/world_render_health.gd")
const ArchivePreparation=preload("res://scripts/world/world_archive_preparation.gd")
const WorldPublication=preload("res://scripts/world/world_publication.gd")
const DiagnosticsDock = preload("res://scripts/ui/diagnostics_dock.gd")
const QAReport = preload("res://scripts/dev/qa_report.gd")
const FinishRules=preload("res://scripts/world/environment_finishing_rules.gd")
const PPM := 20.0
var data: Dictionary
## Artwork-only post phases, indexed once; never part of canonical archive props.
var guardrail_art_post_phases:Dictionary={}
var guardrail_art_terminal_ends:Dictionary={}
# Override is set before add_child(): either an isolated Test Drive in
# user:// or the checked-in published custom world in res://.
var archive_override_path: String=""
var loaded_archive_path: String=""
var loaded_archive_sha: String=""
const AuthoredHeight=preload("res://scripts/world/authored_height_field.gd")
var authored_height_texture: ImageTexture
var exterior_terrain: Node2D
var _custom_terrain_polygons: Array[PackedVector2Array]=[]
var _custom_terrain_bounds: Array[Rect2]=[]
var _terrain_cell_candidates: Dictionary={}
const TERRAIN_CANDIDATE_CACHE_LIMIT := 256
const RENDER_TARGET_FPS := 144
const RENDER_BUDGET_MS := 1000.0/RENDER_TARGET_FPS
var player_garage_prop: Dictionary = {}
var dealerships: Node2D
var chunk_m := 192.0
## Standalone editor uses the same map data with no gameplay chunk physics.
var editor_render_only := false
var vehicle: VehicleController2D
# Optional second live camera/player keeps two 3x3 stream neighborhoods active.
var secondary_stream_vehicle: VehicleController2D
var secondary_current_cell := Vector2i(-999,-999)
var tire_marks: TireMarks2D
var chunks: Dictionary = {}
# Opt-in editor Test Drive measurements, not active during normal play.
var profile_enabled:=false
var profile_cells: Dictionary={}

func _profile_cell(index: Vector2i) -> Dictionary:
	if not profile_cells.has(index):
		profile_cells[index]={"build_usec":0,"builds":0,"frames":0,"frame_sum_ms":0.0,"frame_peak_ms":0.0,"cpu_sum_ms":0.0,"draw_peak":0}
	return profile_cells[index]
var pending: Array[Vector2i] = []
var current_cell := Vector2i(-999,-999)
var surface_queries := 0
var segment_tests := 0
var segment_stations := PackedFloat64Array()
var has_road_elevation := false
var road_lengths_m := PackedFloat64Array()
var _elevation_connections: Dictionary = {}
var viewed_road_layer := 0
var underground_backdrop: Polygon2D
var overhead_road_layer := 0
var tunnel_portals: Dictionary = {}
var tunnel_portal_roads: Dictionary = {}
var tunnel_terrain_plans: Dictionary = {}
var jumps_by_road: Dictionary = {}
var _jump_cells: Dictionary = {}
var _last_overhead_check := Vector2.INF
var bridge_diagnostics: Dictionary={}
var mountain_diagnostics: Dictionary={}
var mountain_art_cache: Dictionary={}
var max_chunk_build_usec := 0
var slowest_chunk:Dictionary={}
var stream_build_usec := 0
var mark_clock := 0.0
## 0 = clear, 1 = heavy rain. Optional on any published or Test Drive archive.
var rain_intensity := 0.0
var _environment_wetness:=0.0
var living_world: Node
var _finish_clock:=0.0
var _environment_night:=0.0
var _environment_regions: Array[Dictionary]=[]
var _finish_preview: CanvasModulate
var _junction_grid: Dictionary = {}
var _junction_polygons: Array[PackedVector2Array] = []
var _apron_grid: Dictionary = {}
# Immutable road-strip geometry plus a bounded fine-cell candidate cache.
# The baked coarse index stays authoritative; fine buckets only eliminate
# capsules that cannot touch the query cell, preserving original priority.
const STRIP_CACHE_LIMIT:=4096
var _strip_a:=PackedVector2Array()
var _strip_b:=PackedVector2Array()
var _strip_radius_sq:=PackedFloat64Array()
var _strip_walk_sq:=PackedFloat64Array()
var _strip_surface:=PackedStringArray()
var _strip_bounds:Array[Rect2]=[]
var _strip_candidates:Dictionary={}
var _strip_ring:Array[Vector4i]=[]
var _strip_ring_cursor:=0

## Per-road indexed curb cutouts for authored parking lots.
var parking_road_openings: Dictionary = {}
var boardwalk_path := PackedVector2Array()
## Cached boardwalk coverage avoids expensive shoreline clipping in inland
## streamed cells; coverage is expanded to include planks and rail overhang.
var _boardwalk_cells: Dictionary = {}
var chunk_build_count := 0
var cached_chunk_reuses := 0
var predicted_chunk_builds:=0
var _prefetch_clock:=0.0
## Optional developer-only diagnostics; no label or per-frame monitors
## are created or sampled until F7 is requested.
var performance_debug_enabled := false
var performance_hud: CanvasLayer
var performance_label: Label
var performance_panel: PanelContainer
var archive_audit: Dictionary = {}
var failed_chunks: Dictionary = {}
var initialization_complete := false
var _performance_clock := 0.0
var _qa_export_status := ""
var debug_geometry_enabled := false
var debug_hud: CanvasLayer
var debug_label: Label
var _debug_clock := 0.0

var archive_parse_ms:=0.0
var world_init_ms:=0.0
var prepared_archive_used:=false
var prepared_geometry_used:=false
var geometry_prepare_ms:=0.0
var predictive_streaming:=true
var scenery_shadows:=true
var adaptive_streaming:=true
var _frame_times:=PackedFloat32Array()
var _frame_cursor:=0
var _last_frame_usec:=0
var _prefetch_budget_ms:=20.0
var _warm_predicted_cell:=Vector2i(-999,-999)
var _staged_cell:=Vector2i(-999,-999)
var _staged_chunk: Node2D
var _environment_updates: Array[Vector2i]=[]
var _visual_warm_cells: Array[Vector2i]=[]
var max_stream_slice_usec:=0

func _ready() -> void:
	var startup_started:=Time.get_ticks_usec()
	var path: String=str(WorldPublication.current().archive)
	var testing: bool=false
	var published: bool=true
	if not archive_override_path.is_empty():
		testing=(OS.has_feature("debug") or OS.has_feature("editor")) and \
			archive_override_path.begins_with("user://streetbound-maps/")
		published=WorldPublication.is_published_archive_path(archive_override_path)
		if not testing and not published:
			push_error("Refused a world archive outside the production and Test Drive allowlists")
			return
		path=archive_override_path
	loaded_archive_path=path
	loaded_archive_sha=FileAccess.get_sha256(path)
	var parse_started:=Time.get_ticks_usec()
	var parsed: Variant=null
	var prepared_geometry: Dictionary={}
	if get_tree().has_meta("streetbound_prepared_archive") and not editor_render_only:
		var prepared: Dictionary=get_tree().get_meta("streetbound_prepared_archive")
		get_tree().remove_meta("streetbound_prepared_archive")
		# Consume once, only for the exact validated file. The same archive
		# audit and fallback still run below; no shared mutable world cache.
		if str(prepared.get("path",""))==path and str(prepared.get("sha",""))==FileAccess.get_sha256(path):
			parsed=prepared.get("data");prepared_archive_used=parsed is Dictionary
			prepared_geometry=prepared.get("geometry",{}) if prepared_archive_used else {}
	if not prepared_archive_used:parsed=JSON.parse_string(FileAccess.get_file_as_string(path))
	archive_parse_ms=(Time.get_ticks_usec()-parse_started)/1000.0
	_initialize_archive(parsed,testing,published,prepared_geometry)
	world_init_ms=(Time.get_ticks_usec()-startup_started)/1000.0


func _initialize_archive(parsed: Variant, testing: bool, published: bool, prepared_geometry: Dictionary={}) -> void:
	data=parsed if parsed is Dictionary else {}
	if testing and not bool(data.get("editor_custom_test_drive",false)):
		push_error("Test Drive refused an archive without its Test Drive marker")
		return
	if published and not bool(data.get("editor_published_world",false)):
		# A broken production package must not blank the game or borrow a
		# corrupt custom archive. Fall back to the intact original map.
		push_warning("Published map lacks its production marker; restoring Testing Map for this session")
		loaded_archive_path=WorldPublication.DEFAULT_ARCHIVE
		loaded_archive_sha=FileAccess.get_sha256(loaded_archive_path)
		data=JSON.parse_string(FileAccess.get_file_as_string(loaded_archive_path))
		published=true
		prepared_geometry={}
	archive_audit=prepared_geometry.get("audit",{}) if not prepared_geometry.is_empty() else RenderHealth.audit(data)
	if not archive_audit.compatible and published:
		push_warning("Published world failed validation; falling back to Testing Map: %s"%str(archive_audit.errors))
		loaded_archive_path=WorldPublication.DEFAULT_ARCHIVE
		loaded_archive_sha=FileAccess.get_sha256(loaded_archive_path)
		data=JSON.parse_string(FileAccess.get_file_as_string(loaded_archive_path))
		prepared_geometry={}
		archive_audit=RenderHealth.audit(data)
	if not archive_audit.compatible:
		push_error("World archive rejected: %s"%[str(archive_audit.errors)])
		set_performance_debug(true)
		return
	# The decision cache belongs to the selected archive, not the lifetime of
	# the node. Refresh after fallback/validation and before rendering any cell.
	set_meta("terrain_transition_widths",Chunk.terrain_transition_widths(data.terrain))
	# Road geometry, junction curvature, sidewalk placement and physical
	# surfaces must agree before ANY chunks, traffic, parking or map are built.
	# Runtime adapts the checked-in legacy archive; a newly rebaked archive
	# carries the marker and is not widened twice.
	var geometry_started:=Time.get_ticks_usec()
	prepared_geometry_used=not prepared_geometry.is_empty()
	var geometry: Dictionary=prepared_geometry if prepared_geometry_used else ArchivePreparation.adapt(data)
	bridge_diagnostics=geometry.bridges
	mountain_diagnostics=geometry.mountains
	geometry_prepare_ms=float(geometry.get("geometry_ms",float(Time.get_ticks_usec()-geometry_started)/1000.0))
	_environment_regions=FinishRules.region_profiles(data)
	_index_terrain_cutouts()
	for prop in data.props:
		if GarageGeometry.is_player_garage(prop):
			player_garage_prop = prop
			break
	chunk_m = float(data.chunk_size)
	_rebuild_jump_index()
	# Boardwalks are map-owned geometry, never inferred from a particular
	# retired coastline or absolute world coordinate. Keep the shared
	# streamed drawing and surface helpers for an explicitly supplied path.
	boardwalk_path.clear()
	for raw in data.get("boardwalk_path",[]):
		if not raw is Array or raw.size()!=2:continue
		var point:=Vector2(float(raw[0]),float(raw[1]))
		if point.is_finite():boardwalk_path.append(point)
	# The boardwalk is long, but touches only a handful of 192-metre cells.
	# Index its segment AABBs once instead of intersecting the full
	# shoreline against every inland chunk when driving through the city.
	for i in range(1, boardwalk_path.size()):
		var a: Vector2 = boardwalk_path[i - 1]
		var b: Vector2 = boardwalk_path[i]
		var first := Vector2i(((a.min(b) - Vector2.ONE * 12.0) / chunk_m).floor())
		var last := Vector2i(((a.max(b) + Vector2.ONE * 12.0) / chunk_m).floor())
		for x in range(first.x,last.x + 1):
			for y in range(first.y,last.y + 1):
				_boardwalk_cells[Vector2i(x,y)] = true
	road_lengths_m.resize(data.roads.size())
	has_road_elevation = data.roads.any(func(road: Dictionary) -> bool: return road.has("elevation"))
	if has_road_elevation:
		for pair in data.get("road_connections",[]):
			var first := int(pair[0])
			var last := int(pair[1])
			_elevation_connections[Vector2i(first,last)] = true
			_index_tunnel_portal(first,last)
			_index_tunnel_portal(last,first)
		# Rail-only joins deliberately do not enter the ordinary traffic graph.
		# Register same-source grade sections for player contact and portal art.
		for rail in data.roads:
			if str(rail.kind)!="railway" or not (rail.has("railTunnel") or rail.has("railTunnels")):continue
			for join in rail.get("rail_junctions",[]):
				var first:=int(rail.id)
				var last:=int(join.rail)
				if int(rail.get("editor_grade_source_id",first))!=int(data.roads[last].get("editor_grade_source_id",last)):continue
				_elevation_connections[Vector2i(mini(first,last),maxi(first,last))]=true
				_index_tunnel_portal(first,last)
		_build_tunnel_terrain_plans()
	var station := 0.0
	var last_road := -1
	for segment in data.segments:
		if int(segment.road)!=last_road:
			station=0.0
			last_road=int(segment.road)
		segment_stations.append(station)
		station+=Vector2(float(segment.a[0]),float(segment.a[1])).distance_to(Vector2(float(segment.b[0]),float(segment.b[1])))
		if has_road_elevation:
			road_lengths_m[last_road] = station
	for prop in data.props:
		if not prop.kind in ["lot","forecourt"]:
			continue
		var p := Vector2(float(prop.p[0]),float(prop.p[1]))
		# Resolve the nearest real road once at world load: a source-authored
		# parking lot may face any of four sides, not always -X.
		if str(prop.kind) == "lot":
			# Prefer the nearest physically connectable surface road, not a
			# tunnel underneath the lot or a closer centerline with no valid
			# entrance. This is resolved once at load, not per surface query.
			var road: Dictionary = MapGeometry.nearest_road(self,p * PPM,
				maxf(90.0,Vector2(float(prop.size[0]),float(prop.size[1])).length()*.5+30.0),
				func(candidate: Dictionary,closest_m: Vector2)->bool:
					return ParkingAccess.road_can_connect(candidate) and not ParkingAccess.access_for(prop,closest_m*PPM).is_empty())
			if not road.is_empty():
				var access: Dictionary = ParkingAccess.access_for(
					prop, road.closest_point_px)
				if not access.is_empty():
					var segment_index: int = int(road.get("segment_index", -1))
					if segment_index >= 0:
						var segment: Dictionary = data.segments[segment_index]
						var origin: Vector2 = Vector2(
							float(segment.a[0]), float(segment.a[1]))
						var nearest_m: Vector2 = road.closest_point_px / PPM
						var station_m: float = float(segment_stations[segment_index]) + \
							origin.distance_to(nearest_m)
						var side: float = 1.0 if (p - nearest_m).dot(
							road.normal) >= 0.0 else -1.0
						access["half_width_m"] = ParkingAccess.width_m(prop) * .5 + 1.0
						access["station_m"] = station_m
						access["road_side"] = side
						access["road_id"] = int(road.road_id)
						if not parking_road_openings.has(int(road.road_id)):
							parking_road_openings[int(road.road_id)] = []
						parking_road_openings[int(road.road_id)].append(access)
					prop["road_access"] = access
		if str(prop.kind)=="lot" and (prop.has("parking_outline") or bool(prop.get("editor_clip_pavement",false))):
			prop["stall_blockers"]=ParkingAccess.archive_blockers(prop,data)
		var radius := Vector2(float(prop.size[0]),float(prop.size[1])).length()*.5
		# Include the driveway tongue in the same surface spatial index.
		if prop.has("road_access"):
			radius = maxf(radius, ParkingAccess.v(
				prop.road_access.road).length() + ParkingAccess.width_m(prop))
		var first := Vector2i(((p-Vector2.ONE*radius)/float(data.surface_cell)).floor())
		var last := Vector2i(((p+Vector2.ONE*radius)/float(data.surface_cell)).floor())
		for x in range(first.x,last.x+1):
			for y in range(first.y,last.y+1):
				var key := "%d,%d" % [x,y]
				if not _apron_grid.has(key):
					_apron_grid[key] = []
				_apron_grid[key].append(prop)
	# Index authored terrain in every world, not only custom Test Drive and
	# published maps. Preserve the original source indices and priority.
	for region in data.terrain:
		var shape:=PackedVector2Array()
		for raw in region.points:shape.append(Vector2(float(raw[0]),float(raw[1])))
		_custom_terrain_polygons.append(shape)
		var bounds:=Rect2()
		if not shape.is_empty():
			bounds=Rect2(shape[0],Vector2.ZERO)
			for vertex in shape:bounds=bounds.expand(vertex)
		_custom_terrain_bounds.append(bounds)
	for i in data.junctions.size():
		var j: Dictionary = data.junctions[i]
		var polygon := PackedVector2Array()
		for raw in j.polygon:
			polygon.append(Vector2(float(raw[0]),float(raw[1])))
		_junction_polygons.append(polygon)
		var p := Vector2(float(j.p[0]),float(j.p[1]))
		var cell := Vector2i(((p-Vector2.ONE*float(j.radius))/float(data.surface_cell)).floor())
		var last := Vector2i(((p+Vector2.ONE*float(j.radius))/float(data.surface_cell)).floor())
		for x in range(cell.x,last.x+1):
			for y in range(cell.y,last.y+1):
				var key := "%d,%d" % [x,y]
				if not _junction_grid.has(key):
					_junction_grid[key] = []
				_junction_grid[key].append(i)
	_rebuild_strip_cache()
	authored_height_texture=AuthoredHeight.texture(data.get("terrainHeight",{}))
	# Optional art metadata runs only after the core spatial indices are ready.
	var pilot_center: Variant=data.get("downtown_pilot_center",[])
	if pilot_center is Array and pilot_center.size()==2:
		DowntownPilot.apply(data.props,Vector2(float(pilot_center[0]),float(pilot_center[1])))
	rain_intensity = clampf(float(data.get("rain_intensity",0.0)),0.0,1.0)
	tire_marks = TireMarks.new()
	# Above asphalt and lane paint, below roadside props and player cars.
	tire_marks.z_index = 4
	add_child(tire_marks)
	guardrail_art_post_phases=Guardrails.auto_art_post_phases(data.props,guardrail_art_terminal_ends)
	initialization_complete=true
	# Standalone map editing uses render-only tiles managed by the camera.
	if editor_render_only:
		return
	# A purely visual extension uses the same world-space material and the
	# visible boundary biomes. No extra streamed chunks or collision bodies.
	exterior_terrain=ExteriorTerrain.new()
	exterior_terrain.name="MapEdgeTerrain"
	exterior_terrain.configure(data,authored_height_texture)
	add_child(exterior_terrain)
	# Spawn collision is built synchronously; neighbor loading is incremental.
	var spawn := spawn_position()
	var first := Vector2i((spawn/PPM/chunk_m).floor())
	_build_chunk(first)
	stream_at(spawn)
	_create_geometry_inspector()

## Read-only map/physics tooling, all inputs/outputs in WORLD pixels except
## explicitly named metre fields. Physics continues using surface_at().
func geometry_at(position_px: Vector2) -> Dictionary:
	return MapGeometry.inspect(self, position_px)


func nearest_road_at(position_px: Vector2, radius_m := 12.0) -> Dictionary:
	return MapGeometry.nearest_road(self, position_px, radius_m)


func can_place_at(position_px: Vector2, radius_m := 2.0, margin_m := 1.0) -> Dictionary:
	return MapGeometry.placement_check(self, position_px, radius_m, margin_m)


func _create_geometry_inspector() -> void:
	debug_hud = CanvasLayer.new()
	debug_hud.name = "MapGeometryHUD"
	debug_hud.layer = 12
	debug_hud.visible = false
	add_child(debug_hud)
	debug_label = Label.new()
	debug_label.position = Vector2(16, 112)
	debug_label.add_theme_font_size_override("font_size", 13)
	debug_label.add_theme_color_override("font_color", Color("edf5f4"))
	debug_label.add_theme_color_override("font_shadow_color", Color(0.0,0.0,0.0,0.9))
	debug_label.add_theme_constant_override("shadow_offset_x", 2)
	debug_label.add_theme_constant_override("shadow_offset_y", 2)
	debug_label.text = "F4 / MAP GEOMETRY\nCYAN road    AMBER sidewalk    PINK junction\nGREEN boardwalk    RED obstacle    GRAY terrain"
	debug_hud.add_child(debug_label)


func set_geometry_debug(enabled: bool) -> void:
	debug_geometry_enabled = enabled
	if is_instance_valid(debug_hud):
		debug_hud.visible = enabled
	for index in chunks:
		var overlay: Node2D = chunks[index].get_node_or_null("GeometryOverlay")
		if overlay != null:
			overlay.set_enabled(enabled)


func environment_style_at(p: Vector2,fallback: String="residential") -> String:
	return FinishRules.style_at(data,p,fallback,_environment_regions)

func get_rain_intensity() -> float:
	return rain_intensity

func rain_at_position(point_px: Vector2) -> float:
	return float(living_world.call("rain_at",point_px)) if is_instance_valid(living_world) else rain_intensity

func atmosphere_at(point_px: Vector2) -> Dictionary:
	if is_instance_valid(living_world):return living_world.call("atmosphere_at",point_px)
	return {"rain":rain_intensity,"wetness":rain_intensity,"cloud":rain_intensity,"fog":0.0}

func business_open(kind: String) -> bool:
	return not is_instance_valid(living_world) or bool(living_world.call("business_open",kind))

func rotation_clock() -> int:
	return int(living_world.call("rotation_clock")) if is_instance_valid(living_world) else -1

func set_rain_intensity(amount: float) -> void:
	rain_intensity = clampf(amount, 0.0, 1.0) if is_finite(amount) else 0.0


func _unhandled_input(event: InputEvent) -> void:
	# Explicit developer tool: no persistent player setting or normal-game
	# rendering overhead. This key is not used by current driving controls.
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and (key.keycode == KEY_F4 or key.physical_keycode == KEY_F4):
			set_geometry_debug(not debug_geometry_enabled)
			get_viewport().set_input_as_handled()
		elif key.pressed and not key.echo and (key.keycode == KEY_F9 or key.physical_keycode == KEY_F9) and bool(data.get("editor_custom_test_drive",false)) and get_parent().get_node_or_null("WorldDaylight")==null:
			# Isolated custom Test Drive preview only. Do not create a second
			# ambient modulator when Phase 8 already provides one.
			if is_instance_valid(_finish_preview):
				_finish_preview.queue_free();_finish_preview=null
			else:
				_finish_preview=CanvasModulate.new();_finish_preview.color=Color(.48,.54,.72);add_child(_finish_preview)
			get_viewport().set_input_as_handled()
		elif key.pressed and not key.echo and key.shift_pressed and (key.keycode == KEY_F7 or key.physical_keycode == KEY_F7) and performance_debug_enabled:
			var result: Dictionary = QAReport.export_report(self, "user://qa-reports", PPM)
			if result.ok:
				print("QA report saved: ", result.path)
				_qa_export_status = "QA saved: " + str(result.path).get_file()
			else:
				push_warning("QA report export failed: "+str(result.error))
				_qa_export_status = "QA export failed: " + str(result.error).left(100)
			_update_performance_display()
			get_viewport().set_input_as_handled()
		elif key.pressed and not key.echo and (key.keycode == KEY_F7 or key.physical_keycode == KEY_F7):
			set_performance_debug(not performance_debug_enabled)
			get_viewport().set_input_as_handled()


## Useful when comparing visual changes or new map props: counts and timings
## are measured by Godot, not theoretical speedup claims. Sampling is throttled.
func set_performance_debug(enabled: bool) -> void:
	performance_debug_enabled = enabled
	if enabled and not is_instance_valid(performance_hud):
		performance_hud = CanvasLayer.new()
		performance_hud.name = "PerformanceHUD"
		performance_hud.layer = 100
		add_child(performance_hud)
		performance_label = Label.new()
		performance_label.name = "PerformanceStats"
		performance_label.add_theme_font_size_override("font_size", 12)
		performance_label.add_theme_color_override("font_color", Color("e9f1ed"))
		performance_label.add_theme_color_override("font_shadow_color", Color(0,0,0,.9))
		performance_label.add_theme_constant_override("shadow_offset_x", 2)
		performance_label.add_theme_constant_override("shadow_offset_y", 2)
		performance_panel=PanelContainer.new()
		performance_panel.name="PerformancePanel"
		performance_panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color=Color(.035,.065,.08,.96)
		style.border_color=Color("69877b")
		style.set_border_width_all(1)
		style.set_corner_radius_all(6)
		style.content_margin_left=12
		style.content_margin_right=12
		style.content_margin_top=10
		style.content_margin_bottom=10
		performance_panel.add_theme_stylebox_override("panel",style)
		performance_panel.add_child(performance_label)
		performance_hud.add_child(performance_panel)
	if is_instance_valid(performance_hud):
		performance_hud.visible = enabled
	if enabled:
		_performance_clock = 10.0
		_update_performance_display()


func _record_frame() -> void:
	var now:=Time.get_ticks_usec()
	if _last_frame_usec>0:
		var ms:=float(now-_last_frame_usec)/1000.0
		if _frame_times.size()<1200:_frame_times.append(ms)
		else:_frame_times[_frame_cursor]=ms
		_frame_cursor=(_frame_cursor+1)%1200
	_last_frame_usec=now

func frame_statistics() -> Dictionary:
	var sorted:=_frame_times.duplicate()
	sorted.sort()
	if sorted.is_empty():return {"samples":0,"p95_ms":0.0,"one_percent_low":0.0,"average_fps":0.0,"within_budget_pct":0.0}
	var count:=sorted.size()
	var tail:=maxi(1,ceili(count*.01))
	var total_ms:=0.0
	var within_budget:=0
	for ms in sorted:
		total_ms+=ms
		if ms<=RENDER_BUDGET_MS:within_budget+=1
	var sum:=0.0
	for i in range(count-tail,count):sum+=sorted[i]
	return {"samples":count,"p95_ms":sorted[clampi(ceili(count*.95)-1,0,count-1)],"one_percent_low":1000.0/maxf(.001,sum/tail),"average_fps":1000.0/maxf(.001,total_ms/count),"within_budget_pct":100.0*float(within_budget)/count}

func _update_performance_display() -> void:
	if not is_instance_valid(performance_label):
		return
	var fps := Performance.get_monitor(Performance.TIME_FPS)
	var frame_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var physics_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var texture_mb := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / (1024.0 * 1024.0)
	var traffic_count := get_tree().get_nodes_in_group("traffic_vehicle").size()
	var health: Dictionary = RenderHealth.snapshot(self)
	var player_m := spawn_position()/PPM if data.has("spawn") else Vector2.ZERO
	if is_instance_valid(vehicle): player_m=vehicle.global_position/PPM
	var cell := Vector2i((player_m/chunk_m).floor())
	performance_label.text = "F7 / WORLD PIPELINE | %s\n"%health.status + \
		"Player %.1f, %.1f m | Chunk %d,%d | Archive chunks %d\n"%[player_m.x,player_m.y,cell.x,cell.y,data.get("chunks",{}).size()] + \
		"Archive/runtime: %s\n"%archive_audit.get("status","NOT INITIALIZED") + \
		"Archive roads %d | scenery %d\n"%[data.get("roads",[]).size(),data.get("props",[]).size()] + \
		"Active assignments: %d road segments | %d scenery props\n"%[health.segments,health.props] + \
		"Visible road batches %d / layers %d | Props %d / layers %d\n"%[health.visible_batches,health.visible_road_nodes,health.visible_props,health.visible_scenery_nodes] + \
		"Instantiated render nodes (active): roads %d | scenery %d\n"%[health.road_nodes,health.scenery_nodes] + \
		"Failed builds %d | Failed render chunks %d\n"%[health.failed,health.render_failures] + \
		"Unexpected empty %d | Valid terrain-only %d\n"%[health.unexpected_empty,health.empty] + \
		"Active/cached chunks %d/%d | Traffic %d\n"%[active_chunk_count(),chunks.size(),traffic_count] + \
		"FPS %.0f | CPU %.2f ms | Physics %.2f ms\n"%[fps,frame_ms,physics_ms] + \
		"Draw calls %d | Textures %.1f MB | Max build %.2f ms | Slice %.2f ms"%[draws,texture_mb,float(max_chunk_build_usec)/1000,float(max_stream_slice_usec)/1000]
	var stats:=frame_statistics()
	performance_label.text+="\nFrame p95 %.2f ms | 1%% low %.1f FPS | %d samples"%[stats.p95_ms,stats.one_percent_low,stats.samples]
	performance_label.text+="\n144 FPS target / 6.94 ms | Avg %.1f FPS | %.1f%% frames on budget"%[stats.average_fps,stats.within_budget_pct]
	performance_label.text+="\nWorld init %.1f ms | Archive handoff %.1f ms | Geometry %.1f ms (worker %s)"%[world_init_ms,archive_parse_ms,geometry_prepare_ms,str(prepared_geometry_used)]
	performance_label.text+="\nBuilds %d | Cache reuses %d | Predictive %d | Pending %d"%[chunk_build_count,cached_chunk_reuses,predicted_chunk_builds,pending.size()]
	if not archive_audit.get("errors",[]).is_empty():
		performance_label.text+="\n"+str(archive_audit.errors[0]).left(78)
	elif not failed_chunks.is_empty():
		performance_label.text+="\n"+str(failed_chunks.values()[0]).left(78)
	performance_label.text+="\nShift+F7: export QA report (see Output)"
	if not _qa_export_status.is_empty():
		performance_label.text += "\n" + _qa_export_status
	performance_panel.reset_size()
	DiagnosticsDock.place(performance_panel,performance_hud,get_tree().root)



func spawn_position() -> Vector2:
	return Vector2(float(data.spawn.position[0]),float(data.spawn.position[1]))*PPM

func spawn_rotation() -> float:
	return float(data.spawn.rotation)

## Only active chunks draw or participate in physics. The larger 5x5
## resident ring exists to prevent repeated construction near cell boundaries.
func boardwalk_near_cell(index: Vector2i) -> bool:
	return _boardwalk_cells.has(index)


func active_chunk_count() -> int:
	var total := 0
	for chunk in chunks.values():
		if bool(chunk.stream_active):
			total += 1
	return total


const StreamArt=preload("res://scripts/world/coast_art.gd")

func _exit_tree() -> void:
	_discard_staged_chunk()
	StreamArt.finish_prefetch()

func _prefetch_art(index:Vector2i) -> void:
	var cell:Dictionary=data.chunks.get("%d,%d"%[index.x,index.y],{})
	if not cell.is_empty():StreamArt.prefetch(data.props,cell.get("props",[]))

func _build_chunk(index: Vector2i) -> void:
	if not initialization_complete:
		failed_chunks[index]="World initialization incomplete"
		return
	var key := "%d,%d" % [index.x,index.y]
	if chunks.has(index) or not data.chunks.has(key):
		return
	var started := Time.get_ticks_usec()
	_prefetch_art(index)
	var instance: Node2D
	var prior_usec:=0
	if is_instance_valid(_staged_chunk) and _staged_cell==index:
		instance=_staged_chunk
		prior_usec=int(instance.build_microseconds) if instance.setup_complete else int(instance.build_phases.get("geometry_us",0))
		prior_usec+=int(instance.build_phases.get("warm_art_us",0))
		_staged_chunk=null
		_staged_cell=Vector2i(-999,-999)
		instance.finish_setup()
	else:
		instance=_new_detached_chunk(index,false)
	_attach_chunk(index,instance,started,prior_usec)

func _new_detached_chunk(index: Vector2i, geometry_only: bool) -> Node2D:
	var instance:=Node2D.new()
	instance.set_script(Chunk)
	instance.z_index=-6
	instance.setup(self,index,data.chunks["%d,%d"%[index.x,index.y]],geometry_only)
	return instance

func _discard_staged_chunk() -> void:
	if is_instance_valid(_staged_chunk):_staged_chunk.free()
	_staged_chunk=null
	_staged_cell=Vector2i(-999,-999)

## Each speculative phase runs on a different render frame. Detached nodes
## never draw or collide; an urgent active-cell request can finish immediately.
func _advance_staged_chunk() -> void:
	var started:=Time.get_ticks_usec()
	if not is_instance_valid(_staged_chunk):return
	if not _staged_chunk.art_warm_complete:
		_prefetch_art(_staged_cell)
		_staged_chunk.warm_art_slice()
	elif not _staged_chunk.setup_complete:
		_staged_chunk.finish_setup()
	else:
		var index:=_staged_cell
		var instance:=_staged_chunk
		_staged_chunk=null
		_staged_cell=Vector2i(-999,-999)
		_attach_chunk(index,instance,started,int(instance.build_microseconds)+int(instance.build_phases.get("warm_art_us",0)))
		if chunks.has(index):predicted_chunk_builds+=1
	max_stream_slice_usec=maxi(max_stream_slice_usec,Time.get_ticks_usec()-started)

func _attach_chunk(index: Vector2i,instance: Node2D,started: int,prior_usec: int=0) -> void:
	var key: String="%d,%d"%[index.x,index.y]
	if not instance.setup_complete:
		failed_chunks[index]=instance.setup_error
		push_error("World chunk %s failed: %s"%[key,instance.setup_error])
		instance.free()
		return
	add_child(instance)
	# An initial synchronous spawn chunk is active even before stream_at()
	# establishes current_cell; later preloads obey the live 3x3 radius.
	var active_center: Vector2i = index if current_cell.x == -999 else current_cell
	instance.set_stream_active(_stream_cell_distance(index,active_center,
		secondary_current_cell) <= 1)
	chunks[index] = instance
	instance.set_environment_night(_environment_night,_environment_wetness)
	instance.set_scenery_shadows(scenery_shadows or editor_render_only)
	if not instance.stream_active:
		instance.prepare_dormant_visuals()
		if instance.has_pending_visual_warmup():_visual_warm_cells.append(index)
	else:
		# Collision is already active regardless of the artwork warmup.
		instance.prepare_active_offscreen_visuals()
		if instance.has_pending_visual_warmup():_visual_warm_cells.push_front(index)
	chunk_build_count += 1
	var attach_usec:=Time.get_ticks_usec()-started
	max_stream_slice_usec=maxi(max_stream_slice_usec,attach_usec)
	# Include detached phases in total work even when they ran earlier.
	instance.build_microseconds=prior_usec+attach_usec
	if instance.build_microseconds>max_chunk_build_usec:
		slowest_chunk=instance.build_phases.duplicate()
		slowest_chunk["cell"]=key
		slowest_chunk["attach_us"]=instance.build_microseconds-int(slowest_chunk.geometry_us)-int(slowest_chunk.collision_us)-int(slowest_chunk.get("warm_art_us",0))
	max_chunk_build_usec = maxi(max_chunk_build_usec,instance.build_microseconds)
	stream_build_usec += instance.build_microseconds
	if profile_enabled:
		var row:=_profile_cell(index)
		row.build_usec=maxi(int(row.build_usec),instance.build_microseconds)
		row.builds+=1

func _advance_visual_warmup()->bool:
	while not _visual_warm_cells.is_empty():
		var index:Vector2i=_visual_warm_cells[0]
		var chunk:Node2D=chunks.get(index)
		if not is_instance_valid(chunk) or not chunk.has_pending_visual_warmup():
			_visual_warm_cells.pop_front()
			continue
		chunk.warm_visual_slice()
		if not chunk.has_pending_visual_warmup():_visual_warm_cells.pop_front()
		return true
	return false

func _ensure_view_ready()->void:
	# Independently verify every active warming cell, even when a required
	# chunk build takes this frame. Camera zoom/teleport or another view must
	# restore the original draw passes before any affected frame is rendered.
	for index in _visual_warm_cells:
		var chunk:Node2D=chunks.get(index)
		if is_instance_valid(chunk) and chunk.stream_active and chunk.has_pending_visual_warmup() and not chunk.offscreen_visual_safe():
			chunk._finish_visual_warmup()

func set_secondary_stream_vehicle(target: VehicleController2D) -> void:
	secondary_stream_vehicle = target
	# Force the next streaming tick to rebuild the union of active cells,
	# including when P1 has not changed position.
	secondary_current_cell = Vector2i(-999,-999)


func _stream_cell_distance(index: Vector2i, a: Vector2i,
		b: Vector2i) -> int:
	var nearest := maxi(absi(index.x-a.x),absi(index.y-a.y))
	if b.x != -999:
		nearest = mini(nearest,maxi(absi(index.x-b.x),absi(index.y-b.y)))
	return nearest


func stream_at(position_px: Vector2) -> void:
	var center := Vector2i((position_px/PPM/chunk_m).floor())
	var second := Vector2i(-999,-999)
	if is_instance_valid(secondary_stream_vehicle):
		second = Vector2i(
			(secondary_stream_vehicle.global_position/PPM/chunk_m).floor())
	if center == current_cell and second == secondary_current_cell:
		return
	current_cell = center
	secondary_current_cell = second
	if is_instance_valid(_staged_chunk) and _stream_cell_distance(_staged_cell,center,second)>2:_discard_staged_chunk()
	pending.clear()
	# Single-player is unchanged: 3x3 active and one-cell hysteresis.
	# Split-screen loads the UNION of both neighborhoods, never thrashes
	# chunks by alternating two calls to the original single-focus loader.
	var requested: Dictionary = {}
	var centers: Array[Vector2i] = [center]
	if second.x != -999 and second != center:
		centers.append(second)
	for focus in centers:
		for x in range(focus.x-1,focus.x+2):
			for y in range(focus.y-1,focus.y+2):
				var index := Vector2i(x,y)
				if requested.has(index) or not data.chunks.has("%d,%d"%[index.x,index.y]):
					continue
				requested[index] = true
				if not chunks.has(index):
					pending.append(index)
				else:
					cached_chunk_reuses += 1
	# Avoid a nested inline conditional inside the sorter: this parses
	# inconsistently across the project's pinned Godot versions.
	pending.sort_custom(func(a: Vector2i,b: Vector2i) -> bool:
		var a_distance := a.distance_squared_to(center)
		var b_distance := b.distance_squared_to(center)
		if second.x != -999:
			a_distance = mini(a_distance,a.distance_squared_to(second))
			b_distance = mini(b_distance,b.distance_squared_to(second))
		return a_distance < b_distance
	)
	if not pending.is_empty():_prefetch_art(pending[0])
	for index in chunks.keys():
		var cell_delta := _stream_cell_distance(index,center,second)
		if cell_delta > 2:
			chunks[index].set_stream_active(false)
			chunks[index].queue_free()
			_visual_warm_cells.erase(index)
			chunks.erase(index)
		else:
			var was_active: bool=chunks[index].stream_active
			chunks[index].set_stream_active(cell_delta <= 1)
			if cell_delta<=1 and not was_active:chunks[index].set_environment_night(_environment_night,_environment_wetness)

## Index real open trenches after final road width adaptation. Leave legacy
## maps byte-for-byte unchanged on disk and covered tunnel roofs intact.
func _index_terrain_cutouts() -> void:
	var cuts: Array = []
	for road in data.roads:
		if not Elevation.is_open_cut(road):
			continue
		for outline in Elevation.cutout_polygons(road):
			var cut := {"road":int(road.id),"polygon":outline,"walls":Elevation.cutout_walls(road,outline),"cap":Elevation.cutout_portal_cap(road)}
			if bool(road.get("rail_portal_blocked",false)):cut["blocked"]=true
			var index := cuts.size()
			cuts.append(cut)
			for key in Mountains.cells(Elevation.polygon_bounds(outline).grow(5.0),data):
				if not data.chunks.has(key):
					continue
				var entry: Dictionary = data.chunks[key]
				if not entry.has("terrain_cuts"):
					entry["terrain_cuts"] = []
				entry.terrain_cuts.append(index)
	if not cuts.is_empty():
		data["terrain_cuts"] = cuts


## Art is derived once per map load from the final road widths, independently
## of the collider and terrain cut mask. Index all touched cells, including
## the roof brow and outer banks beyond the excavation itself.
func _build_tunnel_terrain_plans() -> void:
	if data.get("terrain_cuts",[]).is_empty():return
	var regions:=TunnelTerrainArt.terrain_regions(data.terrain)
	for cut in data.terrain_cuts:
		var road_id:=int(cut.road)
		if tunnel_terrain_plans.has(road_id):continue
		var plan:=TunnelTerrainArt.build(data.roads[road_id],regions,tunnel_portals.has(road_id))
		if plan.is_empty():continue
		plan["railway"]=str(data.roads[road_id].kind)=="railway"
		plan["blocked"]=bool(data.roads[road_id].get("rail_portal_blocked",false))
		if tunnel_portal_roads.has(road_id):
			var covered: Dictionary=data.roads[int(tunnel_portal_roads[road_id])]
			plan["interior_path"]=TunnelTerrainArt.portal_path(covered,plan.mouth)
			plan["interior_width"]=float(covered.width)
			plan["bounds"]=plan.bounds.merge(Elevation.polygon_bounds(plan.interior_path).grow(float(covered.width)*.5+4.0))
		tunnel_terrain_plans[road_id]=plan
		for key in Mountains.cells(plan.bounds,data):
			if not data.chunks.has(key):continue
			var entry: Dictionary=data.chunks[key]
			if not entry.has("tunnel_terrain"):entry["tunnel_terrain"]=[]
			entry.tunnel_terrain.append(road_id)


func _index_tunnel_portal(ramp_id: int, tunnel_id: int) -> void:
	var ramp: Dictionary = data.roads[ramp_id]
	var tunnel: Dictionary = data.roads[tunnel_id]
	var layer := Elevation.endpoint_layer(tunnel,true)
	if layer >= 0 or layer != Elevation.endpoint_layer(tunnel,false):
		return
	for first in [true,false]:
		if Elevation.endpoint_layer(ramp,first) != layer or Elevation.endpoint_layer(ramp,not first) != 0:
			continue
		var raw: Array = ramp.points[0 if first else -1]
		var portal := Vector2(raw[0],raw[1])
		for endpoint in [tunnel.points[0],tunnel.points[-1]]:
			if portal.distance_to(Vector2(endpoint[0],endpoint[1])) <= .12:
				tunnel_portals[ramp_id] = first
				tunnel_portal_roads[ramp_id] = tunnel_id
				return


func _overhead_layer_at(position_px: Vector2, height_m: float) -> int:
	var point := position_px/PPM
	var cell := float(data.surface_cell)
	var key := "%d,%d" % [floori(point.x/cell),floori(point.y/cell)]
	var nearest := INF
	var result := 0
	for raw_index in data.surface_index.get(key,[]):
		var index := int(raw_index)
		var segment: Dictionary = data.segments[index]
		var road_id := int(segment.road)
		var road: Dictionary = data.roads[road_id]
		if not road.has("elevation"):continue
		var deck_layer := Elevation.artwork_layer(road)
		if deck_layer <= 0:continue
		var a := Vector2(segment.a[0],segment.a[1])
		var b := Vector2(segment.b[0],segment.b[1])
		var closest := Geometry2D.get_closest_point_to_segment(point,a,b)
		if point.distance_to(closest) > float(road.width)*.5+2.0:continue
		var station := float(segment_stations[index]) + a.distance_to(closest)
		var deck_height := Elevation.height_at(road,station/maxf(road_lengths_m[road_id],.01))
		var clearance := deck_height-height_m
		if clearance >= 4.5 and clearance < nearest:
			nearest = clearance
			result = deck_layer
	return result


## Look ahead only inside the existing dormant ring. Active chunk work
## always wins and at most one build is issued in a frame.
func _predict_chunk() -> Vector2i:
	var none:=Vector2i(-999,-999)
	if not is_instance_valid(vehicle) or vehicle.linear_velocity.length()<12.0 or editor_render_only:return none
	if secondary_current_cell.x!=-999:return none
	var direction:=vehicle.linear_velocity.normalized()
	var position_m:=vehicle.global_position/PPM
	# Predict the next active neighborhood rather than just one central
	# tile. Prebuild its entire entering edge one at a time, while it is
	# still dormant and the vehicle cannot interact with those colliders.
	var projected:=position_m+direction*chunk_m*1.25
	var next:=Vector2i((projected/chunk_m).floor())
	next=current_cell+(next-current_cell).clamp(Vector2i(-1,-1),Vector2i(1,1))
	if next==current_cell:return none
	var best:=none
	var best_score:=INF
	for x in range(next.x-1,next.x+2):
		for y in range(next.y-1,next.y+2):
			var index:=Vector2i(x,y)
			if _stream_cell_distance(index,current_cell,secondary_current_cell)!=2:continue
			var key: String="%d,%d"%[x,y]
			if chunks.has(index) or failed_chunks.has(index) or not data.chunks.has(key):continue
			var midpoint:Vector2=(Vector2(index)+Vector2.ONE*.5)*chunk_m
			var score:=midpoint.distance_squared_to(projected)
			if score<best_score:
				best_score=score
				best=index
	return best


## Open excavations remain outdoors until the car reaches the covered road.
func visual_road_layer(road_id: int, physical_layer: int) -> int:
	if road_id>=0 and road_id<data.roads.size():
		return Elevation.view_layer(data.roads[road_id],physical_layer)
	return physical_layer


## A world-space dark rock backdrop above surface artwork, below the underground
## road batches and vehicles. No terrain/prop masks or per-frame texture work.
func _update_underground_backdrop() -> void:
	var enclosed: bool = not editor_render_only and is_instance_valid(vehicle) and viewed_road_layer < 0
	if not enclosed:
		if is_instance_valid(underground_backdrop):underground_backdrop.hide()
		return
	if not is_instance_valid(underground_backdrop):
		underground_backdrop=Polygon2D.new()
		underground_backdrop.name="UndergroundBlackout"
		underground_backdrop.z_as_relative=false
		underground_backdrop.z_index=Elevation.UNDERGROUND_BACKDROP_Z
		underground_backdrop.color=Elevation.UNDERGROUND_BACKDROP_COLOR
		underground_backdrop.polygon=PackedVector2Array([Vector2(-100000,-100000),Vector2(100000,-100000),Vector2(100000,100000),Vector2(-100000,100000)])
		var shader := Shader.new()
		shader.code = """
shader_type canvas_item;
render_mode unshaded;
uniform vec2 portal;
uniform vec2 outside = vec2(1.0,0.0);
uniform float half_width = 10.0;
uniform float reveal = 0.0;
varying vec2 world_m;
void vertex(){world_m=(MODEL_MATRIX*vec4(VERTEX,0.0,1.0)).xy/20.0;}
void fragment(){
	vec2 d=world_m-portal;
	float along=dot(d,outside);
	float across=abs(dot(d,vec2(-outside.y,outside.x)));
	float opening=smoothstep(-2.0,4.0,along)*(1.0-smoothstep(36.0,62.0,along));
	float spread=half_width+max(along,0.0)*0.65;
	opening*=1.0-smoothstep(spread,spread+10.0,across);
	COLOR.a*=1.0-reveal*opening;
}
"""
		var unlit := ShaderMaterial.new()
		unlit.shader=shader
		underground_backdrop.material=unlit
		add_child(underground_backdrop)
	underground_backdrop.global_position=vehicle.global_position
	var closest := {}
	var nearest := INF
	for plan in tunnel_terrain_plans.values():
		if not bool(plan.connected):continue
		var distance := (vehicle.global_position/PPM).distance_to(Vector2(plan.mouth))
		if distance<nearest:
			nearest=distance
			closest=plan
	var ink := underground_backdrop.material as ShaderMaterial
	ink.set_shader_parameter("reveal",1.0-smoothstep(18.0,65.0,nearest) if not closest.is_empty() else 0.0)
	if not closest.is_empty():
		ink.set_shader_parameter("portal",closest.mouth)
		ink.set_shader_parameter("outside",closest.outside)
		ink.set_shader_parameter("half_width",closest.half)
	underground_backdrop.show()


func set_scenery_shadows(enabled: bool) -> void:
	scenery_shadows=enabled
	for chunk in chunks.values():chunk.set_scenery_shadows(enabled or editor_render_only)

func _process(dt: float) -> void:
	if performance_debug_enabled or profile_enabled:_record_frame()
	else:_last_frame_usec=0
	if not initialization_complete:
		if performance_debug_enabled: _update_performance_display()
		return
	if vehicle:
		var next_view_layer:=visual_road_layer(vehicle.road_contact_id(),vehicle.road_layer) if has_road_elevation else 0
		if has_road_elevation and (next_view_layer != viewed_road_layer or
				vehicle.global_position.distance_squared_to(_last_overhead_check) > pow(PPM*1.5,2)):
			var overhead := _overhead_layer_at(vehicle.global_position,vehicle.elevation_m)
			_last_overhead_check = vehicle.global_position
			if next_view_layer != viewed_road_layer or overhead != overhead_road_layer:
				viewed_road_layer = next_view_layer
				overhead_road_layer = overhead
				for chunk in chunks.values():
					chunk.update_grade_visibility(viewed_road_layer,overhead_road_layer)
		stream_at(vehicle.global_position)
		if profile_enabled and dt>0.0:
			var index:=Vector2i((vehicle.global_position/PPM/chunk_m).floor())
			var row:=_profile_cell(index)
			row.frames+=1;row.frame_sum_ms+=dt*1000.0
			row.frame_peak_ms=maxf(float(row.frame_peak_ms),dt*1000.0)
			row.cpu_sum_ms+=Performance.get_monitor(Performance.TIME_PROCESS)*1000.0
			row.draw_peak=maxi(int(row.draw_peak),int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	_update_underground_backdrop()
	_finish_clock+=dt
	if _finish_clock>=.25:
		_finish_clock=0.0
		var ambient: CanvasModulate=get_parent().get_node_or_null("WorldDaylight") as CanvasModulate
		if not is_instance_valid(ambient):ambient=_finish_preview
		_environment_night=FinishRules.darkness(ambient.color) if is_instance_valid(ambient) and not editor_render_only else 0.0
		_environment_wetness=float(atmosphere_at(vehicle.global_position).get("wetness",0.0)) if is_instance_valid(vehicle) and not editor_render_only and viewed_road_layer>=0 else 0.0
		if _environment_updates.is_empty():
			for index in chunks:
				if chunks[index].stream_active:_environment_updates.append(index)
	# Shadow redraws and lazy light meshes used to wake the entire active ring
	# on the same frame. Keep the same detail and spread updates over frames.
	if not _environment_updates.is_empty():
		var index: Vector2i=_environment_updates.pop_front()
		if chunks.has(index) and chunks[index].stream_active:
			chunks[index].set_environment_night(_environment_night,_environment_wetness)
	_ensure_view_ready()
	# At most one fresh chunk per render frame; the ring is ~200m ahead.
	if not pending.is_empty():
		_build_chunk(pending.pop_front())
		if not pending.is_empty():_prefetch_art(pending[0])
	elif (not adaptive_streaming or dt*1000.0<_prefetch_budget_ms) and _advance_visual_warmup():
		pass # Reserve a frame for one retained canvas; active work wins.
	elif is_instance_valid(_staged_chunk):
		if not adaptive_streaming or dt*1000.0<_prefetch_budget_ms:_advance_staged_chunk()
	else:
		_prefetch_clock+=dt
		if predictive_streaming and _prefetch_clock>=.15 and (not adaptive_streaming or dt*1000.0<_prefetch_budget_ms):
			_prefetch_clock=0.0
			var predicted:=_predict_chunk()
			if predicted.x!=-999:
				if predicted!=_warm_predicted_cell:
					# Let threaded texture IO start on an earlier frame; a
					# load_threaded_get in chunk construction otherwise waits.
					_prefetch_art(predicted)
					_warm_predicted_cell=predicted
				else:
					var started:=Time.get_ticks_usec()
					_staged_cell=predicted
					_staged_chunk=_new_detached_chunk(predicted,true)
					max_stream_slice_usec=maxi(max_stream_slice_usec,Time.get_ticks_usec()-started)
					if not _staged_chunk.geometry_ready:
						failed_chunks[predicted]=_staged_chunk.setup_error
						_discard_staged_chunk()
					_warm_predicted_cell=Vector2i(-999,-999)
			else:_warm_predicted_cell=Vector2i(-999,-999)
	if performance_debug_enabled:
		_performance_clock += dt
		if _performance_clock >= 0.45:
			_performance_clock = 0.0
			_update_performance_display()
		DiagnosticsDock.place(performance_panel,performance_hud,get_tree().root)
	if debug_geometry_enabled and is_instance_valid(debug_label) and is_instance_valid(vehicle):
		_debug_clock += dt
		if _debug_clock >= 0.18:
			_debug_clock = 0.0
			var info := geometry_at(vehicle.global_position)
			var road_text := "none"
			if info.has("road_name"):
				road_text = "%s / %.1fm to edge" % [str(info.road_name), float(info.distance_to_road_edge_m)]
			var can_build := can_place_at(vehicle.global_position, 2.0, 1.0)
			debug_label.text = "F4 / MAP GEOMETRY (toggle)\n" + \
				"CYAN road  AMBER sidewalks  PINK junction  GREEN boardwalk\n" + \
				"RED obstacles  GRAY terrain / parcels\n" + \
				"Region: %s | Surface: %s | Grip: %.2f\n" % [
					str(info.region), str(info.surface), float(info.grip)] + \
				"Road: %s\n" % road_text + \
				"Placement: %s (%s)" % [
					"clear" if bool(can_build.clear) else "blocked", str(can_build.reason)]

## Resolve a vehicle's current grade from indexed pavement, keeping the
## active strip through XY overlaps. New ramps can only be entered at a mouth.
func elevation_at(position_px: Vector2, active_road: int, height_m: float) -> Dictionary:
	if not has_road_elevation:
		return {}
	var point := position_px / PPM
	var bounds := Rect2(Vector2.ONE,Vector2(data.size[0],data.size[1])-Vector2.ONE*2)
	if not bounds.has_point(point):
		return {}
	var cell := float(data.surface_cell)
	var key := "%d,%d" % [floori(point.x/cell),floori(point.y/cell)]
	var layer := Elevation.layer_for_height(height_m)
	var fallback: Dictionary = {}
	var nearest := INF
	for raw_index in data.surface_index.get(key,[]):
		var index := int(raw_index)
		var segment: Dictionary = data.segments[index]
		var road_id := int(segment.road)
		var road: Dictionary = data.roads[road_id]
		if not road.has("elevation"):
			continue
		var a := Vector2(segment.a[0],segment.a[1])
		var b := Vector2(segment.b[0],segment.b[1])
		var direction := (b-a).normalized()
		var length_m := a.distance_to(b)
		var offset := (point-a).dot(direction)
		var station := float(segment_stations[index])
		var total := road_lengths_m[road_id]
		var half_width := float(road.width)*.5
		# The capsule around the second sample can also reach beyond the
		# road's mouth. Clip all nearby samples to the real end planes.
		for first in [true,false]:
			var to_end := station if first else total-station-length_m
			if to_end > half_width:continue
			var raw: Array = road.points[0 if first else -1]
			var inner: Array = road.points[1 if first else -2]
			var endpoint := Vector2(raw[0],raw[1])
			var inward := (Vector2(inner[0],inner[1])-endpoint).normalized()
			if (point-endpoint).dot(inward) < -.08:
				offset = INF
				break
		if not is_finite(offset):
			continue
		var along := clampf(offset,0.0,length_m)
		var distance := point.distance_to(a+direction*along)
		if distance > half_width-.85:
			continue
		var fraction := (station+along)/maxf(total,.001)
		var grade_height := Elevation.height_at(road,fraction)
		var slope := Elevation.slope_at(road,fraction,total)
		var ramp := Elevation.endpoint_layer(road,true)!=Elevation.endpoint_layer(road,false)
		var is_mouth := minf(station+along,total-station-along) < 3.0
		var is_current := road_id == active_road
		if not is_current:
			if absf(grade_height-height_m) > .38 or (ramp and not is_mouth):
				continue
			if layer == 0 and (not is_mouth or not ramp):
				continue
			if layer != 0 and (active_road < 0 or not _elevation_connections.has(
					Vector2i(mini(active_road,road_id),maxi(active_road,road_id)))):
				continue
		var score := distance - (100.0 if is_current else 0.0)
		if score >= nearest:
			continue
		nearest = score
		fallback = {"road":road_id,"height_m":grade_height,"gradient":direction*slope,
			"road_layer":Elevation.layer_for_height(grade_height),"is_mouth":is_mouth,
			"name":str(road_contact(str(road.surface)).name),"grip":float(road_contact(str(road.surface)).grip),"on_road":true}
	if not fallback.is_empty():
		return fallback
	if layer != 0:
		for index in _junction_grid.get(key,[]):
			var junction: Dictionary = data.junctions[index]
			if int(junction.get("road_layer",0)) == layer \
					and junction.roads.any(func(id:Variant)->bool:return int(id)==active_road) \
					and Geometry2D.is_point_in_polygon(point,_junction_polygons[index]):
				return {"road":active_road,"height_m":height_m,
					"gradient":Vector2.ZERO,"road_layer":layer,"is_mouth":false,
					"name":"ASPHALT","grip":1.0}
	return {}


func _rebuild_jump_index() -> void:
	jumps_by_road.clear()
	_jump_cells.clear()
	for spec in data.get("jumps",[]):
		if bool(spec.get("object_ramp",false)):continue
		jumps_by_road[int(spec.road_id)]=spec
		_index_jump(spec)
	# Use the current rendered prop, not a separately cached width or lip.
	# This also repairs stale object-ramp metadata in previously baked maps.
	for prop in data.get("props",[]):
		if str(prop.get("kind",""))=="stunt_ramp":
			_index_jump(RoadJump.object_spec(prop))


func _index_jump(spec: Dictionary) -> void:
	var lip:=Vector2(spec.p[0],spec.p[1])
	var direction:=Vector2(spec.direction[0],spec.direction[1])
	var lateral:=direction.orthogonal()*float(spec.width_m)*.5
	# Index the entire rotated lip segment. The motion query adds the car's
	# footprint, so a wide ramp spanning several cells cannot lose its edges.
	var low:=Vector2i(((lip-Vector2(absf(lateral.x),absf(lateral.y))-Vector2.ONE*.01)/64.0).floor())
	var high:=Vector2i(((lip+Vector2(absf(lateral.x),absf(lateral.y))+Vector2.ONE*.01)/64.0).floor())
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			var key:=Vector2i(x,y)
			if not _jump_cells.has(key):_jump_cells[key]=[]
			_jump_cells[key].append(spec)


func jump_at_motion(car: VehicleController2D, previous: Vector2, present: Vector2) -> Dictionary:
	if _jump_cells.is_empty() or (car != vehicle and not car.is_in_group("race_opponent")) or absf(car.elevation_m) > .01 or car.is_airborne():
		return {}
	var reach:=Vector2(RoadJump.footprint_reach(car,Vector2.RIGHT),RoadJump.footprint_reach(car,Vector2.DOWN))*PPM
	var low:=Vector2i(((previous.min(present)-reach)/(PPM*64.0)).floor())
	var high:=Vector2i(((previous.max(present)+reach)/(PPM*64.0)).floor())
	var candidates: Array=[]
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			for candidate in _jump_cells.get(Vector2i(x,y),[]):
				if not candidates.has(candidate):candidates.append(candidate)
	for spec in candidates:
		var lateral:=Vector2(spec.direction[0],spec.direction[1]).orthogonal()
		var edge_reach:=RoadJump.footprint_reach(car,lateral) if bool(spec.get("object_ramp",false)) else 0.0
		if not RoadJump.accepts_launch(spec,previous,present,car.linear_velocity,Vector2.UP.rotated(car.rotation),edge_reach):
			continue
		# Only free-roam vehicles opt into stunt jumps. Keep current event,
		# pursuit and network state machines in charge of their normal routes.
		var session := get_node_or_null("/root/OnlineSession")
		if session and (session.get("active") or session.get("joining")):
			return {}
		if bool(spec.get("object_ramp",false)):return spec
		if car != vehicle:return {}
		for race in get_tree().get_nodes_in_group("streetbound_race"):
			if str(race.get("state")) in ["countdown","running","racing","staged"]:return {}
		for pursuit in get_tree().get_nodes_in_group("streetbound_police"):
			if int(pursuit.get("wanted_level"))>0:return {}
		for contract in get_tree().get_nodes_in_group("streetbound_contracts"):
			if not (contract.get("active") as Dictionary).is_empty():return {}
		return spec
	return {}


func jump_position_allowed(spec: Dictionary, position_px: Vector2, landing: bool) -> bool:
	var session := get_node_or_null("/root/OnlineSession")
	if session and (session.get("active") or session.get("joining")):
		return false
	var extent := Vector2(data.size[0],data.size[1])*PPM
	var safe_bounds := Rect2(Vector2.ZERO,extent).grow(-2.6*PPM)
	if bool(spec.get("object_ramp",false)):return safe_bounds.has_point(position_px)
	return safe_bounds.has_point(position_px) and RoadJump.in_strip(spec,position_px,landing) \
		and (not landing or str(surface_at(position_px).name)=="ASPHALT")


## Cache the original authoring-order polygon candidates by spatial cell.
## Do not use clipped render polygons: clipping/draw order must not change
## gameplay grip or boundary inclusion. A bounded cache prevents map growth
## from turning the broad phase into a second copy of the whole world.
func _terrain_candidates(point: Vector2) -> PackedInt32Array:
	var cell:=Vector2i((point/chunk_m).floor())
	if _terrain_cell_candidates.has(cell):return _terrain_cell_candidates[cell]
	var bounds:=Rect2(Vector2(cell)*chunk_m,Vector2.ONE*chunk_m)
	var indices:=PackedInt32Array()
	for i in range(_custom_terrain_bounds.size()-1,-1,-1):
		if bounds.intersects(_custom_terrain_bounds[i],true):indices.append(i)
	if _terrain_cell_candidates.size()>=TERRAIN_CANDIDATE_CACHE_LIMIT:_terrain_cell_candidates.clear()
	_terrain_cell_candidates[cell]=indices
	return indices

static func road_contact(surface: String, on_road: bool=true) -> Dictionary:
	match surface.to_upper():
		"GRAVEL":return {"name":"GRAVEL","grip":.58,"on_road":on_road}
		"DIRT":return {"name":"DIRT","grip":.48,"on_road":on_road}
		"SAND":return {"name":"SAND","grip":.40,"on_road":on_road}
	return {"name":"ASPHALT","grip":1.0,"on_road":on_road}

## Terrain and roads share material grip, but only a maintained road gets
## reduced slide resistance. Terrain must never inherit the road flag.
## Cosmetic shoreline overlays do not override the underlying material.
static func terrain_contact(kind: String) -> Dictionary:
	match kind.to_lower():
		"dirt":return road_contact("DIRT",false)
		"gravel","rock","mountain":return road_contact("GRAVEL",false)
		"sand","beach","desert":return road_contact("SAND",false)
		"water","lake","ocean":return {"name":"WATER","grip":0.20}
		"asphalt","city":return {"name":"ASPHALT","grip":0.93}
		"foam","riverbank":return {}
	return {"name":"GRASS","grip":0.68}

func _junction_contact(junction: Dictionary,at_m: Vector2) -> Dictionary:
	var arms: Array=junction.get("approaches",[])
	if bool(junction.get("road_end_join",false)) and arms.size()==2:
		var halves: Array=junction.get("road_end_halves",[])
		if halves.size()==2:
			for i in 2:
				var patch:=PackedVector2Array()
				for raw in halves[i]:patch.append(Vector2(raw[0],raw[1]))
				if Geometry2D.is_point_in_polygon(at_m,patch):return road_contact(str(data.roads[int(arms[i].road)].surface))
	if arms.size()==2:
		var a: Dictionary=arms[0]
		var b: Dictionary=arms[1]
		var pa:=Vector2(float(a.p[0]),float(a.p[1]))
		var pb:=Vector2(float(b.p[0]),float(b.p[1]))
		var chosen: Dictionary=a if at_m.distance_squared_to(pa)<=at_m.distance_squared_to(pb) else b
		return road_contact(str(data.roads[int(chosen.road)].surface))
	var contact: Dictionary={"name":"ASPHALT","grip":1.0}
	var first:=true
	for arm in arms:
		var candidate:=road_contact(str(data.roads[int(arm.road)].surface))
		if candidate.name=="ASPHALT":return candidate
		if first:contact=candidate;first=false
	return contact

func _rebuild_strip_cache()->void:
	_strip_a.clear();_strip_b.clear();_strip_radius_sq.clear();_strip_walk_sq.clear()
	_strip_surface.clear();_strip_bounds.clear();_strip_candidates.clear()
	_strip_ring.clear();_strip_ring_cursor=0
	for segment in data.segments:
		var a:=Vector2(float(segment.a[0]),float(segment.a[1]))
		var b:=Vector2(float(segment.b[0]),float(segment.b[1]))
		var road:Dictionary=data.roads[int(segment.road)]
		var eligible:=not road.has("elevation") and not bool(road.get("rail_hidden",false))
		var radius:=float(road.width)*.5
		var walk:=radius+WalkwayDimensions.width_px(road)/PPM if road.kind in ["local","arterial"] and not WalkwayDimensions.is_loose(road) else 0.0
		_strip_a.append(a);_strip_b.append(b)
		_strip_radius_sq.append(radius*radius if eligible else -1.0)
		_strip_walk_sq.append(walk*walk if eligible and walk>0.0 else -1.0)
		_strip_surface.append(str(road.surface))
		_strip_bounds.append(Rect2(a,Vector2.ZERO).expand(b).grow(maxf(radius,walk)+.01))

func _fine_strip_candidates(point:Vector2,coarse_key:String)->PackedInt32Array:
	if not data.surface_index.has(coarse_key):return PackedInt32Array()
	var coarse_size:=float(data.surface_cell)
	var coarse:=Vector2i((point/coarse_size).floor())
	var span:=coarse_size*.25
	var fine:=Vector2i((point/span).floor())
	var cache_key:=Vector4i(coarse.x,coarse.y,fine.x,fine.y)
	if _strip_candidates.has(cache_key):return _strip_candidates[cache_key]
	var bounds:=Rect2(Vector2(fine)*span,Vector2.ONE*span).grow(.01)
	var result:=PackedInt32Array()
	for raw_index in data.surface_index.get(coarse_key,[]):
		var index:=int(raw_index)
		if _strip_radius_sq[index]>=0.0 and _strip_bounds[index].intersects(bounds,true):result.append(index)
	# Evict one old cell instead of periodically freeing thousands in a frame.
	if _strip_ring.size()>=STRIP_CACHE_LIMIT:
		_strip_candidates.erase(_strip_ring[_strip_ring_cursor])
		_strip_ring[_strip_ring_cursor]=cache_key
		_strip_ring_cursor=(_strip_ring_cursor+1)%STRIP_CACHE_LIMIT
	else:_strip_ring.append(cache_key)
	_strip_candidates[cache_key]=result
	return result

func _ground_strip_contact(point:Vector2,key:String)->Dictionary:
	var on_sidewalk:=false
	var nearest_loose:=INF
	var nearest_index:=-1
	for index in _fine_strip_candidates(point,key):
		segment_tests+=1
		var distance_sq:=Geometry2D.get_closest_point_to_segment(point,_strip_a[index],_strip_b[index]).distance_squared_to(point)
		if distance_sq<=_strip_radius_sq[index]:
			var contact:=road_contact(_strip_surface[index])
			if contact.name=="ASPHALT":return contact
			if distance_sq<nearest_loose:
				nearest_loose=distance_sq
				nearest_index=index
		if distance_sq<=_strip_walk_sq[index]:on_sidewalk=true
	if nearest_index>=0:return road_contact(_strip_surface[nearest_index])
	if on_sidewalk:return {"name":"ASPHALT","grip":0.93}
	return {}

func surface_at(position_px: Vector2) -> Dictionary:
	surface_queries += 1
	var point := position_px/PPM
	# Dealership forecourts and access driveways are part of the driving surface.
	if is_instance_valid(dealerships) and dealerships.is_paved_forecourt(position_px):
		return {"name":"ASPHALT","grip":1.0}
	# The physical opening replaces the solid center of the existing garage,
	# so its interior must be a grippy, paved surface rather than grass.
	if not player_garage_prop.is_empty() and GarageGeometry.inside_bay(
		player_garage_prop, position_px):
		return {"name": "ASPHALT", "grip": 1.0}
	var key := "%d,%d" % [floori(point.x/float(data.surface_cell)),floori(point.y/float(data.surface_cell))]
	# Facilities are concrete parking aprons connected to the road graph.
	for prop in _apron_grid.get(key,[]):
		var center := Vector2(float(prop.p[0]),float(prop.p[1]))
		var local := (point-center).rotated(-float(prop.angle))
		if ParkingAccess.lot_contains(prop,local):
			return {"name":"ASPHALT","grip":1.0}
		# The parking entrance is drawn outside the lot rectangle, so query
		# the same polygon instead of treating the connector as grass.
		if ParkingAccess.contains_pavement(prop, local):
			return {"name":"ASPHALT","grip":1.0}
	for index in _junction_grid.get(key,[]):
		var j: Dictionary = data.junctions[index]
		if int(j.get("road_layer",0)) == 0 and Geometry2D.is_point_in_polygon(point,_junction_polygons[index]):
			return _junction_contact(j,point)
	# Road priority and exact capsule tests are unchanged. The fine index
	# excludes only strips whose expanded AABB cannot touch this subcell.
	var strip:=_ground_strip_contact(point,key)
	if not strip.is_empty():return strip
	# Source-order terrain contact is independent of rendering/chunk clipping.
	# Road strips and paved parking retain priority over underlying terrain.
	for i in _terrain_candidates(point):
		if not Geometry2D.is_point_in_polygon(point,_custom_terrain_polygons[i]):continue
		var contact:=terrain_contact(str(data.terrain[i].kind))
		if not contact.is_empty():return contact
	return terrain_contact("grass")


## Lightweight wheel-contact elevation for visuals. The paved sidewalk is
## physically traversable and 0.93-grip; a 12 cm curb is represented only by
## a normalized art offset. This intentionally does not modify car collision.
func curb_height_at(position_px: Vector2) -> float:
	var contact: Dictionary = surface_at(position_px)
	if str(contact.name) != "ASPHALT" or absf(float(contact.grip)-0.93) > 0.015:
		return 0.0
	var road: Dictionary = nearest_road_at(position_px,24.0)
	if road.is_empty() or str(road.road_kind) not in ["local","arterial"]:
		return 0.0
	var edge: float = float(road.distance_to_road_edge_m)
	if edge < -0.1 or edge > WalkwayDimensions.SIDEWALK_WIDTH_PX / PPM:
		return 0.0
	return smoothstep(0.0,0.45,edge)


func location_at(position_px: Vector2) -> Dictionary:
	var p := position_px/PPM
	var best := INF
	var result := {"name":str(data.get("name","STREETBOUND")).to_upper(),
		"subtitle":"Custom Test Drive" if bool(data.get("editor_custom_test_drive",false)) else "Published Game World" if bool(data.get("editor_published_world",false)) else "The long way home"}
	for district in data.districts:
		var score := p.distance_to(Vector2(float(district.p[0]),float(district.p[1])))/float(district.radius)
		if score<best:
			best = score
			result = district
	return result

func _physics_process(dt: float) -> void:
	if not initialization_complete or not is_instance_valid(vehicle):
		return
	mark_clock += dt
	if mark_clock < .035:
		return
	mark_clock=0.0
	# One bounded world-space ink pool serves all active physical racers;
	# per-car track IDs prevent a coasting car from breaking another's skid.
	TireTrailSampler.sample(tire_marks,vehicle,vehicle,self)
	for node in get_tree().get_nodes_in_group("skidmark_vehicle"):
		if node == vehicle or not node is VehicleController2D:
			continue
		var racer := node as VehicleController2D
		if racer.surface_provider != self:
			continue
		if racer.global_position.distance_to(vehicle.global_position) > TireTrailSampler.VIEW_DISTANCE_PX and \
				(not is_instance_valid(secondary_stream_vehicle) or \
				 racer.global_position.distance_to(secondary_stream_vehicle.global_position) > TireTrailSampler.VIEW_DISTANCE_PX):
			TireTrailSampler.reset_car(tire_marks,racer,vehicle)
			continue
		TireTrailSampler.sample(tire_marks,racer,vehicle,self)
