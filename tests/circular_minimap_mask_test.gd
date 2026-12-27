extends SceneTree
## Circular mode must cut out the whole live map, not just add an outline
## above a square viewport. Test both saved-setting display modes.
var failures: Array[String]=[]

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, success: bool, detail: Variant="") -> void:
	print("%s %s: %s" % ["PASS" if success else "FAIL",label,detail])
	if not success:
		failures.append(label)

func _run() -> void:
	set_meta("streetbound_test_native_minimap",true)
	var scene: Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var hud: Node=get_first_node_in_group("streetbound_world_map_hud")
	check("map_available",hud!=null)
	if hud==null:
		quit(1);return
	var mini: Control=hud.mini_view
	var atlas: Control=hud.full_view
	check("compact_border_only_minimap",hud.mini.custom_minimum_size==Vector2(252,252) and hud.mini_frame.custom_minimum_size==Vector2(244,244) and not mini.scale_bar.visible)
	var image: TextureRect=hud.mini_image
	var offscreen: SubViewport=hud.mini_render
	var enemy_layer: Node2D=mini.get_node_or_null("MinimapEnemies")
	check("enemy_dots_are_in_the_live_masked_minimap",
		enemy_layer!=null and enemy_layer.z_index>mini.race_overlay.z_index and
		enemy_layer.z_index<mini.cursor.z_index and
		atlas.get_node_or_null("MinimapEnemies")==null)
	if enemy_layer!=null:
		var EnemyMarkers=load("res://scripts/world/map_enemy_overlay.gd")
		check("enemy_dots_are_small_red_circles",
			enemy_layer.get_script()==EnemyMarkers and
			is_equal_approx(EnemyMarkers.DOT_RADIUS,3.0) and
			EnemyMarkers.DOT_COLOR.r>0.8 and
			EnemyMarkers.DOT_COLOR.g<0.4)
		check("no_enemy_dots_outside_races_or_roaming_encounters",
			(enemy_layer.call("visible_enemy_positions") as PackedVector2Array).is_empty())
		# Roaming enemies use one group, without requiring a race or map changes.
		var roaming:=Node2D.new()
		roaming.name="RoamingEnemyMapFixture"
		roaming.add_to_group("minimap_enemy")
		scene.add_child(roaming)
		roaming.global_position=scene.vehicle.global_position+Vector2(200,0)
		hud._process(0.0)
		mini._process(0.0)
		var roaming_dots: PackedVector2Array=enemy_layer.call("visible_enemy_positions")
		check("future_roaming_enemy_group_appears_without_a_race",
			roaming_dots.size()==1)
		if roaming_dots.size()==1:
			var predicted: Vector2=EnemyMarkers.map_position(roaming.global_position,
				mini.center_m,mini.pixels_per_m,mini.custom_minimum_size)
			check("roaming_enemy_dot_uses_live_map_coordinates",
				roaming_dots[0].distance_to(predicted)<0.01)
		roaming.global_position+=Vector2(320,0)
		var moved_dots: PackedVector2Array=enemy_layer.call("visible_enemy_positions")
		check("enemy_dot_tracks_moving_vehicles",
			moved_dots.size()==1 and moved_dots[0].distance_to(roaming_dots[0])>1.0)
		# Race rivals must only appear during their own countdown/race, not
		# while a previous race is idle or showing results.
		var race: Node2D=scene.extra_races[0]
		var rival:=Node2D.new()
		rival.name="RaceEnemyMapFixture"
		rival.add_to_group("race_opponent")
		race.add_child(rival)
		rival.global_position=scene.vehicle.global_position+Vector2(0,200)
		check("idle_race_does_not_show_opponent_dot",
			(enemy_layer.call("visible_enemy_positions") as PackedVector2Array).size()==1)
		var original_state: String=str(race.get("state"))
		race.set("state","countdown")
		check("race_countdown_shows_red_opponent_dot",
			(enemy_layer.call("visible_enemy_positions") as PackedVector2Array).size()==2)
		race.set("state","running")
		check("active_race_keeps_opponent_dot",
			(enemy_layer.call("visible_enemy_positions") as PackedVector2Array).size()==2)
		race.set("state","results")
		check("finished_race_removes_opponent_dot",
			(enemy_layer.call("visible_enemy_positions") as PackedVector2Array).size()==1)
		race.set("state",original_state)
		rival.queue_free()
		roaming.global_position=scene.vehicle.global_position+Vector2(9000,0)
		check("enemy_dots_outside_map_are_hidden",
			(enemy_layer.call("visible_enemy_positions") as PackedVector2Array).is_empty())
		check("circular_enemy_dots_do_not_leak_into_corners",
			not EnemyMarkers.within_map(Vector2(10,10),Vector2(244,244),"circle") and
			EnemyMarkers.within_map(Vector2(122,122),Vector2(244,244),"circle"))
		roaming.queue_free()
	check("live_map_composited_into_correct_square_source",
		mini.get_viewport()==offscreen and offscreen.size.x>=488 and offscreen.size.x<=976 and offscreen.size.x==offscreen.size.y and offscreen.size_2d_override==Vector2i(244,244) and offscreen.size_2d_override_stretch and
		image.texture==offscreen.get_texture() and
		mini.ink.mirror_enabled and mini.ink.mirror.available)
	check("native_map_layering_unchanged",
		mini.ink.mirror.z_index < mini.ink.z_index and
		mini.ink.z_index < mini.cursor.z_index and
		atlas.get_viewport()!=offscreen and not atlas.miniature)
	check("square_is_default_and_opaque",
		hud.minimap_shape=="square" and
		not bool(hud.mini_mask.get_shader_parameter("circle_mode")) and
		(hud.mini.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a>.9)
	hud.set_minimap_shape("circle")
	check("circle_setting_masks_finished_texture",
		mini.minimap_shape=="circle" and
		bool(hud.mini_mask.get_shader_parameter("circle_mode")) and
		mini.clip_children==CanvasItem.CLIP_CHILDREN_DISABLED and
		(hud.mini.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a<.01)
	check("compass_scale_shift_inside_round_map",
		bool(mini.scale_bar.get("circular")))
	# Verify the final shader alpha through an independent transparent
	# renderer: neither native chunk z-index nor POI overlays can escape it.
	var probe:=SubViewport.new()
	probe.size=Vector2i(244,244)
	probe.disable_3d=true
	probe.transparent_bg=true
	probe.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(probe)
	var surface:=TextureRect.new()
	surface.size=Vector2(244,244)
	surface.texture=offscreen.get_texture()
	surface.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	surface.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	surface.size=Vector2(244,244)
	surface.material=hud.mini_mask
	surface.stretch_mode=TextureRect.STRETCH_SCALE
	probe.add_child(surface)
	for i in 4:
		await process_frame
	# Fixed headless frames advance the SubViewport without relying on a
	# display-server post-draw signal (not emitted by all CI renderers).
	var image_pixels: Image=probe.get_texture().get_image()
	if image_pixels==null or image_pixels.is_empty():
		check("round_map_render_available",false)
	else:
		check("circle_actual_corners_are_alpha_clipped",
			image_pixels.get_pixel(0,0).a<.04 and
			image_pixels.get_pixel(243,0).a<.04 and
			image_pixels.get_pixel(0,243).a<.04 and
			image_pixels.get_pixel(243,243).a<.04)
		check("circle_keeps_true_map_center",
			image_pixels.get_pixel(122,122).a>.9)
	var pressed:=InputEventMouseButton.new()
	pressed.button_index=MOUSE_BUTTON_LEFT
	pressed.pressed=true
	pressed.position=Vector2(0,0)
	hud.large=false
	hud._minimap_clicked(pressed)
	check("transparent_corner_does_not_open_atlas",not hud.large)
	pressed.position=Vector2(122,122)
	hud._minimap_clicked(pressed)
	check("clicking_circle_still_opens_atlas",hud.large)
	hud._process(0.0)
	check("minimap_does_not_render_under_full_atlas",
		offscreen.render_target_update_mode==SubViewport.UPDATE_DISABLED)
	hud.large=false
	hud._process(0.0)
	check("minimap_gpu_updates_restored_after_atlas",
		offscreen.render_target_update_mode==(SubViewport.UPDATE_ONCE if hud.minimap_fps_limit>0 else SubViewport.UPDATE_ALWAYS))
	hud.minimap_fps_limit=0
	hud._process(0.0)
	check("minimap_unlimited_mode_updates_every_frame",offscreen.render_target_update_mode==SubViewport.UPDATE_ALWAYS)
	hud.minimap_fps_limit=60
	hud._process(0.0)
	check("minimap_capped_mode_requests_refresh",offscreen.render_target_update_mode==SubViewport.UPDATE_ONCE)
	hud.set_minimap_shape("square")
	for i in 2:
		await process_frame
	# Fixed headless frames advance the SubViewport without relying on a
	# display-server post-draw signal (not emitted by all CI renderers).
	image_pixels=probe.get_texture().get_image()
	var opaque_square: bool=image_pixels!=null and not image_pixels.is_empty()
	if opaque_square:
		opaque_square=image_pixels.get_pixel(0,0).a>.9
	check("square_mode_restores_opaque_corners",
		not bool(hud.mini_mask.get_shader_parameter("circle_mode")) and
		(hud.mini.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a>.9 and
		opaque_square)
	check("atlas_shape_never_changes",
		not atlas.miniature and atlas.minimap_shape=="square")
	if DisplayServer.get_name()!="headless":
		var Car=load("res://scripts/world/traffic_car.gd")
		var cached:=true
		for i in Car.MODEL_PATHS.size():
			cached=cached and Car.art_cache.has(i) and not Car.art_cache[i].is_empty()
		for model in Car.patrol_models():
			cached=cached and Car.art_cache.has(str(model.texture))
		check("display_startup_warms_all_spawnable_traffic_art",cached)
		await _native_crop_pixels(scene,hud)
		await _native_rebase_order(scene,hud)
		await _native_motion_rebase(scene,hud)
	print("CIRCULAR MINIMAP MASK: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)

## The optimization changes only the render target rectangle. Compare the
## same-frame full native raster to its real pixel-aligned animated crop.
func _native_crop_pixels(scene:Node,hud:Node)->void:
	var ink:Node2D=hud.mini_view.ink
	var offscreen:SubViewport=hud.mini_render
	var base:SubViewport=ink._surface
	var patch:SubViewport=ink._patch_surface
	check("animated_crop_shares_exact_native_canvas",is_instance_valid(patch) and patch.find_world_2d()==base.find_world_2d() and ink._patch_sheet.texture==patch.get_texture() and ink._patch_sheet.z_index==ink._sheet.z_index and hud.mini_view.cursor.get_viewport()!=patch)
	# Stop automatic follow while taking two same-frame texture readbacks;
	# the actual map and shader resources remain unchanged.
	hud.set_process(false)
	ink.set_process(false)
	scene.vehicle.set_physics_process(false)
	scene.living_world.set_process(false)
	offscreen.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	for density in [2,4]:
		offscreen.size=Vector2i(244,244)*density
		ink._resize_surface()
		scene.ground.set_rain_intensity(.85 if density==4 else 0.0)
		for frame in 12:await process_frame
		ink.position=Vector2(17,-12)
		ink._request_patch_repaint()
		base.render_target_update_mode=SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var full_image:Image=base.get_texture().get_image()
		var patch_image:Image=patch.get_texture().get_image()
		var expected:Image=full_image.get_region(Rect2i(Vector2i(ink._patch_rect.position*density),patch_image.get_size()))
		var a:PackedByteArray=expected.get_data()
		var b:PackedByteArray=patch_image.get_data()
		check("crop_covers_live_cursor_and_preserves_density_"+str(density),ink._patch_rect.encloses(ink._visible_padded_crop().grow(1.0)) and patch.size.x<base.size.x and patch.size==patch.size_2d_override*density and a.size()==b.size() and a.size()>0)
		if a.size()!=b.size() or a.is_empty():continue
		var max_delta:=0;var changed:=0;var total:=0
		for i in a.size():
			var delta:=absi(a[i]-b[i])
			max_delta=maxi(max_delta,delta);total+=delta
			if delta>2:changed+=1
		# Different viewport dimensions can round anti-aliased edge pixels
		# slightly differently. Strict sparse byte tolerance catches any
		# projection, material, coverage, or render-order inconsistency.
		check("same_frame_native_crop_matches_full_pixels_"+str(density),max_delta<=16 and float(changed)/a.size()<=.001 and float(total)/a.size()<=.02,[max_delta,changed,total,a.size()])


## A real normal rebase must not issue a second complete raster merely
## because a child built new cells after the parent's bookkeeping.
func _native_rebase_order(scene:Node,hud:Node)->void:
	var ink:Node=hud.mini_view.ink
	var offscreen:SubViewport=hud.mini_render
	hud.set_process(false)
	hud.mini_view.set_process(false)
	ink.set_process(true)
	scene.vehicle.set_physics_process(false)
	scene.living_world.set_process(false)
	scene.ground.set_rain_intensity(0.0)
	offscreen.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	var old:=Vector2(111,580)
	var ppm:=244.0/460.0
	var dims:=Vector2(244,244)
	ink.configure(old,ppm,dims)
	for i in 30:await process_frame
	await RenderingServer.frame_post_draw
	check("rebase_initial_native_geometry_complete",ink.mirror.pending.is_empty() and ink._painted_chunks==ink.mirror.built_count)
	# A temporary known world coordinate tests real pixel projection
	# through the native viewport; no source art or map data is edited.
	var sentinel:=Polygon2D.new()
	sentinel.position=Vector2(220,580)*20.0
	sentinel.polygon=PackedVector2Array([Vector2(-150,-150),Vector2(150,-150),Vector2(150,150),Vector2(-150,150)])
	sentinel.color=Color(1,0,1,1)
	sentinel.z_as_relative=false
	sentinel.z_index=96
	ink.mirror.add_child(sentinel)
	ink._surface.render_target_update_mode=SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var new_center:=Vector2(244,580)
	var before:int=ink.mirror.built_count
	var refresh_before:int=ink.full_refreshes
	ink.configure(new_center,ppm,dims)
	var expected_cells:int=ink.mirror.pending.size()
	check("same_scale_rebase_requires_new_native_cells",expected_cells>0,expected_cells)
	var expected:Vector2=(Vector2(220,580)-new_center)*ppm+dims*.5+Vector2.ONE*85.0
	for f in 5:
		await process_frame
		await RenderingServer.frame_post_draw
		var density:=float(ink._surface.size.x)/float(ink._surface.size_2d_override.x)
		var pixels:Image=ink._surface.get_texture().get_image()
		var at:=Vector2i((expected*density).round())
		var pixel:Color=pixels.get_pixel(at.x,at.y) if pixels!=null and not pixels.is_empty() else Color.BLACK
		check("rebase_native_pixel_projection_%d"%f,pixel.r>.85 and pixel.b>.85 and pixel.g<.12 and ink._painted_center==new_center)
		check("rebase_paint_includes_current_frame_geometry_%d"%f,ink._painted_chunks==ink.mirror.built_count)
	check("rebase_no_redundant_full_repaint",ink.mirror.pending.is_empty() and ink.mirror.built_count-before==expected_cells and ink.full_refreshes-refresh_before==ceili(float(expected_cells)/3.0),[ink.full_refreshes-refresh_before,expected_cells])
	sentinel.queue_free()

## Real follow input must use a cropped native render at a moving rebase
## without leaving stale base pixels or gaps when the live crop moves.
func _native_motion_rebase(scene:Node,hud:Node)->void:
	var mini:Control=hud.mini_view
	var ink:Node=mini.ink
	var offscreen:SubViewport=hud.mini_render
	var ppm:=244.0/460.0
	var dims:=Vector2(244,244)
	var old:=Vector2(111,580)
	mini.pixels_per_m=ppm
	mini.center_m=old
	mini.player_m=old
	ink.configure(old,ppm,dims)
	for i in 30:await process_frame
	var sentinel:=Polygon2D.new()
	sentinel.position=Vector2(220,580)*20.0
	sentinel.polygon=PackedVector2Array([Vector2(-150,-150),Vector2(150,-150),Vector2(150,150),Vector2(-150,150)])
	sentinel.color=Color(1,0,1,1)
	sentinel.z_as_relative=false
	sentinel.z_index=96
	ink.mirror.add_child(sentinel)
	var count:int=ink.full_refreshes
	var before:int=ink.patch_refreshes
	var follow:=Vector2(246,580)
	mini.player_m=follow
	mini.update_view_pose()
	for i in 5:
		await process_frame
		await RenderingServer.frame_post_draw
		check("motion_crop_rebase_%d"%i,ink._motion_crop_only and ink._painted_center==follow and ink._patch_sheet.visible and not ink._sheet.visible and ink._surface.render_target_update_mode==SubViewport.UPDATE_DISABLED)
		var factor:=float(ink._patch_surface.size.x)/float(ink._patch_surface.size_2d_override.x)
		var expected:Vector2=(Vector2(220,580)-follow)*ppm+dims*.5+Vector2.ONE*85.0-ink._patch_rect.position
		var pixel_at:=Vector2i((expected*factor).round())
		var pixels:Image=ink._patch_surface.get_texture().get_image()
		var pixel:Color=pixels.get_pixel(pixel_at.x,pixel_at.y) if pixels!=null and not pixels.is_empty() else Color.BLACK
		check("motion_crop_native_pixel_%d"%i,pixel.r>.85 and pixel.b>.85 and pixel.g<.12)
	check("motion_crop_rebase_avoids_padded_repaints",ink.full_refreshes==count and ink.patch_refreshes>before and ink._painted_chunks==ink.mirror.built_count)
	# Move farther than the crop margin, but not enough to change projection.
	mini.player_m=follow+Vector2(45.0/ppm,0)
	mini.update_view_pose()
	await process_frame
	await RenderingServer.frame_post_draw
	check("motion_crop_escape_covered_without_padded_repaint",ink._painted_center==follow and ink._patch_rect.encloses(ink._visible_padded_crop().grow(1.0)) and ink.full_refreshes==count)
	sentinel.queue_free()
