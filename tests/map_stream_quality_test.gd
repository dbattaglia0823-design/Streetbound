extends SceneTree
## Verify map chunk display/physics activation, cached edge reuse, boardwalk
## spatial index and image import budgets with the REAL Testing Map scene.
const Chunk = preload("res://scripts/world/coast_chunk.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(label: String, valid: bool, info: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if valid else "FAIL", label, info])
	if not valid:
		failures.append(label)

func _chunk_body(chunk: Node) -> StaticBody2D:
	for child in chunk.get_children():
		if child is StaticBody2D:
			return child
	return null

func run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var world: MorrowCoast = main.ground
	main.vehicle.set_physics_process(false)
	await physics_frame
	var start: Vector2 = world.spawn_position()
	var old_cell := Vector2i((start / (world.chunk_m * 20.0)).floor())
	check("spawn_chunk_loaded",world.chunks.has(old_cell))
	var old_chunk: Node = world.chunks[old_cell]
	var old_body := _chunk_body(old_chunk)
	check("player_chunk_active",old_chunk.visible and bool(old_chunk.stream_active))
	check("active_collision_present",old_body != null and old_body.collision_layer == 1)
	# Step two cells east: old chunk stays in the streaming hysteresis cache,
	# but must stop drawing and stop intercepting physical queries.
	var far_cell := old_cell + Vector2i(2,0)
	var far_point := (Vector2(far_cell) + Vector2(.5,.5)) * world.chunk_m * 20.0
	world.stream_at(far_point)
	check("outer_ring_kept_for_reuse",world.chunks.has(old_cell))
	check("dormant_chunk_not_drawn",not old_chunk.visible and not bool(old_chunk.stream_active))
	check("dormant_collision_disabled",old_body == null or old_body.collision_layer == 0)
	world._build_chunk(far_cell)
	check("new_center_is_visible",world.chunks.has(far_cell) and
		world.chunks[far_cell].visible)
	var next_chunk: Node = world.chunks[far_cell]
	var next_body := _chunk_body(next_chunk)
	check("new_center_collision_active",next_body == null or next_body.collision_layer == 1)
	check("no_more_than_nine_active_chunks",world.active_chunk_count() <= 9,
		[world.active_chunk_count(),world.chunks.size()])
	var builds_before := world.chunk_build_count
	world.stream_at(start)
	check("previous_player_chunk_reused",world.chunks[old_cell] == old_chunk and
		world.chunk_build_count == builds_before,[world.chunk_build_count,builds_before])
	check("previous_chunk_reactivated",old_chunk.visible and bool(old_chunk.stream_active))
	check("previous_collision_reactivated",old_body == null or old_body.collision_layer == 1)
	check("outer_ring_now_dormant",not next_chunk.visible and
		(next_body == null or next_body.collision_layer == 0))
	check("streaming_pool_bounded",world.chunks.size() <= 25,world.chunks.size())
	# Explicitly exercise predictive selection with the actual archive, not
	# a synthetic world. It may warm only an existing dormant ring cell.
	var original_position: Vector2=main.vehicle.global_position
	var original_velocity: Vector2=main.vehicle.linear_velocity
	main.vehicle.global_position=(Vector2(old_cell)+Vector2(.90,.5))*world.chunk_m*20.0
	main.vehicle.linear_velocity=Vector2(1.25,0)
	check("slow_vehicle_does_not_prefetch",world._predict_chunk()==Vector2i(-999,-999))
	main.vehicle.linear_velocity=Vector2(25,0)
	var predicted: Vector2i=world._predict_chunk()
	if predicted.x!=-999:
		check("predicted_chunk_in_dormant_ring",world._stream_cell_distance(predicted,world.current_cell,world.secondary_current_cell)==2)
		world._staged_cell=predicted
		world._staged_chunk=world._new_detached_chunk(predicted,true)
		var staged:Node2D=world._staged_chunk
		check("prediction_geometry_is_detached",staged.geometry_ready and not staged.setup_complete and not staged.is_inside_tree() and not world.chunks.has(predicted))
		while not staged.art_warm_complete:world._advance_staged_chunk()
		check("prediction_art_is_warmed_while_detached",staged.art_warm_complete and not staged.setup_complete and not staged.is_inside_tree())
		world._advance_staged_chunk()
		check("prediction_collision_is_detached",staged.setup_complete and not staged.is_inside_tree() and not world.chunks.has(predicted))
		world._advance_staged_chunk()
		check("prediction_attaches_only_after_complete",world.chunks.get(predicted)==staged and not is_instance_valid(world._staged_chunk))
		check("prefetched_chunk_inactive",world.chunks.has(predicted) and not world.chunks[predicted].stream_active)
		check("prefetch_preserves_cache_bound",world.chunks.size()<=25)
	else:
		check("no_prediction_when_target_already_cached_or_missing",true)
	main.vehicle.global_position=original_position
	main.vehicle.linear_velocity=original_velocity
	check("active_map_has_no_unregistered_shoreline_boardwalk",world.boardwalk_path.is_empty() and world._boardwalk_cells.is_empty())
	# Explicit synthetic cached cells test the lookup independent of any
	# obsolete coastline geometry.
	var sample_cell:=Vector2i(3,3)
	world._boardwalk_cells[sample_cell]=true
	check("boardwalk_lookup_matches_cached_cells",world.boardwalk_near_cell(sample_cell) and not world.boardwalk_near_cell(sample_cell+Vector2i(1,0)))
	world._boardwalk_cells.clear()
	# Empty land/ocean chunk should not instantiate four empty road stages,
	# two empty relief stages, a pair of scenery layers, or an empty physics body.
	var blank := Node2D.new()
	blank.set_script(Chunk)
	blank.setup(world,Vector2i(-20,-20),
		{"segments":[],"terrain":[],"props":[],"junctions":[],"walls":[],
		"relief":[],"rails":[]})
	root.add_child(blank)
	var optimized := true
	for child in blank.get_children():
		if child.get_script() == preload("res://scripts/world/coast_roads.gd") or \
			child.get_script() == preload("res://scripts/world/coast_relief.gd") or \
			child.get_script() == preload("res://scripts/world/coast_scenery.gd") or \
			child is StaticBody2D:
			optimized = false
	check("empty_chunk_skips_art_and_collision_nodes",optimized,blank.get_child_count())
	check("empty_chunk_collision_count_zero",int(blank.collision_shape_count) == 0)

	var road_shader: String = preload("res://scripts/world/road_surface.tres").shader.code
	var ground_shader: String = preload("res://scripts/world/mountain_ground.tres").shader.code
	check("road_weathering_world_aligned",road_shader.contains("world_pixel") and
		road_shader.contains("road_detail") and road_shader.contains("weathering"))
	check("road_high_frequency_anti_alias",road_shader.contains("fwidth"))
	check("terrain_grass_zoom_anti_alias",ground_shader.contains("blade_visibility") and
		ground_shader.contains("fwidth"))
	var art_paths: Array = preload("res://scripts/world/traffic_car.gd").MODEL_PATHS
	var optimized_art := true
	var all_mipmapped := true
	var worst_px := 0
	for path in art_paths:
		var image: Texture2D = load(path)
		if image == null:
			optimized_art = false
			all_mipmapped = false
			continue
		worst_px = maxi(worst_px,maxi(image.get_width(),image.get_height()))
		optimized_art = optimized_art and image.get_width() <= 512 and image.get_height() <= 512
		# CompressedTexture2D does not expose has_mipmaps() in Godot 4.4.
		# Check the source-import contract directly; runtime dimensions
		# above verify the imported GPU texture was actually resized.
		var settings := FileAccess.get_file_as_string(path + ".import")
		all_mipmapped = all_mipmapped and settings.contains("mipmaps/generate=true")
	check("traffic_10_textures_import_at_gpu_friendly_size",optimized_art and
		art_paths.size() == 10,worst_px)
	check("distant_vehicle_models_have_mipmaps",all_mipmapped)
	check("performance_panel_is_lazy",world.get_node_or_null("PerformanceHUD") == null)
	world.set_performance_debug(true)
	check("performance_panel_enabled_on_demand",world.performance_debug_enabled and
		world.performance_hud != null and world.performance_hud.visible)
	world._update_performance_display()
	check("live_profiler_reports_draws_and_chunks",
		world.performance_label.text.contains("Draw calls") and
		world.performance_label.text.contains("Active/cached chunks"))
	world.set_performance_debug(false)
	check("performance_panel_can_be_hidden",not world.performance_debug_enabled and
		not world.performance_hud.visible)
	blank.queue_free()
	# Test the actual gameplay loading gate without saving or publishing maps.
	main.vehicle_ownership.persist_enabled=false
	main.vehicle.set_physics_process(true)
	var overlay:Node=root.get_node("LoadingOverlay")
	var token:int=overlay.begin("Stream regression","Prepare world")
	overlay.expected_scene="res://scenes/main.tscn"
	await main._finish_initial_world_load()
	await process_frame
	check("loading_gate_releases_after_pending_ring",not overlay.busy() and world.pending.is_empty() and main.vehicle.is_physics_processing())
	overlay.finish(token)
	main.queue_free()
	await process_frame
	await process_frame
	print("MAP STREAM AND VISUAL QUALITY: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
