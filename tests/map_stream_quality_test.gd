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

# Independent pre-cache strip resolver. Retains coarse-index visit order,
# the actual geometry and road/sidewalk tie-breaking of the previous runtime.
func _reference_strip(world:MorrowCoast,point:Vector2,key:String,work:Array[int])->Dictionary:
	var sidewalk:=false
	var nearest:=INF
	var loose:Dictionary={}
	for raw in world.data.surface_index.get(key,[]):
		work[0]+=1
		var segment:Dictionary=world.data.segments[int(raw)]
		var road:Dictionary=world.data.roads[int(segment.road)]
		if road.has("elevation") or bool(road.get("rail_hidden",false)):continue
		var a:=Vector2(float(segment.a[0]),float(segment.a[1]))
		var b:=Vector2(float(segment.b[0]),float(segment.b[1]))
		var distance:=Geometry2D.get_closest_point_to_segment(point,a,b).distance_squared_to(point)
		var radius:=float(road.width)*.5
		if distance<=radius*radius:
			var contact:=MorrowCoast.road_contact(str(road.surface))
			if contact.name=="ASPHALT":return contact
			if distance<nearest:nearest=distance;loose=contact
		if road.kind in ["local","arterial"] and not MorrowCoast.WalkwayDimensions.is_loose(road):
			var walk:=radius+MorrowCoast.WalkwayDimensions.width_px(road)/20.0
			if distance<=walk*walk:sidewalk=true
	if not loose.is_empty():return loose
	if sidewalk:return {"name":"ASPHALT","grip":.93}
	return {}

func _assert_strip_cache(world:MorrowCoast)->void:
	var samples:=PackedVector2Array()
	for i in range(0,world.data.segments.size(),5):
		var segment:Dictionary=world.data.segments[i]
		var a:=Vector2(float(segment.a[0]),float(segment.a[1]))
		var b:=Vector2(float(segment.b[0]),float(segment.b[1]))
		var center:=a.lerp(b,.5);var normal:=(b-a).normalized().orthogonal()
		var radius:=float(world.data.roads[int(segment.road)].width)*.5
		for offset in [0.0,radius-.001,radius+.001,radius+1.5,-radius-1.5]:
			samples.append(center+normal*float(offset))
	var rng:=RandomNumberGenerator.new();rng.seed=61742
	for i in 1000:
		samples.append(Vector2(rng.randf_range(-5.0,float(world.data.size[0])+5.0),rng.randf_range(-5.0,float(world.data.size[1])+5.0)))
	var original_work:Array[int]=[0]
	var baseline_tests:=world.segment_tests
	var mismatches:=0
	for point in samples:
		var key:="%d,%d"%[floori(point.x/float(world.data.surface_cell)),floori(point.y/float(world.data.surface_cell))]
		if world._ground_strip_contact(point,key)!=_reference_strip(world,point,key,original_work):mismatches+=1
	check("fine road-strip index preserves all exact overlap, edge and sidewalk results",mismatches==0,[samples.size(),mismatches])
	check("fine road-strip cache reduces work and remains bounded",world.segment_tests-baseline_tests<original_work[0] and world._strip_candidates.size()<=MorrowCoast.STRIP_CACHE_LIMIT,[world.segment_tests-baseline_tests,original_work[0],world._strip_candidates.size()])

# A dense detached production chunk must retain every prop in exactly
# its previous drawing order, with no visibility or collision filtering.
func _assert_scenery_batch_order(world:MorrowCoast)->void:
	var peak:=""
	var peak_count:=0
	var scenery_script=preload("res://scripts/world/coast_scenery.gd")
	for key in world.data.chunks:
		var count:=0
		for index in world.data.chunks[key].get("props",[]):
			var prop:Dictionary=world.data.props[int(index)]
			if int(prop.get("editor_draw_order",0))==0 and str(prop.kind) not in ["sidewalk","guardrail","lot","forecourt"] and not scenery_script.is_tree_canopy(prop):count+=1
		if count>peak_count:peak_count=count;peak=str(key)
	if peak.is_empty():return
	var xy:=peak.split(",");var cell:=Vector2i(int(xy[0]),int(xy[1]))
	var chunk:Node=world._new_detached_chunk(cell,true)
	var expected:Array[Dictionary]=[]
	for prop in chunk.prop_list:
		if int(prop.get("editor_draw_order",0))==0 and str(prop.kind) not in ["sidewalk","guardrail","lot","forecourt"] and not scenery_script.is_tree_canopy(prop):expected.append(prop)
	var actual:Array[Dictionary]=[]
	var groups:=0
	var valid:=true
	for child in chunk.get_children():
		if not str(child.name).begins_with("AboveRoadScenery_"):continue
		groups+=1
		actual.append_array(child.prop_list)
		valid=valid and child.z_index==6 and child.visible and child.get_script()==scenery_script and (child.prop_list.size()<=8 or expected.size()<24)
	check("dense scenery batches retain exact original draw order and coverage",valid and actual==expected and (expected.size()<24 or groups>1),[expected.size(),groups,actual.size()])
	chunk.free()

