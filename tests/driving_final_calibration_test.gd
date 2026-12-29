extends "res://tests/driving_test.gd"
## Deterministic real-controller calibration at 120 Hz. Wall-clock frame
## performance is measured separately by game_performance_benchmark.gd.
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts = preload("res://scripts/vehicle/upgrade_parts.gd")
const MODELS := ["acura-integra", "acura-tlx", "ford-mustang", "mazda-mx-5-miata", "mclaren-570s", "bugatti-chiron", "cadillac-escalade", "ford-f150"]
const STYLES := ["arcade"]
# Independent factory gravel calibration for the eight reference models.
const STOCK_GRAVEL := {"acura-integra": .99, "acura-tlx": .99, "ford-mustang": .95,
	"mazda-mx-5-miata": .95, "mclaren-570s": .95, "bugatti-chiron": .89,
	"cadillac-escalade": 1.02, "ford-f150": 1.19}
const DT := 1.0 / 120.0
var samples: Array[Dictionary] = []

class CalibrationSurface extends Node:
	var kind := "ASPHALT"
	var grip := 1.0
	var rain := 0.0

	func surface_at(_point: Vector2) -> Dictionary:
		return {"name": kind, "grip": grip}

	func get_rain_intensity() -> float:
		return rain

var road := CalibrationSurface.new()


func setup_trace(cfg: VehicleConfig, _style: String, speed: float, kind: String, grip: float, rain: float) -> void:
	car.config = cfg
	fresh(speed)
	road.kind = kind
	road.grip = grip
	road.rain = rain
	car.surface_provider = road


func trace(id: String, style: String, scenario: String, surface_name: String, commands: Array[Vector4], initial_speed: float) -> Dictionary:
	var origin := car.global_position
	var yaw_step := 0.0
	var max_slip := 0.0
	var max_yaw := 0.0
	var finite := true
	var false_reverse := false
	var assist_frames := 0
	for controls in commands:
		var prior_yaw := car.yaw_rate
		car.step_vehicle(DT, controls)
		finite = finite and car.linear_velocity.is_finite() and car.global_position.is_finite() and is_finite(car.yaw_rate) and is_finite(car.slip_angle)
		yaw_step = maxf(yaw_step, absf(car.yaw_rate - prior_yaw))
		max_yaw = maxf(max_yaw, absf(car.yaw_rate))
		max_slip = maxf(max_slip, absf(car.slip_angle))
		false_reverse = false_reverse or (car.reversing and initial_speed > 8.0 and car.linear_velocity.length() > 2.0 and controls.x > 0.1)
		if car.arcade_drift_phase == VehicleController2D.DriftPhase.SUSTAIN:
			assist_frames += 1
	var result := {"model": id, "profile": car.config.handling_profile, "style": style, "scenario": scenario, "surface": surface_name,
		"initial_speed_mps": initial_speed, "exit_speed_mps": car.linear_velocity.length(),
		"travel_m": car.global_position.distance_to(origin) / car.PIXELS_PER_METER,
		"heading_deg": rad_to_deg(car.rotation), "lateral_mps": car.linear_velocity.x,
		"peak_slip_deg": rad_to_deg(max_slip), "exit_slip_deg": rad_to_deg(absf(car.slip_angle)),
		"peak_yaw_rad_s": max_yaw, "peak_yaw_step": yaw_step, "assist_frames": assist_frames,
		"surface_grip": car.surface_grip}
	samples.append(result)
	var key := "%s/%s/%s/%s" % [id, style, surface_name, scenario]
	check(key + "/bounded_dynamics", finite and max_yaw <= 3.001 and not false_reverse, result)
	if surface_name == "grass" or surface_name == "gravel":
		check(key + "/no_tap_drift_assist", assist_frames == 0, assist_frames)
	return result


func held(command_value: Vector4, count: int) -> Array[Vector4]:
	var commands: Array[Vector4] = []
	commands.resize(count)
	commands.fill(command_value)
	return commands


