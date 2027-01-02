extends SceneTree
## Full-scene smoke test: actual physics callbacks, input, UI, audio and camera.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(name: String, condition: bool) -> void:
	print("%s %s" % ["PASS" if condition else "FAIL", name])
	if not condition:
		failures.append(name)

func run() -> void:
	var main: Node = load("res://scenes/proving_ground.tscn").instantiate()
	root.add_child(main)
	var car: VehicleController2D = main.vehicle
	await physics_frame
	Input.action_press("throttle")
	for i in 240:
		await physics_frame
	Input.action_release("throttle")
	check("live_input_drives_vehicle", car.linear_velocity.length() > 10)
	var camera: Camera2D
	var hud: CanvasLayer
	var audio: Node
	for child in main.get_children():
		if child is Camera2D:
			camera = child
		elif child is CanvasLayer and child.get_script() == load("res://scripts/ui/driving_hud.gd"):
			hud = child
		elif child.get_script() == load("res://scripts/audio/vehicle_audio.gd"):
			audio = child
	check("audio_layers_playing", audio.engine.playing and audio.tires.playing)
	var ambient: Node=main.ambient_audio
	check("gameplay_has_eight_bounded_ambient_layers",not ambient.menu_mode and ambient.voices.size()==8 and ambient.idle==null and ambient.siren==null)
	main.ground.set_rain_intensity(.8)
	ambient._update_targets()
	check("ambient_rain_follows_weather",is_equal_approx(float(ambient.targets.rain),.168))
	check("rain_mixer_only_routes_rain_voice",ambient.voices.rain.bus==ambient.RAIN_BUS and ambient.voices.city.bus=="Master" and ambient.voices.wind.bus=="Master" and audio.engine.bus!=ambient.RAIN_BUS)
	main.ground.set_rain_intensity(0.0)
	ambient._update_targets()
	var previous_mute: bool=audio.muted
	audio.muted=true
	ambient._process(.016)
	check("ambient_respects_gameplay_mute",ambient.muted and ambient.voices.values().all(func(voice):return voice.volume_db<=-80.0))
	audio.muted=previous_mute
	ambient._process(.016)
	Input.action_press("camera")
	await physics_frame
	await physics_frame
	Input.action_release("camera")
	check("camera_toggle", camera.follow_heading)
	car.transmission.automatic = false
	car.transmission.shift_timer = 0.0
	var old_gear := car.transmission.gear
	car.transmission.shift(1, car.config)
	check("manual_shift", car.transmission.gear == old_gear + 1)
	var event := InputEventKey.new()
	event.physical_keycode = KEY_F1
	event.keycode = KEY_F1
	event.pressed = true
	root.push_input(event)
	await process_frame
	await process_frame
	var panel_count := 0
	for child in hud.get_children():
		if child is PanelContainer:
			panel_count += 1
	check("f1_key_does_not_open_tuning_menu",
		panel_count == 0 and is_instance_valid(hud.dashboard) and not InputMap.has_action("tuning"))
	var controls: Node = root.get_node("Controls")
	# Tests use isolated user data; start and finish with the documented throttle key.
	controls.bind_key("throttle", KEY_W)
	var previous := InputMap.action_get_events("throttle")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_B
	controls.bind_event("throttle", pad)
	check("controller_rebind", InputMap.action_has_event("throttle", pad))
	controls.bind_key("throttle", KEY_UP)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_UP
	check("keyboard_rebind", InputMap.action_has_event("throttle", key))
	var saved := ConfigFile.new()
	check("bindings_persist", saved.load("user://controls.cfg") == OK and saved.has_section_key("bindings", "throttle"))
	InputMap.action_erase_events("throttle")
	for binding in previous:
		InputMap.action_add_event("throttle", binding)
	# Save restored bindings so the test does not change the user's defaults.
	for binding in previous:
		if binding is InputEventKey:
			controls.bind_key("throttle", binding.physical_keycode)
	car.linear_velocity = Vector2.UP * 20
	car.handbrake = 1
	for i in 2600:
		# Exceed the 30-path budget, so this actually exercises old-line
		# eviction rather than simply checking a short simulated skid.
		# Simulate the real rear contact moving; stationary contact produces
		# no visible mark and must not use an artificial quad stamp.
		car.global_position += Vector2(0,-8)
		main.ground._physics_process(0.05)
	var marks: TireMarks2D = main.ground.tire_marks
	check("mark_pool_bounded",marks.point_count() <= marks.CAPACITY and
		marks.trail_count() <= marks.MAX_TRAILS and marks.point_count() > 250)
	check("mark_pool_recycles_complete_connected_trails",
		marks.count > marks.MAX_TRAILS and marks.trail_count() <= marks.MAX_TRAILS)
	car.reset_vehicle()
	check("live_reset", car.linear_velocity == Vector2.ZERO and car.global_position == Vector2(0, 500))
	print("RUNTIME TESTS: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
