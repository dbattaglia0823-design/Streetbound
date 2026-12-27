extends SceneTree
## Navigation invariants and cache bounds for the playable atlas/minimap.
const Overview=preload("res://scripts/dev/editor_world_overview.gd")
const HUD=preload("res://scripts/world/world_map_hud.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(name: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL",name])
	if not passed: failures.append(name)

func run() -> void:
	set_meta("streetbound_test_native_minimap",true)
	# Check camera-sized raster planning independently of GPU availability.
	var extent:=Rect2(Vector2.ZERO,Vector2(128000,96000))
	var resolution_ok:=true
	for zoom in [.01,.04,.1,.35,1.0,5.0]:
		for center in [extent.get_center(),Vector2(1000,1000),extent.end-Vector2(1000,1000)]:
			var plan:=Overview.plan_region(extent,center,Vector2(1440,900),zoom,1.0)
			var region: Rect2=plan.region
			var visible_region: Rect2=plan.visible
			var raster: Vector2i=plan.size
			resolution_ok=resolution_ok and region.encloses(visible_region) and extent.encloses(region) and raster.x<=4096 and raster.y<=4096 and float(plan.density)>=zoom
	check("overview_resolution_matches_camera_at_all_supported_detail_scales",resolution_ok)
	check("overview_4k_has_bounded_render_target",Overview.plan_region(extent,extent.get_center(),Vector2(1440,900),.5,3.0).size.x<=4096)
	check("minimap_density_scales_without_unbounded_allocation",HUD.minimap_render_size(1.0)==Vector2i(488,488) and HUD.minimap_render_size(2.5)==Vector2i(976,976) and HUD.minimap_render_size(10.0)==Vector2i(976,976))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.vehicle.set_physics_process(false)
	await process_frame
	var hud: Node
	for child in main.get_children():
		if child.get_script()==load("res://scripts/world/world_map_hud.gd"): hud=child
	check("atlas_attached_to_playable_world",hud!=null)
	if hud==null:
		quit(1)
		return
	var atlas: Control = hud.full_view
	var mini: Control = hud.mini_view
	check("minimap_native_supersampling_preserves_logical_coordinates",hud.mini_render.size.x>=488 and hud.mini_render.size_2d_override==Vector2i(244,244) and hud.mini_render.size_2d_override_stretch and mini.custom_minimum_size==Vector2(244,244) and hud.mini_image.size==Vector2(244,244))
	hud.large=true
	await process_frame
	atlas.focus_on(Vector2(500,580),atlas.fit_scale*8)
	var pointer := Vector2(620,300)
	var before: Vector2 = atlas.center_m+(pointer-atlas.custom_minimum_size*.5)/atlas.pixels_per_m
	atlas.zoom_at(1.3,pointer)
	var after: Vector2 = atlas.center_m+(pointer-atlas.custom_minimum_size*.5)/atlas.pixels_per_m
	check("zoom_preserves_place_under_pointer",before.distance_to(after)<.01)
	var prior: Vector2 = atlas.center_m
	var press := InputEventMouseButton.new()
	press.button_index=MOUSE_BUTTON_LEFT
	press.pressed=true
	atlas._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.relative=Vector2(30,-20)
	atlas._gui_input(motion)
	check("drag_pans_map_in_world_units",atlas.center_m.distance_to(prior-motion.relative/atlas.pixels_per_m)<.01)
	press.pressed=false
	atlas._gui_input(press)
	check("drag_releases",not atlas.dragging)
	atlas.zoom_at(1000,atlas.custom_minimum_size*.5)
	check("zoom_is_bounded",is_equal_approx(atlas.pixels_per_m,atlas.fit_scale*18))
	atlas.focus_on(Vector2(500,580),atlas.fit_scale*8)
	atlas._update_translation()
	var cached: Vector2 = atlas.ink.center
	atlas.center_m+=Vector2(10,0)/atlas.pixels_per_m
	atlas._update_translation()
	check("small_pan_reuses_static_geometry",atlas.ink.center==cached)
	atlas.center_m+=Vector2(90,0)/atlas.pixels_per_m
	atlas._update_translation()
	check("large_pan_refreshes_padded_detail",atlas.ink.center==atlas.center_m)
	atlas.follow_car=true
	atlas.focus_on(Vector2(1050,580))
	check("destination_focus_leaves_car_tracking",not atlas.follow_car and atlas.center_m==Vector2(1050,580))
	check("neighborhood_has_building_footprints",hud.model.props_in(Rect2(Vector2(250,350),Vector2(400,300))).size()>30)
	atlas.fit_region()
	check("fit_restores_whole_region",atlas.center_m==hud.model.extent*.5 and is_equal_approx(atlas.pixels_per_m,atlas.fit_scale))
	hud.large=false
	main.vehicle.position=Vector2(500,580)*20
	for i in 3: await process_frame
	check("minimap_tracks_car_at_local_scale",mini.center_m.distance_to(main.vehicle.position/20)<.01 and is_equal_approx(mini.pixels_per_m,mini.custom_minimum_size.x/460.0))
	check("minimap_cursor_stays_centered",mini.cursor.position.distance_to(mini.custom_minimum_size*.5)<.01)
	# Moving the view must translate the already drawn route/contact markers
	# even when their inexpensive periodic redraw hasn't run yet.
	var anchor:=Vector2(530,550)
	var old_marker_center:Vector2=mini.activity_overlay._draw_center
	main.vehicle.position+=Vector2(4.0,-3.0)*20.0
	main.vehicle.reset_physics_interpolation()
	hud._process(0.0)
	mini.update_view_pose()
	var wanted:Vector2=(anchor-mini.center_m)*mini.pixels_per_m+mini.custom_minimum_size*.5
	check("cached_activity_translation_matches_current_car",
		mini.activity_overlay._draw_center==old_marker_center and
		(mini.activity_overlay.position+mini.activity_overlay._draw_point(anchor)).distance_to(wanted)<.01)
	check("cached_race_route_translation_matches_current_car",
		(mini.race_overlay.position+mini.race_overlay._on_map(anchor)).distance_to(wanted)<.01)
	check("process_time_map_transforms_opt_out_of_world_interpolation",
		mini.physics_interpolation_mode==Node.PHYSICS_INTERPOLATION_MODE_OFF and
		mini.ink.physics_interpolation_mode==Node.PHYSICS_INTERPOLATION_MODE_OFF)
	# The grade revision is independent of chunk eviction and origin.
	var mirror:Node2D=mini.ink.mirror
	mirror.sync_grade_visibility()
	var revision:int=mirror.grade_revision
	var original_layer:int=main.ground.viewed_road_layer
	var original_overhead:int=main.ground.overhead_road_layer
	main.ground.viewed_road_layer=-1
	main.ground.overhead_road_layer=0
	mirror.sync_grade_visibility()
	check("cached_map_grade_changes_without_rebuilding_geometry",mirror.grade_revision==revision+1)
	mirror.sync_grade_visibility()
	check("same_grade_does_not_repaint_again",mirror.grade_revision==revision+1)
	main.ground.viewed_road_layer=original_layer
	main.ground.overhead_road_layer=original_overhead
	mirror.sync_grade_visibility()

	check("local_street_lookup",not hud.model.nearest_road(Vector2(500,580)).is_empty())
	print("MAP DETAIL TESTS: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