func run() -> void:
	car = Vehicle.instantiate()
	root.add_child(car)
	root.add_child(road)
	car.set_physics_process(false)
	await physics_frame
	check("physics_frequency_120_hz", Engine.physics_ticks_per_second == 120, Engine.physics_ticks_per_second)
	# Recreate the reverse bug with repeated transverse motion. Even with
	# almost no forward component, brake cannot select reverse at 15 m/s.
	for style in STYLES:
		var reference: VehicleConfig = Catalog.make_configuration(Catalog.find_by_id("mclaren-570s"))
		setup_trace(reference, style, 0.0, "ASPHALT", 1.0, 0.0)
		var engaged := false
		for tick in 30:
			car.linear_velocity = Vector2.RIGHT.rotated(car.rotation) * 15.0
			car.step_vehicle(DT, Vector4(0, 1, 0, 0))
			engaged = engaged or car.reversing
		check(style + "/sideways_braking_does_not_arm_reverse", not engaged and is_zero_approx(car.reverse_hold), car.reverse_hold)
		setup_trace(reference, style, 0.0, "ASPHALT", 1.0, 0.0)
		for tick in 120:
			car.step_vehicle(DT, Vector4(0, 1, 0, 0))
		check(style + "/intentional_reverse_still_works", car.reversing and car.longitudinal_speed < -0.5, car.longitudinal_speed)

	# Eight distinct stock profiles, one arcade model, four conditions.
	# Evaluate actual travel, not merely steering animation or catalog stats.
	for id in MODELS:
		var entry: Dictionary = Catalog.find_by_id(id)
		check(id + "/exists", not entry.is_empty(), id)
		if entry.is_empty():
			continue
		var cfg: VehicleConfig = Catalog.make_configuration(entry)
		for style in STYLES:
			for surface_case in [["dry", "ASPHALT", 1.0, 0.0], ["wet", "ASPHALT", 1.0, 1.0], ["gravel", "GRAVEL", 0.55, 0.0], ["grass", "GRASS", 0.38, 0.0]]:
				var label := str(surface_case[0])
				var kind := str(surface_case[1])
				var grip := float(surface_case[2])
				var rain := float(surface_case[3])
				setup_trace(cfg, style, 22.0, kind, grip, rain)
				var turn := trace(id, style, "brake_corner", label, held(Vector4(0, 0.55, 0.8, 0), 72), 22.0)
				check(id + "/" + style + "/" + label + "/braking_reduces_speed", float(turn.exit_speed_mps) < 22.0, turn.exit_speed_mps)
				if style == "arcade" and label == "dry":
					check(id + "/arcade/brake_turn_real_path", float(turn.heading_deg) > 0.5 and float(turn.lateral_mps) > 0.05, turn)
				var expected_grip := grip * (0.82 if label == "wet" else 1.0)
				if kind == "GRAVEL":
					expected_grip = minf(1.0, grip * float(STOCK_GRAVEL[id]))
				check(id + "/" + style + "/" + label + "/surface_contact", is_equal_approx(float(turn.surface_grip), expected_grip), turn.surface_grip)
				setup_trace(cfg, style, 23.0, kind, grip, rain)
				var commands := held(Vector4(0.35, 0, 0.85, 1), 30)
				commands.append_array(held(Vector4(0.44, 0, 0.58, 0), 90))
				commands.append_array(held(Vector4(0.3, 0, -0.55, 0), 30))
				commands.append_array(held(Vector4(0.25, 0, 0, 0), 90))
				trace(id, style, "tap_hold_countersteer_exit", label, commands, 23.0)
			# No moving or rotating a parked car with the wheel and handbrake.
			setup_trace(cfg, style, 0.0, "ASPHALT", 1.0, 0.0)
			var parked := trace(id, style, "parked_triple_pedal", "dry", held(Vector4(1, 1, 1, 1), 72), 0.0)
			check(id + "/" + style + "/parked_no_creep", float(parked.travel_m) < 0.02 and absf(float(parked.heading_deg)) < 0.1 and not car.reversing, parked)
		# Actual input reversal must cancel the old drift yaw and recovery aid.
		setup_trace(cfg, "arcade", 23.0, "ASPHALT", 1.0, 0.0)
		for command_value in held(Vector4(0.35, 0, 0.85, 1), 30):
			car.step_vehicle(DT, command_value)
		for command_value in held(Vector4(0.44, 0, 0.58, 0), 30):
			car.step_vehicle(DT, command_value)
		car.step_vehicle(DT,Vector4(0.30,0,-0.85,0))
		check(id+"/manual_countersteer_clears_target_and_contact",car.arcade_drift_weight==0.0 and car.drift_exit_contact==0.0 and car.config==cfg,car.arcade_drift_phase)

	# Preserve grip/drift upgrade identity at the highest existing tiers.
	for id in ["acura-integra", "mclaren-570s", "cadillac-escalade"]:
		var entry: Dictionary = Catalog.find_by_id(id)
		for build in ["grip", "drift"]:
			var tuned: VehicleConfig = Catalog.make_configuration(entry)
			Parts.apply_to_config(tuned, [Parts.get_part("suspension-" + build + "-legendary"), Parts.get_part("tires-" + build + "-legendary")])
			setup_trace(tuned, "arcade", 42.0, "ASPHALT", 1.0, 0.0)
			var slalom := held(Vector4(0.35, 0, 0.5, 0), 60)
			slalom.append_array(held(Vector4(0.35, 0, -0.5, 0), 60))
			slalom.append_array(held(Vector4(0.35, 0, 0, 0), 60))
			trace(id, "arcade", build + "_highway_slalom", "dry", slalom, 42.0)
	print("FINAL CALIBRATION REPORT ", JSON.stringify({"format": "streetbound.driving-calibration.v1", "physics_hz": Engine.physics_ticks_per_second, "samples": samples, "failures": failures}))
	print("FINAL DRIVING CALIBRATION: ", "PASS" if failures.is_empty() else "FAIL " + str(failures))
	quit(0 if failures.is_empty() else 1)
