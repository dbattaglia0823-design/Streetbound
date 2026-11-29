extends SceneTree
## Basic checks of camera, speed-line, body, smoke and reset feedback.
var failures: Array[String] = []

func check(label: String, condition: bool, detail: Variant) -> void:
	print("%s %s: %s" % ["PASS" if condition else "FAIL", label, detail])
	if not condition:
		failures.append(label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var main: Node = load("res://scenes/proving_ground.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var car: VehicleController2D = main.vehicle
	var camera: Camera2D
	for node in main.get_children():
		if node is Camera2D:
			camera = node
	var overlay = main.get_node("SpeedFXLayer/SpeedOverlay")
	var dust = car.get_node("DrivingDust")
	var body = car.get_node("Art")
	check("vfx_nodes_present", camera != null and overlay != null and dust != null and body != null, main.get_child_count())
	check("streak_pool_fixed", overlay.streaks.size() == 64, overlay.streaks.size())
	check("speed_lines_are_quiet_when_parked",
		overlay.speed_intensity(0.0) == 0.0 and
		overlay.speed_intensity(8.0) < 0.01, overlay.intensity)
	check("speed_lines_are_noticeable_at_racing_speed",
		overlay.speed_intensity(48.0) > 0.95,
		overlay.speed_intensity(48.0))
	check("speed_streaks_stay_away_from_center",
		overlay.edge_strength(Vector2(600, 350), Vector2(1200, 700)) < 0.01 and
		overlay.edge_strength(Vector2(10, 350), Vector2(1200, 700)) > 0.85,
		overlay.edge_strength(Vector2(10, 350), Vector2(1200, 700)))
	check("no_streaks_at_rest", overlay.intensity == 0.0, overlay.intensity)
	# Drive these visual systems deterministically rather than racing their
	# internal frame loops during the scripted telemetry tests.
	car.set_physics_process(false)
	overlay.set_process(false)
	dust.set_process(false)
	body.set_process(false)
	camera.set_physics_process(false)
	var starting_zoom := camera.zoom.x
	car.linear_velocity = Vector2.UP * 45.0
	car.longitudinal_speed = 45.0
	car.throttle = 1.0
	for i in 5:
		overlay._process(0.05)
	camera._physics_process(0.25)
	check("speed_fx_responds_to_velocity", overlay.intensity > 0.35, overlay.intensity)
	check("speed_fx_reacts_to_acceleration",
		overlay.acceleration_pulse > 0.02, overlay.acceleration_pulse)
	check("camera_widens_with_speed", camera.zoom.x < starting_zoom, [starting_zoom, camera.zoom.x])
	car.slip_angle = 0.5
	car.wheel_spin = 0.5
	dust._process(0.05)
	check("skidding_creates_smoke", dust.puffs.size() > 0 and dust.puffs.size() <= dust.MAX_PUFFS, dust.puffs.size())
	check("smoke_emission_tracks_wheelspin_even_before_road_speed",
		dust.tire_smoke_strength(1.5, 0.0, 0.65, 0.0, "ASPHALT") > 0.35,
		dust.tire_smoke_strength(1.5, 0.0, 0.65, 0.0, "ASPHALT"))
	var rig: Node2D = car.get_node("Art/Wheels")
	var rear_left_contact: Vector2 = car.global_position + \
		rig.wheel_anchor(2).rotated(car.rotation)
	check("smoke_uses_rear_tire_hubs_not_fixed_anchors",
		dust._rear_wheel_contacts()[0].distance_to(rear_left_contact) < 0.01,
		dust._rear_wheel_contacts()[0])
	var rear_right_contact: Vector2 = car.global_position + \
		rig.wheel_anchor(3).rotated(car.rotation)
	var smoke_at_tire := false
	for puff in dust.puffs:
		var p: Vector2 = puff.point
		if minf(p.distance_to(rear_left_contact),
				p.distance_to(rear_right_contact)) <= 12.0:
			smoke_at_tire = true
			break
	check("smoke_really_spawns_from_rear_contacts", smoke_at_tire,
		dust.puffs.size())
	for i in 70:
		dust._process(0.05)
	check("smoke_pool_bounded", dust.puffs.size() <= dust.MAX_PUFFS, dust.puffs.size())
	car.impacted.emit(15.0)
	check("impact_kicks_camera", camera.impact_strength > 0.0, camera.impact_strength)
	car.reset_vehicle()
	for i in 90:
		overlay._process(0.05)
		camera._physics_process(0.05)
		dust._process(0.05)
	check("speed_fx_fades_at_rest", overlay.intensity < 0.01, overlay.intensity)
	check("smoke_clears_when_stationary", dust.puffs.is_empty(), dust.puffs.size())
	check("camera_shake_resolves", camera.impact_strength < 0.01, camera.impact_strength)
	check("no_tire_squeal_without_actual_slip", car.tire_slip_feedback(30.0, 0.0, 0.0, 0.0, false) == 0.0, 0)
	check("moving_slip_and_burnout_audible", car.tire_slip_feedback(30.0, 0.5, 0.0, 0.0, false) > 0.8 and car.tire_slip_feedback(0.0, 0.0, 0.9, 0.0, false) > 0.8, 0)
	check("airborne_tire_squeal_disabled", car.tire_slip_feedback(30.0, 0.5, 0.9, 1.0, true) == 0.0, 0)
	var combo = preload("res://scripts/ui/driving_hud.gd").DriftCombo.new()
	for i in 60:
		combo.step(1.0 / 60.0, 25.0, deg_to_rad(35.0), 20.0, true)
	check("sustained_drift_accumulates_score", combo.points > 40.0 and combo.multiplier == 1, combo.points)
	for i in 18:
		combo.step(1.0 / 60.0, 25.0, deg_to_rad(-35.0), 20.0, true)
	check("sustained_transition_increases_multiplier", combo.multiplier == 2, combo.multiplier)
	for i in 45:
		combo.step(1.0 / 60.0, 25.0, 0.0, 25.0, true)
	check("clean_recovery_banks_combo", combo.last_score > 0 and combo.points == 0.0 and combo.display_time > 0.0, combo.last_score)
	combo.step(0.1, 30.0, deg_to_rad(45.0), 20.0, false)
	check("loose_surface_cancels_combo", combo.last_score == 0 and combo.points == 0.0, combo.last_score)
	combo.step(0.1, 30.0, deg_to_rad(80.0), 5.0, true)
	check("spinout_not_rewarded", combo.points == 0.0, combo.points)
	print("SPEED FEEDBACK TESTS: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
