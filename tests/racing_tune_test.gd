extends "res://tests/driving_test.gd"
## Compare the stock racing tune to the previous setup at the same speed/input.
func run() -> void:
	# Local device curves do not change the normalized external AI command.
	var analog_small:=VehicleController2D.local_steering_intent(.25,0.0,42.0,1.0/120.0,true,false)
	var analog_half:=VehicleController2D.local_steering_intent(.5,0.0,42.0,1.0/120.0,true,false)
	check("analog_has_progressive_center",analog_small>0.0 and analog_small<.25 and analog_half>analog_small and analog_half<.5,[analog_small,analog_half])
	check("analog_full_lock_preserved",VehicleController2D.local_steering_intent(-1.0,0.0,42.0,1.0/120.0,true,false)==-1.0,1.0)
	var digital:=VehicleController2D.local_steering_intent(1.0,0.0,42.0,1.0/120.0,false,false)
	var reverse:=VehicleController2D.local_steering_intent(-1.0,1.0,42.0,1.0/120.0,false,false)
	check("digital_ramp_and_reversal",digital>0.0 and digital<.15 and reverse>.85 and reverse<1.0,[digital,reverse])
	for i in 20:digital=VehicleController2D.local_steering_intent(1.0,digital,42.0,1.0/120.0,false,false)
	check("digital_reaches_full_lock",digital==1.0,digital)
	check("release_and_drift_inputs_are_immediate",VehicleController2D.local_steering_intent(0.0,1.0,42.0,.01,false,false)==0.0 and VehicleController2D.local_steering_intent(-1.0,1.0,42.0,.01,false,true)==-1.0,0.0)
	var caps:=Vector3(VehicleController2D.progressive_yaw_fraction(.25,42.0,1.0),VehicleController2D.progressive_yaw_fraction(.5,42.0,1.0),VehicleController2D.progressive_yaw_fraction(1.0,42.0,1.0))
	check("progressive_highway_yaw_budget",caps.x>0.0 and caps.x<caps.y and caps.y<.8 and caps.z==1.0,caps)
	check("no_added_yaw_cap_while_sliding_or_parking",VehicleController2D.progressive_yaw_fraction(.5,42.0,0.0)==1.0 and VehicleController2D.progressive_yaw_fraction(.5,3.0,1.0)==1.0,1.0)
	# Candidate-specific checks belong here, not in the shared harness used
	# to compare handbrake behavior against an older controller from main.
	var highway_cases := Vector4(
		VehicleController2D.highway_turn_bonus(45.0,1.0,1.0,1.0,false),
		VehicleController2D.highway_turn_bonus(10.0,1.0,1.0,1.0,false),
		VehicleController2D.highway_turn_bonus(45.0,1.0,1.0,0.0,false),
		VehicleController2D.highway_turn_bonus(45.0,1.0,1.0,1.0,true))
	check("highway_bonus_only_on_settled_paved_tires",
		highway_cases.is_equal_approx(Vector4(1.0,0.0,0.0,0.0)),highway_cases)
	check("highway_bonus_preserves_disabled_assist",
		VehicleController2D.highway_turn_bonus(45.0,1.0,0.0,1.0,false)==0.0,0.0)
	car = Vehicle.instantiate()
	root.add_child(car)
	car.set_physics_process(false)
	await physics_frame
	var racing := car.config.duplicate(true) as VehicleConfig
	var previous_results: Dictionary = {}
	for setup in ["previous", "racing"]:
		car.config = racing.duplicate(true)
		if setup == "previous":
			car.config.arcade_steering_assist = 0.0
			car.config.tire_grip = 1.15
			car.config.cornering_stiffness = 68000
			car.config.rear_cornering_stiffness_ratio = 1.0
			car.config.rear_grip_balance = 1.12
			car.config.yaw_damping = 1.2
			car.config.countersteer_assist = 0.45
			car.config.high_speed_steer_degrees = 9
			car.config.max_steer_degrees = 32
		for speed in [20.0, 30.0, 42.0]:
			for steer in [0.5, 1.0]:
				fresh(speed)
				var max_slip := 0.0
				for i in 360:
					await physics_frame
					car.step_vehicle(1.0 / 120, Vector4(1.0, 0, steer, 0))
					max_slip = maxf(max_slip, absf(car.slip_angle))
				var radius := car.linear_velocity.length() / maxf(absf(car.yaw_rate), 0.001)
				print("%s %.0f m/s steer %.1f: peak slip %.2f deg | radius %.1f m | speed %.1f" % [setup, speed, steer, rad_to_deg(max_slip), radius, car.linear_velocity.length()])
				var key := "%s_%s" % [speed, steer]
				if setup == "previous":
					previous_results[key] = Vector2(max_slip, radius)
				else:
					var old: Vector2 = previous_results[key]
					check("racing_grip_" + key, max_slip < deg_to_rad(7) and max_slip < old.x * 0.95, rad_to_deg(max_slip))
					# A spinning car can report a small radius; only compare turns
					# that the old setup could complete without a large slide.
					if old.x < deg_to_rad(10):
						check("tighter_turn_" + key, radius < old.y * 0.9, [old.y, radius])
	# Measure actual heading response, not just the mathematical cap.
	car.config=racing.duplicate(true)
	for speed in [20.0,35.0,42.0]:
		var response: Array[float]=[]
		for intent in [.25,.5,1.0]:
			fresh(speed)
			for i in 72:
				await physics_frame
				car.step_vehicle(1.0/120.0,Vector4(.3,0,intent,0))
			response.append(absf(car.rotation))
		check("progressive_turn_response_"+str(speed),response[0]>0.0 and response[1]>response[0]*1.05 and response[2]>response[1]*1.05,response)
	# Fast alternating inputs should not produce an unintended drift or spin.
	car.config = racing.duplicate(true)
	fresh(35)
	var slalom_peak := 0.0
	for side in [1.0, -1.0, 1.0, -1.0]:
		for i in 90:
			await physics_frame
			car.step_vehicle(1.0 / 120, Vector4(0.75, 0, side, 0))
			slalom_peak = maxf(slalom_peak, absf(car.slip_angle))
	check("racing_direction_changes", slalom_peak < deg_to_rad(9), rad_to_deg(slalom_peak))
	# Check that lifting or using partial throttle doesn't destabilize the rear.
	for pedal in [0.0, 0.4]:
		fresh(35)
		var corner_slip := 0.0
		for i in 360:
			await physics_frame
			car.step_vehicle(1.0 / 120, Vector4(pedal, 0, 1, 0))
			corner_slip = maxf(corner_slip, absf(car.slip_angle))
		check("racing_lift_corner_" + str(pedal), corner_slip < deg_to_rad(9) and car.linear_velocity.length() > 15, rad_to_deg(corner_slip))
	fresh(35)
	var brake_slip := 0.0
	var peak_brake_snapshot := {}
	for i in 240:
		await physics_frame
		car.step_vehicle(1.0 / 120, Vector4(0, 0.4, 0.8, 0))
		if absf(car.slip_angle) > brake_slip:
			brake_slip = absf(car.slip_angle)
			peak_brake_snapshot = {"time_s": i / 120.0,
				"speed_mps": car.linear_velocity.length(),
				"front_load_n": car.front_axle_load_n,
				"rear_load_n": car.rear_axle_load_n,
				"front_grip": car.front_cornering_grip_fraction,
				"rear_grip": car.rear_cornering_grip_fraction,
				"yaw_rate": car.yaw_rate}
	check("racing_braking_corner", brake_slip < deg_to_rad(9),
		[rad_to_deg(brake_slip), peak_brake_snapshot])
	print("RACING TUNE TESTS: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