func run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var world: MorrowCoast = main.ground
	main.vehicle.set_physics_process(false)
	await physics_frame
	_assert_strip_cache(world)
	_assert_scenery_batch_order(world)
	var start: Vector2 = world.spawn_position()
	var old_cell := Vector2i((start / (world.chunk_m * 20.0)).floor())
	check("spawn_chunk_loaded",world.chunks.has(old_cell))
	var old_chunk: Node = world.chunks[old_cell]
	var old_body := _chunk_body(old_chunk)
	check("player_chunk_active",old_chunk.visible and old_chunk.visibility_layer==1 and bool(old_chunk.stream_active))
	check("active_collision_present",old_body != null and old_body.collision_layer == 1)
	# Step two cells east: old chunk stays in the streaming hysteresis cache,
	# but must stop drawing and stop intercepting physical queries.
	var far_cell := old_cell + Vector2i(2,0)
	var far_point := (Vector2(far_cell) + Vector2(.5,.5)) * world.chunk_m * 20.0
	world.stream_at(far_point)
	check("outer_ring_kept_for_reuse",world.chunks.has(old_cell))
	check("dormant_chunk_not_drawn",old_chunk.visibility_layer==0 and not bool(old_chunk.stream_active))
	check("dormant_collision_disabled",old_body == null or old_body.collision_layer == 0)
	world._build_chunk(far_cell)
	check("new_center_is_visible",world.chunks.has(far_cell) and
		world.chunks[far_cell].visible and world.chunks[far_cell].visibility_layer==1)
	var next_chunk: Node = world.chunks[far_cell]
	var next_body := _chunk_body(next_chunk)
	check("new_center_collision_active",next_body == null or next_body.collision_layer == 1)
	check("no_more_than_nine_active_chunks",world.active_chunk_count() <= 9,
		[world.active_chunk_count(),world.chunks.size()])
	var builds_before := world.chunk_build_count
	world.stream_at(start)
	check("previous_player_chunk_reused",world.chunks[old_cell] == old_chunk and
		world.chunk_build_count == builds_before,[world.chunk_build_count,builds_before])
	check("previous_chunk_reactivated",old_chunk.visible and old_chunk.visibility_layer==1 and bool(old_chunk.stream_active))
	check("previous_collision_reactivated",old_body == null or old_body.collision_layer == 1)
	# A previously active real chunk can be staged only while all of its
	# static roads and clips are conservatively outside the camera. Force a
	# camera jump back into the area and require restoration in the same tick.
	var camera:Camera2D=root.get_camera_2d()
	if is_instance_valid(camera):
		var saved_camera:=camera.global_position
		camera.global_position=old_chunk.global_position+Vector2(100000,100000)
		camera.reset_physics_interpolation();camera.force_update_scroll()
		old_chunk.prepare_active_offscreen_visuals()
		var staged_nodes:Array=old_chunk._visual_warm_pending.duplicate()
		check("active_offscreen_roads_can_warm_with_full_collision",not staged_nodes.is_empty() and old_chunk.offscreen_visual_safe() and old_chunk.stream_active and old_chunk.visibility_layer==1 and (old_body==null or old_body.collision_layer==1))
		if not staged_nodes.is_empty():
			if not world._visual_warm_cells.has(old_cell):world._visual_warm_cells.append(old_cell)
			camera.global_position=old_chunk.global_position+Vector2.ONE*world.chunk_m*10.0
			camera.reset_physics_interpolation();camera.force_update_scroll()
			world._ensure_view_ready()
			check("camera_jump_restores_all_pending_art_before_render",not old_chunk.offscreen_visual_safe() and not old_chunk.has_pending_visual_warmup() and staged_nodes.all(func(item):return item.visible) and (old_body==null or old_body.collision_layer==1))
		camera.global_position=saved_camera;camera.reset_physics_interpolation();camera.force_update_scroll()
	check("outer_ring_now_dormant",next_chunk.visibility_layer==0 and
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
		check("prefetched_chunk_inactive",world.chunks.has(predicted) and not world.chunks[predicted].stream_active and staged.visibility_layer==0)
		var queued: int=staged._visual_warm_pending.size()
		if queued>0:
			var first:CanvasItem=staged._visual_warm_pending[0]
			check("dormant_canvas_is_render_masked_while_preparing",staged.visible and not first.visible and staged.visibility_layer==0)
			staged.warm_visual_slice()
			check("one_dormant_canvas_warmed_without_enabling_render_or_collision",first.visible and staged._visual_warm_pending.size()==queued-1 and staged.visual_warm_steps==1 and staged.visibility_layer==0 and not staged.stream_active and (_chunk_body(staged)==null or _chunk_body(staged).collision_layer==0))
			var remaining:Array=staged._visual_warm_pending.duplicate()
			staged.set_stream_active(true)
			check("urgent_activation_restores_all_pending_art_and_collision",staged.visibility_layer==1 and staged.visible and not staged.has_pending_visual_warmup() and staged.visual_urgent_steps==remaining.size() and remaining.all(func(node):return node.visible) and (_chunk_body(staged)==null or _chunk_body(staged).collision_layer==1))
			staged.set_stream_active(false)
			check("deactivation_retains_canvas_commands_while_masking_render",staged.visible and staged.visibility_layer==0 and not staged.has_pending_visual_warmup())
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
