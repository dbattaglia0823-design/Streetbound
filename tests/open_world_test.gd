extends SceneTree
## Validate playable geometry against the actual streamed Godot collision space.
var failures: Array[String] = []
var world: MorrowCoast
var car: VehicleController2D

func _initialize() -> void:
	call_deferred("run")

func check(name: String, passed: bool, detail: Variant = "") -> void:
	print("%s %s %s" % ["PASS" if passed else "FAIL",name,detail])
	if not passed:
		failures.append(name)

func vec(raw: Array) -> Vector2:
	return Vector2(float(raw[0]),float(raw[1]))

func load_at(position_px: Vector2) -> void:
	car.global_position = position_px
	world.stream_at(position_px)
	while not world.pending.is_empty():
		world._build_chunk(world.pending.pop_front())
	car.reset_physics_interpolation()

func run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	world = main.ground
	car = main.vehicle
	car.set_physics_process(false)
	await physics_frame
	check("default_scene_is_open_world", world is MorrowCoast)
	check("world_scale_matches_vehicle", float(world.data.pixels_per_metre)==car.PIXELS_PER_METER and Engine.physics_ticks_per_second==120)
	check("garage_spawn_is_asphalt",world.surface_at(car.position).name=="ASPHALT",car.position/20)
	var spawn := car.position
	# The parking spawn faces north; the paved driveway leaves to the
	# southeast. Follow its actual tangent instead of driving into the lawn.
	var departure: Dictionary=world.nearest_road_at(spawn,80.0)
	check("garage_has_nearby_drivable_departure",not departure.is_empty())
	if not departure.is_empty():car.global_rotation=Vector2(departure.tangent).angle()+PI*.5
	for i in 240:
		await physics_frame
		car.step_vehicle(1.0/120,Vector4(1,0,0,0))
	check("actual_driving_from_garage",car.position.distance_to(spawn)>150 and car.surface=="ASPHALT",car.linear_velocity.length())
	car.reset_vehicle()
	car.set_physics_process(false)
	check("reset_returns_to_garage",car.position==spawn and car.linear_velocity==Vector2.ZERO)
	var atlas: CanvasLayer
	for child in main.get_children():
		if child.get_script()==load("res://scripts/world/world_map_hud.gd"):
			atlas=child
	var tab := InputEventKey.new()
	tab.keycode=KEY_TAB
	tab.physical_keycode=KEY_TAB
	tab.pressed=true
	root.push_input(tab)
	await process_frame
	await process_frame
	check("tab_opens_playable_atlas",atlas!=null and atlas.full.visible and not atlas.mini.visible)
	tab=tab.duplicate()
	root.push_input(tab)
	await process_frame
	check("tab_returns_to_minimap",not atlas.full.visible and atlas.mini.visible)
	# Every centerline sample and junction must resolve to drivable pavement.
	var surface_gaps := 0
	var query_start := Time.get_ticks_usec()
	world.segment_tests = 0
	world.surface_queries = 0
	for road in world.data.roads:
		for raw in road.points:
			if world.surface_at(vec(raw)*20).name=="GRASS":
				surface_gaps+=1
	for junction in world.data.junctions:
		if world.surface_at(vec(junction.p)*20).name=="GRASS":
			surface_gaps+=1
	check("continuous_road_and_junction_surfaces",surface_gaps==0,surface_gaps)
	var average := float(world.segment_tests)/maxi(world.surface_queries,1)
	check("surface_lookup_is_spatially_bounded",average<100,[average,(Time.get_ticks_usec()-query_start)/1000.0])
	# Check connectivity independently of the baker's count.
	var adjacency: Dictionary = {}
	for connection in world.data.road_connections:
		var a := int(connection[0])
		var b := int(connection[1])
		if not adjacency.has(a): adjacency[a]=[]
		if not adjacency.has(b): adjacency[b]=[]
		adjacency[a].append(b)
		adjacency[b].append(a)
	var visited := {0:true}
	var pending := [0]
	while not pending.is_empty():
		var here: int = pending.pop_back()
		for next in adjacency.get(here,[]):
			if not visited.has(next):
				visited[next]=true
				pending.append(next)
	check("main_connected_network_preserved",visited.size()==25 and world.data.roads.size()==29,visited.size())
	# Beaches, bridges and mountain cut geometry are no longer required
	# geography on each user map. Their actual mechanics remain covered
	# independently by road_elevation_drive, automatic_bridges,
	# mountain_barriers and urban_walkways_boardwalk regression suites.
	check("authored_surface_identity",world.data.roads.any(func(r):return str(r.surface)=="DIRT") and world.data.roads.any(func(r):return str(r.surface)=="GRAVEL"))
	# Probe the full vehicle footprint, not just rays, at 5 positions per road.
	var blocked: Array[String] = []
	var shape: Shape2D = car.get_node("CollisionShape2D").shape
	for road in world.data.roads:
		if str(road.kind)=="alley":continue
		var points: Array = road.points
		for fraction in [0.0,.25,.5,.75,.98]:
			var index := mini(int((points.size()-1)*fraction),points.size()-2)
			var p := vec(points[index])*20
			var q := vec(points[index+1])*20
			load_at(p)
			await physics_frame
			var query := PhysicsShapeQueryParameters2D.new()
			query.shape = shape
			query.transform = Transform2D((q-p).angle()+PI/2,p)
			query.collision_mask = 1
			if not root.world_2d.direct_space_state.intersect_shape(query,1).is_empty():
				blocked.append("%s %.2f" % [road.name,fraction])
	check("vehicle_clearance_on_roads_and_bridges",blocked.is_empty(),blocked)
	# Validate actual streamed collision against a solid authored building.
	var target: Dictionary={}
	for prop in world.data.props:
		if str(prop.kind) in ["house","building","warehouse"] and bool(prop.solid):
			target=prop
			break
	check("archived_map_has_solid_authored_building",not target.is_empty())
	if not target.is_empty():
		var center := vec(target.p)*20
		load_at(center)
		await physics_frame
		var query:=PhysicsPointQueryParameters2D.new()
		query.collision_mask=1
		query.position=center
		check("building_collision_active",not root.world_2d.direct_space_state.intersect_point(query,1).is_empty())
	# Stream opposite populated edges then revisit original spawn.
	for road_id in [15,16,22,0]:
		var pts: Array=world.data.roads[road_id].points
		load_at(vec(pts[pts.size()/2])*20)
		await physics_frame
	check("streaming_remains_bounded",world.chunks.size()<=25,world.chunks.size())
	check("world_is_streamed_not_fully_instantiated",world.chunks.size()<world.data.chunks.size()/2,[world.chunks.size(),world.data.chunks.size()])
	print("OPEN WORLD TESTS: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
