extends SceneTree
## Temporary/GPU-aware diagnostic for the ACTUAL game canvas. Headless scene
## checks only verify objects were instantiated, not that pixels were drawn.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")


func expect(label: String, condition: bool, value: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if condition else "FAIL", label, value])
	if not condition:
		failures.append(label)


func _run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.vehicle.set_physics_process(false)
	for frame in 55:
		await process_frame
	var ground: MorrowCoast = game.ground
	var car: VehicleController2D = game.vehicle
	var cam: Camera2D
	for node in game.get_children():
		if node is Camera2D:
			cam = node
	if is_instance_valid(ground.living_world):
		ground.living_world.persist=false
		ground.living_world.seconds=12.0*3600
		ground.living_world._refresh()
		ground.living_world.set_process(false)
	var first: Vector2i = Vector2i((ground.spawn_position() / (ground.chunk_m * 20.0)).floor())
	var chunk: Node2D = ground.chunks.get(first)
	expect("spawn_chunk_active", chunk != null and chunk.is_visible_in_tree(),
		[chunk, first, ground.chunks.size()])
	var roads := 0
	var buildings := 0
	if chunk != null:
		for child in chunk.get_children():
			if child.get_script() == load("res://scripts/world/coast_roads.gd"):
				roads += 1
			if child.get_script() == load("res://scripts/world/coast_scenery.gd"):
				buildings += 1
	print("GAME RENDER DIAG: spawn=", ground.spawn_position(),
		" car=",car.global_position," camera=",cam.global_position,
		" zoom=",cam.zoom," canvas=",root.canvas_transform,
		" chunk=",chunk.global_position," chunk_z=",chunk.z_index,
		" child_roads=",roads," child_scenery=",buildings,
		" source_segments=",ground.data.chunks["%d,%d"%[first.x,first.y]].segments.size(),
		" source_props=",ground.data.chunks["%d,%d"%[first.x,first.y]].props.size())
	expect("spawn_world_render_nodes_ready", roads >= 3 and buildings >= 1)
	expect("first_driving_frame_contains_authored_spawn",cam.global_position.distance_to(ground.spawn_position())<250 and cam.zoom.x>0,cam.zoom)
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	print("GAME RENDER DIAG: driver=",DisplayServer.get_name(),
		" rendering=",RenderingServer.get_rendering_device(),
		" screenshot=",shot.get_width(),"x",shot.get_height())
	if shot.get_width() > 0 and shot.get_height() > 0:
		shot.convert(Image.FORMAT_RGB8)
		var corners := []
		for py in [shot.get_height() / 4,shot.get_height()/2,shot.get_height()*3/4]:
			for px in [shot.get_width()/4,shot.get_width()/2,shot.get_width()*3/4]:
				corners.append(shot.get_pixel(int(px),int(py)).to_html(false))
		print("GAME RENDER PIXELS 9: ",corners)
		# Actual pixel readback at the immutable authored spawn's garage,
		# entrance parking and nearby grass, away from player/HUD.
		var samples: Dictionary={}
		var candidates: Dictionary={"garage":[Vector2(84,617),Vector2(85,625),Vector2(85,633),Vector2(87,630),Vector2(86,612)],"pavement":[Vector2(122,612),Vector2(124,617),Vector2(128,626),Vector2(121,635)],"terrain":[Vector2(106,657),Vector2(135,653),Vector2(126,655),Vector2(145,657)]}
		var logical_size:=Vector2(float(ProjectSettings.get_setting("display/window/size/viewport_width",1440)),float(ProjectSettings.get_setting("display/window/size/viewport_height",900)))
		for name in candidates:
			samples[name]=[]
			for point in candidates[name]:
				var pixel: Vector2=root.canvas_transform*(point*20.0)*Vector2(float(shot.get_width())/logical_size.x,float(shot.get_height())/logical_size.y)
				if not Rect2(Vector2.ZERO,Vector2(shot.get_width(),shot.get_height())).has_point(pixel):continue
				var ink:=shot.get_pixelv(Vector2i(pixel))
				samples[name].append(ink)
				print("GAME WORLD PIXEL ",name," at ",point," = ",ink.to_html(false))
		var garage_visible: bool=samples.garage.any(func(c:Color):return c.r>.22 and absf(c.r-c.g)<.22 and absf(c.g-c.b)<.22)
		var pavement_visible: bool=samples.pavement.any(func(c:Color):return c.r<.62 and absf(c.b-c.r)<.18 and c.g<c.r+.15)
		expect("actual_game_draws_authored_garage_pixels",garage_visible,samples.garage)
		expect("actual_game_draws_authored_parking_pavement_pixels",pavement_visible,samples.pavement)
		var distinct:=false
		for g in samples.garage:
			for road in samples.pavement:
				if absf(g.r-road.r)+absf(g.g-road.g)+absf(g.b-road.b)>.13:distinct=true
		expect("garage_art_distinct_from_drive_surface",distinct)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.runtime"))
		shot.save_png("res://.runtime/active-startup-render.png")
		# No 120KB base64 payload in normal CI. Set env only for pixel
		# debugging when an actual visual regression is suspected.
		if OS.has_environment("STREETBOUND_RENDER_JPEG_DEBUG"):
			var encoded := Marshalls.raw_to_base64(shot.save_jpg_to_buffer(0.7))
			print("GAME_SCREENSHOT_BEGIN")
			for i in ceili(float(encoded.length())/900.0):
				print("IMAGECHUNK:",encoded.substr(i*900,900))
			print("GAME_SCREENSHOT_END")
	else:
		expect("actual_image_available",false)
	ground.set_performance_debug(true)
	ground._update_performance_display()
	var diagnostics: String = ground.performance_label.text
	expect("F7_reports_live_roads_and_scenery_not_just_archive",
		diagnostics.contains("Archive roads %d | scenery %d"%[ground.data.roads.size(),ground.data.props.size()]) and
		diagnostics.contains("Visible road batches") and
		diagnostics.contains("Props "),diagnostics)
	ground.set_performance_debug(false)
	# The intro camera must return to normal follow/zoom after driving.
	car.linear_velocity = Vector2.UP * 2.0
	car.global_position += Vector2(35.5 * 20.0, 0.0)
	cam._physics_process(1.0 / 60.0)
	expect("driving_disengages_temporary_neighborhood_overview",
		not bool(cam._neighborhood_view_active))
	print("ACTUAL GAME RENDER DIAGNOSTIC: ",
		"PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
