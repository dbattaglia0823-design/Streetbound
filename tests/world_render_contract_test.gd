extends SceneTree
## Main-scene regression for source assignments -> chunk setup -> render layers.
## Run without --headless for GPU district captures and framebuffer checks.
const Health = preload("res://scripts/world/world_render_health.gd")
const Chunk = preload("res://scripts/world/coast_chunk.gd")
const Dock = preload("res://scripts/ui/diagnostics_dock.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(label: String, passed: bool, detail: Variant = "") -> void:
	print("%s %s %s"%["PASS" if passed else "FAIL",label,str(detail)])
	if not passed: failures.append(label)

func run() -> void:
	var manifest:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/active-world.json"))
	var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(str(manifest.archive)))
	check("archive_coordinates_and_assignments_compatible",Health.audit(source).compatible)
	var broken := source.duplicate(true)
	broken.chunks["1,2"].segments.clear()
	broken.chunks["1,2"].props.clear()
	var missing := Health.audit(broken)
	check("populated_source_with_missing_assignments_is_rejected",not missing.compatible and missing.status=="CHUNK ASSIGNMENT ERROR")
	broken=source.duplicate(false)
	broken.version=999
	check("incompatible_archive_version_is_reported",Health.audit(broken).status=="INCOMPATIBLE ARCHIVE")
	check("missing_archive_data_is_reported",not Health.audit({}).compatible)
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	var world: MorrowCoast = game.ground
	check("world_initialization_completed",world.initialization_complete)
	if not world.initialization_complete:
		quit(1)
		return
	game.vehicle.set_physics_process(false)
	var level_chunk:=Node2D.new()
	level_chunk.set_script(Chunk)
	level_chunk.world=world
	level_chunk.prop_list.assign([{"kind":"house","p":[20.0,20.0],"size":[8.0,8.0],"angle":0.0,"radius":0.0,"solid":true,"seed":1,"road_layer":-1,"authoring_id":"test-underground-house"},{"kind":"house","p":[20.0,20.0],"size":[8.0,8.0],"angle":0.0,"radius":0.0,"solid":true,"seed":2,"authoring_id":"test-ground-house"}])
	level_chunk.content={}
	level_chunk._build_collisions()
	var grade_bits:=preload("res://scripts/world/road_elevation.gd").collision_bits(1,-6.0)
	check("underground_scenery_has_grade_specific_collision",level_chunk.graded_guardrail_bodies.has(grade_bits) and level_chunk.graded_guardrail_bodies[grade_bits].collision_layer==grade_bits and level_chunk.collider_body.collision_layer==1 and level_chunk.graded_guardrail_bodies[grade_bits].get_child_count()==1 and level_chunk.collider_body.get_child_count()==1)
	level_chunk.free()
	# Real chunk construction, on temporary memory only, verifies the grade
	# artwork batch participates in the same visibility transition as roads.
	var art_chunk:=Node2D.new();art_chunk.set_script(Chunk)
	var source_prop:Dictionary={"kind":"house","p":[20.0,20.0],"size":[8.0,8.0],"angle":0.0,"radius":0.0,"solid":true,"seed":1,"road_layer":-1,"authoring_id":"test-underground-house"}
	world.data.props.append(source_prop)
	art_chunk.setup(world,Vector2i.ZERO,{"props":[world.data.props.size()-1],"segments":[],"junctions":[],"walls":[],"terrain":[]})
	check("underground_scenery_builds_real_art_batch",art_chunk.setup_complete and art_chunk.graded_scenery.size()==1)
	if not art_chunk.graded_scenery.is_empty():
		var art:Node2D=art_chunk.graded_scenery[0]
		art_chunk.update_grade_visibility(0,0)
		check("underground_scenery_hidden_above_ground",not art.visible)
		art_chunk.update_grade_visibility(-1,0)
		check("underground_scenery_drawn_above_pavement",art.visible and art.z_index==47 and art.prop_list.has(source_prop))
	art_chunk.free();world.data.props.pop_back()
	var npc:=preload("res://scripts/world/contract_contact_visual.gd").new()
	npc.world=world;npc.road_layer=-1
	root.add_child(npc)
	world.viewed_road_layer=0;npc._process(0)
	check("underground_contact_hidden_on_surface",not npc.visible)
	world.viewed_road_layer=-1;npc._process(0)
	check("underground_contact_visible_above_tunnel",npc.visible and npc.z_index>preload("res://scripts/world/road_elevation.gd").UNDERGROUND_ROAD_Z)
	world.viewed_road_layer=0;npc.free()
	var camera: Camera2D
	var hud: CanvasLayer
	for node in game.get_children():
		if node is Camera2D: camera=node
		if node.get_script()==load("res://scripts/ui/driving_hud.gd"): hud=node
	check("station_cache_complete_before_streaming",world.segment_stations.size()==source.segments.size())
	# Reproduce the original cascade: an empty station cache must not become
	# a successful green chunk even when source assignments are nonempty.
	var incomplete := Node2D.new()
	incomplete.set_script(load("res://scripts/world/morrow_coast.gd"))
	incomplete.data=world.data
	var rejected := Node2D.new()
	rejected.set_script(Chunk)
	rejected.setup(incomplete,Vector2i(1,2),world.data.chunks["1,2"])
	check("incomplete_chunk_build_is_explicitly_rejected",not rejected.setup_complete and rejected.setup_error=="Road stations not initialized")
	rejected.free()
	incomplete.free()
	camera.set_physics_process(false)
	camera.zoom=Vector2.ONE*.62
	# Six separated real road points, sampled from the active authored
	# network rather than retired district coordinates.
	var districts: Dictionary={}
	var candidates:Array=[0,1,2,10,11,15]
	for i in world.data.roads.size():
		if i not in candidates:candidates.append(i)
	for id in candidates:
		if districts.size()>=6:break
		var road:Dictionary=world.data.roads[int(id)]
		var grade:Dictionary=road.get("elevation",{})
		# The framebuffer criterion samples asphalt. Select actual paved
		# ground roads, not a fixed index which the author may convert to dirt.
		if str(road.surface)!="ASPHALT" or int(grade.get("start_layer",0))!=0 or int(grade.get("end_layer",0))!=0:continue
		var line:Array=road.points
		if line.size()<3:continue
		var raw:Array=line[line.size()/2]
		var center:=Vector2(raw[0],raw[1])
		if districts.values().any(func(at):return center.distance_to(at)<20.0):continue
		districts["road_%d"%id]=center
	check("six_separate_actual_paved_districts",districts.size()==6)

	var gpu := DisplayServer.get_name()!="headless"
	if gpu: DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.runtime"))
	for name in districts:
		var point: Vector2 = districts[name]
		game.vehicle.position=point*20
		game.vehicle.linear_velocity=Vector2.ZERO
		game.vehicle.reset_physics_interpolation()
		camera.position=point*20
		camera.reset_physics_interpolation()
		world.stream_at(game.vehicle.position)
		for frame in 26: await process_frame
		var health := Health.snapshot(world)
		check(name+"_has_real_road_and_scenery_layers",health.status=="READY" and health.segments>0 and health.batches>0 and health.props>0 and health.visible_road_nodes>=4 and health.visible_scenery_nodes>0,health)
		var cell := Vector2i((point/world.chunk_m).floor())
		var chunk: Node2D = world.chunks[cell]
		check(name+"_world_pixel_conversion",chunk.global_position.is_equal_approx(Vector2(cell)*world.chunk_m*20))
		check(name+"_built_source_content",chunk.setup_complete and chunk.prop_list.size()==chunk.content.props.size())
		# Check a visible solid building's actual physical center. The open
		# player-garage bay intentionally has no center collider.
		var building: Dictionary = {}
		for loaded in world.chunks.values():
			if not loaded.stream_active: continue
			for prop in loaded.prop_list:
				if prop.solid and prop.kind in ["house","shop","warehouse","lodge"]:
					building=prop
					break
			if not building.is_empty(): break
		if not building.is_empty():
			await physics_frame
			var query := PhysicsPointQueryParameters2D.new()
			query.position=Vector2(float(building.p[0]),float(building.p[1]))*20
			query.collision_mask=1
			check(name+"_visible_building_has_collision",not root.world_2d.direct_space_state.intersect_point(query,1).is_empty())
		if gpu:
			await RenderingServer.frame_post_draw
			var shot := root.get_texture().get_image()
			shot.save_png("res://.runtime/renderfix_%s.png"%name)
			# Sample a real road point near the car but outside its artwork and
			# HUD. In the broken scene every sample is grass instead of asphalt.
			var asphalt := 0
			# Sample inside the actual lane, not only beyond an 8 m
			# rectangular exclusion: the narrowest authored road here is
			# 14 m wide, so the old grid missed its pavement entirely.
			var road: Dictionary=world.data.roads[int(str(name).trim_prefix("road_"))]
			var line: Array=road.points
			var middle: int=line.size()/2
			var tangent: Vector2=(Vector2(line[middle+1][0],line[middle+1][1])-Vector2(line[middle-1][0],line[middle-1][1])).normalized()
			var lane_offset: float=float(road.width)*.25
			for along in [-20.0,-16.0,-12.0,-8.0,8.0,12.0,16.0,20.0]:
				for across in [-lane_offset,0.0,lane_offset]:
					var sample_m: Vector2 = point+tangent*float(along)+tangent.orthogonal()*float(across)
					if str(world.surface_at(sample_m*20).name)!="ASPHALT": continue
					var pixel: Vector2 = root.canvas_transform*(sample_m*20)
					pixel*=Vector2(shot.get_width(),shot.get_height())/Vector2(1440,900)
					if not Rect2(Vector2.ZERO,Vector2(shot.get_width(),shot.get_height())).has_point(pixel): continue
					var color := shot.get_pixelv(Vector2i(pixel))
					if color.b>color.r+.025 and color.r<.55: asphalt+=1
			check(name+"_asphalt_visible_in_actual_framebuffer",asphalt>0,asphalt)
	var first_point: Vector2=districts.values()[0]
	game.vehicle.position=first_point*20
	camera.position=first_point*20
	world.stream_at(first_point*20)
	for frame in 26:await process_frame
	# Distinguish populated chunk data from missing data on an actual renderer.
	var active_cell := Vector2i((game.vehicle.position/20/world.chunk_m).floor())
	var saved_batches:Array=[]
	for node in world.chunks[active_cell].get_children():
		if node.get_script()==load("res://scripts/world/coast_roads.gd") and node.render_stage in [1,4] and not node.road_batches.is_empty():
			saved_batches.append({"node":node,"batches":node.road_batches})
			var empty:Array[Dictionary]=[]
			node.road_batches=empty
	check("renderer_handoff_failure_is_identified",not saved_batches.is_empty() and Health.snapshot(world).status=="RENDER CONTENT MISSING")
	for entry in saved_batches:entry.node.road_batches=entry.batches
	world.set_performance_debug(true)
	world.set_geometry_debug(true)
	for frame in 3: await process_frame
	world._update_performance_display()
	check("F7_remains_available_with_F4_and_no_F1_menu",world.performance_panel.visible)
	var overlaps := 0
	for rect in Dock.obstacles(root,world.performance_hud):
		if world.performance_panel.get_global_rect().intersects(rect): overlaps+=1
	check("F7_never_covers_other_HUD_controls",overlaps==0,overlaps)
	if gpu:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.runtime/renderfix_diagnostics.png")
	world.set_geometry_debug(false)
	var map_hud: Node = get_first_node_in_group("streetbound_world_map_hud")
	map_hud.large=true
	for frame in 3: await process_frame
	check("F7_suspends_when_fullscreen_atlas_has_no_free_space",not world.performance_panel.visible)
	map_hud.large=false
	for frame in 3: await process_frame
	check("F7_returns_after_atlas_closes",world.performance_panel.visible)
	check("all_chunk_construction_succeeded",world.failed_chunks.is_empty())
	check("cache_reuse_still_works",world.cached_chunk_reuses>0,world.cached_chunk_reuses)
	var passed := failures.is_empty()
	print("WORLD RENDER CONTRACT: ","PASS" if passed else "FAIL "+str(failures))
	# This scene now hosts vehicle-warning CanvasItems with transient drawing
	# resources. Free the full world before process shutdown so fonts/canvas
	# references are not retained by a live main scene at engine exit.
	game.queue_free()
	await process_frame
	await process_frame
	quit(0 if passed else 1)
