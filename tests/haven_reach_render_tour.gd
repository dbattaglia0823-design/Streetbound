extends SceneTree
## Isolated graphical proof of actual gameplay and atlas (requires display/GPU).
const Publication=preload("res://scripts/world/world_publication.gd")
func _initialize() -> void:call_deferred("_run")
func _run() -> void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	var folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if folder.is_empty() or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile and capture folder required");quit(1);return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	if not bool(candidate.get("published",false)):quit(1);return
	set_meta("streetbound_test_drive_archive",candidate.archive)
	set_meta("streetbound_test_drive_map",candidate.id)
	var main:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 36:await process_frame
	if not main.ground.initialization_complete:quit(1);return
	var car:VehicleController2D=main.vehicle
	car.set_physics_process(false)
	var cam:Camera2D
	for child in main.get_children():
		if child is Camera2D:cam=child
	if cam==null:quit(1);return
	cam.set_physics_process(false)
	cam.set_process(false)
	cam.zoom=Vector2.ONE*.32
	var captures:Dictionary={"01_founders":Vector2(660,710),"02_downtown":Vector2(820,950),
		"03_windfield":Vector2(400,320),"04_circuit":Vector2(1630,580),
		"05_marina":Vector2(810,1655),"06_port":Vector2(980,1505),"07_bayview":Vector2(1310,1250),
		"08_parkway":Vector2(1740,410),"09_ridge":Vector2(1440,135),
		"11_old_haven_frontage":Vector2(425,1100),"12_bayview_frontage":Vector2(1270,800),
		"13_harbor_hill_frontage":Vector2(1310,1260),"14_west_shore_frontage":Vector2(225,760),
		"15_bluewater_drift_west":Vector2(2260,1240),"16_bluewater_drift_east":Vector2(2670,1240),
		"17_bluewater_yard_overview":Vector2(2470,1235)}
	for label in captures:
		var p:Vector2=captures[label]
		cam.zoom=Vector2.ONE*(.12 if str(label).begins_with("17") else .42 if str(label).begins_with("15") or str(label).begins_with("16") else .65 if str(label).begins_with("1") else .32)
		# Place the actual vehicle on the nearest real road instead of turf.
		var nearest:=INF
		var heading:=Vector2.UP
		var on_road:=p
		for seg in main.ground.data.segments:
			var a:=Vector2(seg.a[0],seg.a[1])
			var b:=Vector2(seg.b[0],seg.b[1])
			var q:=Geometry2D.get_closest_point_to_segment(p,a,b)
			var gap:=q.distance_squared_to(p)
			if gap<nearest:nearest=gap;on_road=q;heading=(b-a).normalized()
		car.global_position=on_road*20
		car.rotation=heading.angle()+PI*.5
		car.linear_velocity=Vector2.ZERO
		car.reset_physics_interpolation()
		cam.global_position=p*20
		cam.reset_physics_interpolation()
		cam.force_update_scroll()
		main.ground.stream_at(p*20)
		for f in 22:await process_frame
		await RenderingServer.frame_post_draw
		var shot:=root.get_texture().get_image()
		if shot.is_empty() or shot.save_png(folder.path_join(label+".png"))!=OK:quit(1);return
		print("CAPTURE ",label," ",shot.get_size()," chunks=",main.ground.chunks.size())
	for child in main.get_children():
		if child.get_script()==load("res://scripts/world/world_map_hud.gd"):
			child.large=true
			child.full_view.fit_region()
			for i in 10:await process_frame
			await RenderingServer.frame_post_draw
			var atlas:=root.get_texture().get_image()
			if atlas.is_empty() or atlas.save_png(folder.path_join("00_atlas.png"))!=OK:quit(1);return
			print("CAPTURE atlas ",atlas.get_size())
			child.full_view.focus_on(Vector2(810,930),child.full_view.fit_scale*2.1)
			for i in 10:await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(folder.path_join("10_atlas_detail.png"))
			child.large=false
	print("HAVEN REACH GRAPHICAL CAPTURE: PASS")
	quit()
