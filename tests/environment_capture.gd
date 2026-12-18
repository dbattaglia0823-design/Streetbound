extends SceneTree
## Fixed views of the production chunk renderer. No HUD, moving actors or simulation.
func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var skyline:="--skyline" in OS.get_cmdline_user_args()
	var source:="res://.runtime/breakwater.json"
	if skyline:
		source="res://.runtime/skyline-before.json" if "--before" in OS.get_cmdline_user_args() else "res://.runtime/skyline-after.json"
	var target := "user://streetbound-maps/breakwater-%d.stream.json" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target.get_base_dir()))
	if DirAccess.copy_absolute(ProjectSettings.globalize_path(source), ProjectSettings.globalize_path(target)) != OK:
		push_error("Bake tests/fixtures/breakwater.world.json to .runtime/breakwater.json first")
		quit(1)
		return
	var load_started:=Time.get_ticks_usec()
	var world := MorrowCoast.new()
	world.archive_override_path = target
	root.add_child(world)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(target))
	if not world.initialization_complete or DisplayServer.get_name() == "headless":
		quit(1)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var camera := Camera2D.new()
	root.add_child(camera)
	camera.make_current()
	var views := {"square":Vector3(498,400,.64), "merge":Vector3(580,400,1.0), "soil":Vector3(500,470,.66), "rain":Vector3(498,400,.64)}
	if skyline:
		print("SKYLOAD ms=", (Time.get_ticks_usec()-load_started)/1000.0)
		views={"square":Vector3(500,400,.53),"yard":Vector3(472,381,2.6),"street":Vector3(385,400,.66),
			"freight":Vector3(438,380,3.0),"rain":Vector3(500,400,.53),"street_dusk":Vector3(385,400,.66)}
	for label in views:
		if label=="rain":
			# Fixed wet dusk preset. No live weather controller in this scene.
			var dusk:=CanvasModulate.new()
			dusk.name="WorldDaylight"
			dusk.color=Color(.42,.51,.68)
			root.add_child(dusk)
			preload("res://scripts/world/road_surface.tres").set_shader_parameter("surface_wetness",.85)
			RenderingServer.global_shader_parameter_set("world_wetness",.85)
		var view: Vector3 = views[label]
		camera.position = Vector2(view.x,view.y)*20.0
		camera.zoom = Vector2.ONE*view.z
		camera.reset_physics_interpolation()
		for frame in 25:
			world.stream_at(camera.position)
			await process_frame
		if label=="square":
			await physics_frame
			var point:=PhysicsPointQueryParameters2D.new()
			point.collision_mask=1
			point.position=Vector2(478,421)*20.0
			var space:=root.world_2d.direct_space_state
			var solid:=not space.intersect_point(point,1).is_empty()
			point.position=Vector2(498,400)*20.0
			if not solid or not space.intersect_point(point,1).is_empty():
				printerr("FAIL Breakwater house centre or intersection clearance")
				quit(1)
				return
			print("BREAKWATER COLLISION PASS")
		if skyline and label=="yard":
			await physics_frame
			var query:=PhysicsPointQueryParameters2D.new()
			query.collision_mask=1
			var space_yard:=root.world_2d.direct_space_state
			for i in 9:
				query.position=Vector2(467+(i%3)*5,378+floori(i/3.0)*3.2)*20.0
				if space_yard.intersect_point(query,1).is_empty():
					printerr("FAIL missing yard collider ",i)
					quit(1)
					return
			print("SKYLINE YARD PASS")
		if skyline and label in ["street","freight"]:
			await physics_frame
			var slots: Array=JSON.parse_string(FileAccess.get_file_as_string("res://.runtime/skyline-%s.json" % label))
			var probe:=PhysicsPointQueryParameters2D.new()
			probe.collision_mask=1
			var physics:=root.world_2d.direct_space_state
			for slot in slots:
				var center:=Vector2(slot[0],slot[1])
				var span:=Vector2(slot[2],slot[3])
				var angle:=deg_to_rad(float(slot[4]))
				# The reference sprites include differing margins. Check the
				# new solids just inside each edge as well as at the centre.
				var inside:=[Vector2.ZERO]
				if not "--before" in OS.get_cmdline_user_args():
					inside.append_array([Vector2.LEFT*.44,Vector2.RIGHT*.44,Vector2.UP*.44,Vector2.DOWN*.44])
				for offset in inside:
					probe.position=(center+(span*Vector2(offset)).rotated(angle))*20.0
					if physics.intersect_point(probe,1).is_empty():
						printerr("FAIL ",label," missing solid ",center," ",offset)
						quit(1)
						return
				for direction in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN,Vector2.ZERO]:
					var outside:=center+((span*.5+Vector2.ONE*.33)*Vector2(direction)).rotated(angle)
					if direction==Vector2.ZERO:
						outside.y=400
					probe.position=outside*20.0
					if not physics.intersect_point(probe,1).is_empty():
						printerr("FAIL ",label," blocked ",outside)
						quit(1)
						return
			print("SKYLINE ",str(label).to_upper()," PASS ",slots.size())
		var samples := PackedFloat64Array()
		var last := Time.get_ticks_usec()
		for frame in 48:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			samples.append((now-last)/1000.0)
			last = now
		samples.sort()
		if skyline:
			print("SKYMEM ",label," textures=",Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)," static=",Performance.get_monitor(Performance.MEMORY_STATIC))
		var shot := root.get_texture().get_image()
		if shot == null or not world.failed_chunks.is_empty() or shot.save_png("res://.runtime/breakwater_%s.png"%label) != OK:
			quit(1)
			return
		print("BREAKWATER ",label," ",shot.get_size()," p50_ms=",samples[24]," p95_ms=",samples[45]," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		if "--preview" in OS.get_cmdline_user_args():
			shot.resize(960 if skyline else 768,600 if skyline else 480,Image.INTERPOLATE_LANCZOS)
			var preview := Marshalls.raw_to_base64(shot.save_webp_to_buffer(true,.84))
			for start in range(0,preview.length(),4096):
				print("VIEW ",label," ",preview.substr(start,4096))
	world.queue_free()
	camera.queue_free()
	await process_frame
	await process_frame
	print("BREAKWATER PASS")
	quit()
