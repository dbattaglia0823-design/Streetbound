extends SceneTree
## Verify that the default driving minimap uses asynchronous raster tiles
## from actual baked map geometry without cloning world terrain or roads.
const Tiles=preload("res://scripts/world/coast_minimap_tiles.gd")
var failures:Array[String]=[]
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool)->void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:failures.append(label)

func _run()->void:
	var scene:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(scene);current_scene=scene
	await process_frame
	scene.vehicle_ownership.persist_enabled=false
	if is_instance_valid(scene.get("living_world")):scene.living_world.persist=false
	var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
	var mini:Control=hud.mini_view
	var atlas:Control=hud.full_view
	check("default_compact_minimap_avoids_native_world_mirror",mini.ink.lightweight and mini.ink.mirror==null and mini.ink._surface==null and mini.ink._patch_surface==null and not atlas.ink.lightweight)
	var tiles:Node2D=mini.ink.tiles
	var origin:Vector2=mini.center_m
	var start:=Time.get_ticks_msec()
	while tiles.upload_count<3 and Time.get_ticks_msec()-start<12000:
		await process_frame
	check("actual_map_worker_builds_and_uploads_tiles",tiles.upload_count>=3 and tiles.tiles.size()>=3)
	check("tile_texture_is_bounded",tiles.tiles.values().all(func(sprite):return sprite.texture.get_size()==Vector2(192,192)))
	var prior:int=tiles.upload_count
	for i in 12:await process_frame
	check("unchanged_view_reuses_uploaded_tiles",tiles.upload_count>=prior and tiles.tiles.size()<=Tiles.CACHE_LIMIT+1)
	# Synthetic tiny road/terrain source validates real surface pixels and a
	# rotated footprint independently of GPU/driver image readback.
	var source={"props":[{"p":[70,70],"size":[14,20],"angle":.4,"kind":"building","color":"bdb9a7"}],
		"roads":[{"width":12,"surface":"GRAVEL"},{"width":14,"surface":"ASPHALT","elevation":{"start_layer":-1,"end_layer":-1}}],
		"segments":[{"a":[10,96],"b":[180,96],"road":0},{"a":[90,15],"b":[90,180],"road":1}],"junctions":[]}
	var section={"props":[0],"segments":[0,1],"terrain":[],"junctions":[]}
	var surface:=Tiles.raster(Vector3i.ZERO,192,section,source)
	var underground:=Tiles.raster(Vector3i(0,0,-1),192,section,source)
	check("paved_and_unpaved_use_distinct_real_map_materials",surface.get_pixel(60,96).is_equal_approx(Color("a1947d")))
	check("surface_does_not_draw_covered_tunnel",surface.get_pixel(90,40).is_equal_approx(Color("a3b789")))
	check("underground_route_visible_at_actual_layer",underground.get_pixel(90,40).is_equal_approx(Color("58656c")) and underground.get_pixel(90,96).is_equal_approx(Color("58656c")))
	check("building_footprint_drawn",surface.get_pixel(70,70).is_equal_approx(Color("bdb9a7")))
	# Sample projection callback timing on identical movement trace, not GPU FPS.
	hud.set_process(false)
	var samples:PackedFloat64Array=[]
	for i in 150:
		mini.player_m=origin+Vector2(i*3,0)
		var t:=Time.get_ticks_usec()
		mini.update_view_pose()
		samples.append(float(Time.get_ticks_usec()-t)*.001)
		await process_frame
	samples.sort()
	print("COMPACT MINIMAP POSE p95_ms=",samples[ceili(samples.size()*.95)-1]," p99_ms=",samples[ceili(samples.size()*.99)-1]," built=",tiles.upload_count)
	check("player_marker_and_tile_projection_remain_synchronized",mini.cursor.position.distance_to(Vector2(122,122))<.001 and tiles.view_center==mini.center_m)
	hud.set_process(true)
	hud.large=true;hud._process(0)
	check("opening_atlas_suspends_minimap_cpu_and_gpu",mini.process_mode==Node.PROCESS_MODE_DISABLED and hud.mini_render.render_target_update_mode==SubViewport.UPDATE_DISABLED)
	hud.large=false;hud._process(0)
	check("reopening_minimap_resumes_own_processing",mini.process_mode==Node.PROCESS_MODE_PAUSABLE)
	hud.set_detailed_minimap(true)
	check("optional_detail_mode_remains_available",mini.ink.mirror_enabled and is_instance_valid(mini.ink.mirror))
	hud.set_process(false)
	var native_samples:=PackedFloat64Array()
	for i in 150:
		mini.player_m=origin+Vector2(i*3,0)
		var t:=Time.get_ticks_usec()
		mini.update_view_pose()
		native_samples.append(float(Time.get_ticks_usec()-t)*.001)
		await process_frame
	native_samples.sort()
	print("NATIVE MINIMAP POSE p95_ms=",native_samples[ceili(native_samples.size()*.95)-1]," p99_ms=",native_samples[ceili(native_samples.size()*.99)-1]," cloned_chunks=",mini.ink.mirror.built_count)
	hud.set_process(true)
	hud.set_detailed_minimap(false)
	check("switch_back_releases_native_mirror",mini.ink.lightweight and mini.ink.mirror==null)
	print("BACKGROUND MINIMAP: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
