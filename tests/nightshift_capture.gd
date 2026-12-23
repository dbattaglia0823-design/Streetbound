extends SceneTree
## Fixed views of the production chunk renderer. Controlled moving vehicle poses. Use the separate live benchmark for timing.
func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var target := "user://streetbound-maps/breakwater-%d.stream.json" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target.get_base_dir()))
	if DirAccess.copy_absolute(ProjectSettings.globalize_path("res://.runtime/breakwater.json"), ProjectSettings.globalize_path(target)) != OK:
		push_error("Bake tests/fixtures/breakwater.world.json to .runtime/breakwater.json first")
		quit(1)
		return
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
	var sky:=CanvasModulate.new()
	sky.name="WorldDaylight"
	root.add_child(sky)
	var car:=preload("res://scenes/vehicle.tscn").instantiate() as VehicleController2D
	car.surface_provider=world
	car.z_index=20
	root.add_child(car)
	car.set_physics_process(false)
	world.vehicle=car
	var rain:=preload("res://scripts/visual/wet_road_effects.gd").new()
	rain.focus_vehicle=car
	rain.world=world
	world.add_child(rain)
	var police:=preload("res://scripts/world/traffic_car.gd").new()
	police.patrol_model=preload("res://scripts/world/traffic_car.gd").patrol_models()[0]
	police.z_index=20
	root.add_child(police)
	preload("res://scripts/visual/police_emergency_effects.gd").attach(police,police.patrol_model)
	# Position (m), zoom, hour, rain, speed in m/s, heading offset, surface.
	var views:={
		"day":[491,402,1.55,12,0,16,0,"ASPHALT"],
		"night":[491,402,1.55,23,0,16,0,"ASPHALT"],
		"storm":[491,402,1.55,16,1,23,0,"ASPHALT"],
		"wet":[491,402,2.6,22,.72,14,0,"ASPHALT"],
		"dirt":[476,465,1.85,17,0,18,.10,"DIRT"],
		"gravel":[524,465,1.85,17,0,18,-.14,"GRAVEL"],
		"drift":[499,401,2.3,18.8,0,16,-.45,"ASPHALT"],
		"burnout":[486,402,3.1,12,0,1,0,"ASPHALT"],
		"boost":[491,402,3.1,19.7,0,32,0,"ASPHALT"],
		"chase":[491,402,1.85,22,.42,27,0,"ASPHALT"],
		"speed":[496,402,1.05,7,0,55,0,"ASPHALT"],
		"block":[498,400,.64,20.5,.2,15,0,"ASPHALT"],
		"merge":[580,400,1,12,0,0,0,"ASPHALT"],
		"soil":[500,470,.66,12,0,0,0,"ASPHALT"]}
	for label in views:
		var v: Array=views[label]
		var center:=Vector2(v[0],v[1])*20.0
		camera.position=center
		camera.zoom=Vector2.ONE*float(v[2])
		camera.reset_physics_interpolation()
		world.set_rain_intensity(v[4])
		world.set_meta("sky_seconds",v[3]*3600.0)
		sky.color=preload("res://scripts/world/living_world_rules.gd").weather_tint(v[3]*3600.0,v[4])
		car.rotation=PI*.5+float(v[6])
		car.surface=v[7]
		car.longitudinal_speed=v[5]
		car.linear_velocity=Vector2(v[5],0)
		car.wheel_spin=.84 if label=="burnout" else 0.0
		car.nitrous_active=label=="boost"
		car.brake=.8 if label=="wet" else 0.0
		police.visible=label=="chase"
		police.rotation=PI*.5
		car.visible=label not in ["merge","soil"]
		# Reset historical rubber at each independent camera take.
		for line in world.tire_marks._trails.duplicate():world.tire_marks._remove_trail(line)
		car.get_node("DrivingDust").puffs.clear()
		for frame in 34:
			car.position=center-car.linear_velocity*20.0*float(33-frame)/30.0
			police.position=car.position+Vector2(-177,-41)
			if frame==0:
				car.reset_physics_interpolation()
				police.reset_physics_interpolation()
			world.stream_at(center)
			await process_frame
		await capture(label)
	for item in [world,camera,car,police,sky]:item.queue_free()
	await process_frame
	await process_frame
	# Select the same dense architectural block in the frozen published input.
	var selected:Dictionary=preload("res://scripts/world/world_publication.gd").current()
	if not selected.get("published",false):
		push_error("Nightshift requires the frozen published archive")
		quit(1)
		return
	var district:=MorrowCoast.new()
	district.archive_override_path=str(selected.archive)
	root.add_child(district)
	if not validate_world(district,selected):
		quit(1)
		return
	var counts:Dictionary={}
	var hotspot:=Vector2i.ZERO
	var peak:=0
	for prop in district.data.props:
		if str(prop.kind) not in ["building","office","hotel","shop","warehouse","showroom","workshop"]:continue
		var key:=Vector2i(floori(float(prop.p[0])/90.0),floori(float(prop.p[1])/90.0))
		counts[key]=int(counts.get(key,0))+1
		if int(counts[key])>peak:
			peak=int(counts[key])
			hotspot=key
	if peak<1:quit(1);return
	var survey:=Camera2D.new()
	survey.position=(Vector2(hotspot)+Vector2(.5,.5))*1800.0
	survey.zoom=Vector2.ONE*.37
	root.add_child(survey)
	survey.make_current()
	var dusk:=CanvasModulate.new()
	dusk.name="WorldDaylight"
	dusk.color=preload("res://scripts/world/living_world_rules.gd").weather_tint(20.5*3600.0,.18)
	root.add_child(dusk)
	for frame in 26:
		district.stream_at(survey.position)
		await process_frame
	print("DENSE BLOCK ",survey.position/20.0," buildings=",peak)
	await capture("dense")
	for item in [district,survey,dusk]:item.queue_free()
	await process_frame
	await process_frame
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene=game
	for frame in 30:await process_frame
	if not validate_world(game.ground,selected):
		quit(1)
		return
	await capture("city")
	game.pause_menu.pause_game()
	game.pause_menu._show_page("garage")
	for frame in 12:await process_frame
	await capture("garage")
	paused=false
	game.queue_free()
	await process_frame
	await process_frame
	print("NIGHTSHIFT PASS")
	quit()

func validate_world(world:Node,selected:Dictionary) -> bool:
	if not is_instance_valid(world) or not world.initialization_complete or not world.data.get("editor_published_world",false) or str(world.data.get("editor_world_id",""))!=str(selected.id) or str(world.archive_override_path)!=str(selected.archive):
		push_error("Nightshift loaded a different world from the frozen published input")
		return false
	var archive:Variant=JSON.parse_string(FileAccess.get_file_as_string(str(selected.archive)))
	if not archive is Dictionary or str(world.data.get("editor_source_sha256",""))!=str(archive.get("editor_source_sha256","")):
		push_error("Nightshift runtime source identity differs from frozen archive")
		return false
	print("NIGHTSHIFT PUBLISHED WORLD ",selected.id," sha=",FileAccess.get_sha256(str(selected.archive)))
	return true

func capture(label:String) -> void:
	await RenderingServer.frame_post_draw
	var shot:=root.get_texture().get_image()
	if shot==null or shot.save_png("res://.runtime/night_%s.png"%label)!=OK:
		quit(1)
		return
	shot.resize(800,500,Image.INTERPOLATE_LANCZOS)
	var preview:=Marshalls.raw_to_base64(shot.save_webp_to_buffer(true,.87))
	for start in range(0,preview.length(),4096):
		print("FRAME ",label," ",preview.substr(start,4096))
