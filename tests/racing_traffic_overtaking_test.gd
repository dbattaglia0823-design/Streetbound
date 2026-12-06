extends SceneTree
## Traffic remains physical during city races. A fast AI plans an actual paved
## lane change around slow civilians; oncoming cars or blocked gaps force a safe
## speed cap instead of collision, teleporting or rubber-band boosts.
const VehicleScene = preload("res://scenes/vehicle.tscn")
const Navigation = preload("res://scripts/world/race_navigation.gd")
const Planner = preload("res://scripts/world/race_traffic_overtaking.gd")
const Driver = preload("res://scripts/world/race_ai_driver.gd")
const PPM := 20.0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")


class TestPavement:
	extends Node2D
	var half_width_m := 4.5
	func surface_at(point_px: Vector2) -> Dictionary:
		return {"name":"ASPHALT", "grip":1.0} if \
			absf(point_px.x / 20.0) <= half_width_m else {"name":"GRASS", "grip":0.6}


class TestTrafficFlow:
	extends Node
	var agents: Array[Dictionary] = []


class TrafficBody:
	extends CharacterBody2D
	var width_px := 42.0
	var recovering := false


func check(label: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL",label])
	if not passed:
		failures.append(label)


func _add_traffic(flow: TestTrafficFlow, location_m: Vector2,
		velocity_mps: float, id: int) -> TrafficBody:
	var body := TrafficBody.new()
	flow.add_child(body)
	body.global_position = location_m * 20.0
	body.rotation = PI if velocity_mps >= 0.0 else 0.0
	flow.agents.append({"uid":id,"node":body,
		"speed":absf(velocity_mps) * 20.0})
	return body


func _run() -> void:
	var road := TestPavement.new()
	root.add_child(road)
	var flow := TestTrafficFlow.new()
	root.add_child(flow)
	var car := VehicleScene.instantiate() as VehicleController2D
	car.external_input = true
	car.surface_provider = road
	root.add_child(car)
	car.set_physics_process(false)
	car.global_position = Vector2(2.25, 50.0) * 20.0
	car.rotation = PI
	car.linear_velocity = Vector2(0, 31.0)
	car.surface_grip = 1.0
	var nav := Navigation.new()
	nav.call("setup", PackedVector2Array([
		Vector2(2.25,0.0), Vector2(2.25,800.0)]), false)
	var planner := Planner.new()
	planner.setup(car,road,flow,nav)
	var slow := _add_traffic(flow,Vector2(2.25,119.0),10.0,51)
	# A free destination lane is not proof that the transition corridor is
	# free. The rival must not cross through a car while changing lanes.
	var crossing: Array[Dictionary] = [
		{"ahead_m":28.0,"lateral_m":0.0,"width_m":2.1,
			"lateral_speed_mps":0.0}
	]
	check("race_AI_checks_entire_lane_change_not_just_target_lane",
		not planner._entry_clear(2.25,-4.5,crossing,31.0))
	var moving_into_path: Array[Dictionary] = [
		{"ahead_m":28.0,"lateral_m":-6.0,"width_m":2.1,
			"lateral_speed_mps":5.5}
	]
	check("race_AI_predicts_other_cars_moving_sideways_into_path",
		not planner._entry_clear(2.25,-4.5,moving_into_path,31.0))
	check("race_AI_keeps_full_speed_when_transition_is_truly_clear",
		planner._entry_clear(2.25,-4.5,[],31.0))
	# A vehicle closing rapidly from behind must block a lane change, even
	# when there is currently no vehicle alongside the racing AI.
	var fast_rear: Array[Dictionary] = [
		{"ahead_m":-35.0,"lateral_m":-4.5,"width_m":2.1,
			"speed_mps":53.0,"lateral_speed_mps":0.0}
	]
	check("race_AI_blocks_overtake_into_fast_rear_vehicle",
		not planner._lane_clear(-4.5,fast_rear,31.0,140.0))
	check("race_AI_does_not_block_an_unoccupied_adjacent_lane",
		planner._lane_clear(4.5,fast_rear,31.0,140.0))
	var slow_rear: Array[Dictionary] = [
		{"ahead_m":-40.0,"lateral_m":-4.5,"width_m":2.1,
			"speed_mps":18.0,"lateral_speed_mps":0.0}
	]
	check("slow_rear_car_with_clear_gap_does_not_prohibit_pass",
		planner._lane_clear(-4.5,slow_rear,31.0,140.0))
	var near_rear: Array[Dictionary] = [
		{"ahead_m":-8.0,"lateral_m":-4.5,"width_m":2.1,
			"speed_mps":18.0,"lateral_speed_mps":0.0}
	]
	check("lane_change_requires_minimum_rear_clearance",
		not planner._lane_clear(-4.5,near_rear,31.0,140.0))
	check("fast_rear_racer_is_included_in_obstacle_horizon",
		not planner._obstacle(Vector2(2.25,80.0), Vector2(0,53.0),
			2.1,991,150.0,180.0).is_empty())
	var first: Dictionary = planner.plan(0.15,50.0,31.0)
	check("overtakes_slow_civilian_instead_of_braking_to_traffic_speed",
		first.mode == "passing" and float(first.speed_cap_mps) == INF)
	check("chooses_full_clear_lane_on_real_pavement",
		absf(absf(float(first.offset_m)) - 4.5) < 0.01)
	check("does_not_teleport_or_change_physical_car_while_planning",
		car.global_position.distance_to(Vector2(2.25,50.0)*20.0) < 0.01 and
		car.linear_velocity == Vector2(0.0,31.0))
	var steering_driver := Driver.new()
	root.add_child(steering_driver)
	steering_driver.set_physics_process(false)
	steering_driver.call("setup_navigation",car,nav)
	steering_driver.call("enable_race_traffic",road,flow)
	steering_driver.set("reaction_seconds", 0.0)
	steering_driver.call("launch")
	steering_driver._physics_process(0.2)
	check("passing_steers_via_real_vehicle_commands",
		absf(car.command.z) > 0.01 and car.command.x > 0.0 and
		car.command.x <= 1.0 and car.command.y == 0.0)
	var source_torque := car.config.engine_torque_nm
	var source_grip := car.config.tire_grip
	check("racing_overtake_cannot_augment_engine_or_grip",
		is_equal_approx(car.config.engine_torque_nm,source_torque) and
		is_equal_approx(car.config.tire_grip,source_grip))
	var oncoming := _add_traffic(flow,Vector2(-2.25,135.0),-21.0,52)
	var blocked: Dictionary = planner.plan(0.15,50.0,31.0)
	check("oncoming_traffic_blocks_opposing_lane_pass",
		blocked.mode == "following" and
		is_finite(float(blocked.speed_cap_mps)))
	check("planner_does_not_squeeze_between_unsafe_car_gaps",
		absf(float(blocked.offset_m)) < 0.1)
	flow.agents.remove_at(1)
	oncoming.queue_free()
	var open: Dictionary = planner.plan(0.15,50.0,31.0)
	check("immediately_resumes_overtake_when_gap_reopens",
		open.mode == "passing" and absf(float(open.offset_m)) > 3.0)
	# Both cars can be passed only if real body clearance exists.
	road.half_width_m = 2.7
	var narrow: Dictionary = planner.plan(0.15,50.0,31.0)
	check("no_pass_when_car_cannot_fit_within_pavement",
		narrow.mode == "following" and is_finite(float(narrow.speed_cap_mps)))
	# At 69m there is room to keep race speed while still planning a safe
	# braking approach. Bring the civilian nearer to verify actual braking.
	slow.global_position = Vector2(2.25,70.0) * 20.0
	var imminent: Dictionary = planner.plan(0.15,50.0,31.0)
	check("blocked_close_car_requires_physics_based_braking",
		imminent.mode == "following" and
		float(imminent.speed_cap_mps) < 31.0)
	slow.global_position = Vector2(2.25,119.0) * 20.0
	road.half_width_m = 4.5
	var resumed: Dictionary = planner.plan(0.15,50.0,31.0)
	check("paved_lane_reopens_after_narrow_section",
		resumed.mode == "passing")
	slow.global_position = Vector2(2.25,10.0) * 20.0
	var completed: Dictionary = planner.plan(0.15,50.0,31.0)
	check("return_to_racing_line_after_pass",
		completed.mode == "clear" and absf(float(completed.offset_m)) < 0.1)
	check("completed_pass_is_recorded_without_physics_cheat",
		planner.passed_count > 0 and
		car.config.engine_torque_nm == source_torque and car.config.tire_grip == source_grip)
	# Authored grid races keep a physical starting lane and can pass from
	# either side of the guide. The legacy street tests above are unchanged.
	road.half_width_m=8.0
	flow.agents.clear()
	car.global_position=Vector2(-2.25,50.0)*PPM
	car.rotation=PI
	car.linear_velocity=Vector2.ZERO
	steering_driver.setup_navigation(car,nav)
	steering_driver.enable_race_traffic(road,flow,true)
	steering_driver.reaction_seconds=0.0
	steering_driver.launch()
	steering_driver._physics_process(.016)
	check("grid_launch_preserves_off_line_starting_heading",
		steering_driver.traffic_mode=="grid_launch" and absf(car.command.z)<.02 and car.command.x>0.0)
	var flexible:=Planner.new()
	flexible.setup(car,road,flow,nav)
	flexible.flexible_course=true
	var grid_offset:=flexible._physical_offset(50.0)
	flexible.launch_hold=true
	var start_plan: Dictionary=flexible.plan(.15,50.0,0.0)
	check("grid_start_uses_actual_lateral_position_not_guide",
		start_plan.mode=="grid_launch" and is_equal_approx(float(start_plan.offset_m),grid_offset))
	flexible.launch_hold=false
	car.linear_velocity=Vector2(0,22.0)
	var rival := VehicleScene.instantiate() as VehicleController2D
	root.add_child(rival)
	rival.set_physics_process(false)
	rival.global_position=Vector2(-2.25,100.0)*PPM
	rival.linear_velocity=Vector2(0,12.0)
	rival.add_to_group("race_participant")
	var rival_pass: Dictionary=flexible.plan(.15,50.0,22.0)
	check("authored_rival_can_pass_another_racer_from_off_line",
		rival_pass.mode=="passing" and absf(float(rival_pass.offset_m)-grid_offset)>=2.5)
	check("authored_pass_target_stays_on_real_pavement",
		flexible._race_corridor(50.0,grid_offset,float(rival_pass.offset_m),22.0))
	rival.remove_from_group("race_participant")
	rival.queue_free()
	steering_driver.stop()
	# Integrate with the real Morrow world, not just a synthetic planner.
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var street: Node = main.street_race
	var civilian: Node = main.ground.get_node("AmbientTraffic")
	var player: VehicleController2D = main.vehicle
	player.set_physics_process(false)
	street.set_physics_process(false)
	var police: Node = main.police_pursuit
	police.set_physics_process(false)
	main.vehicle_ownership.persist_enabled=false
	main.vehicle_damage_service.persist_enabled=false
	main.vehicle_damage_service.set_physics_process(false)
	main.vehicle_damage_service.repair_full()
	main.vehicle_damage_service.fuel.refill()
	main.vehicle_damage_service._apply_drive_condition()
	civilian.enabled = false
	civilian.clear_traffic()
	player.global_position = street.start_m * 20.0
	player.rotation = street.heading.angle() + PI / 2.0
	player.linear_velocity = Vector2.ZERO
	player.velocity = Vector2.ZERO
	check("street_race_staging_still_works",street.can_stage())
	check("street_race_spawns_real_AI_and_activates_ambient_cars",
		street.start_race() and civilian.enabled and
		civilian.street_race_active and street.opponent != null and
		street.opponent_driver != null)
	check("traffic_never_replaced_by_noncollidable_ghosts",
		street.opponent.collision_mask == 3 and
		street.opponent.collision_layer == 1)
	check("rival_is_equipped_with_same_car_as_player",
		street.opponent.config != player.config and
		is_equal_approx(street.opponent.config.mass_kg,player.config.mass_kg) and
		is_equal_approx(street.opponent.config.engine_torque_nm,player.config.engine_torque_nm))
	check("rival_has_predictive_traffic_planner",
		street.opponent_driver.get("traffic_planner") != null and
		street.opponent_driver.get("navigation") == street.navigation)
	var spawn_ok := false
	for i in 10:
		if civilian._spawn_one():
			spawn_ok = true
	check("civilian_traffic_remains_real_while_street_race_active",
		spawn_ok and civilian.agents.size() > 0 and
		(civilian.agents[0].node as Node).is_in_group("traffic_vehicle"))
	street._physics_process(3.2)
	check("AI_competes_after_countdown_not_during_staging",
		street.state == "running" and
		bool(street.opponent_driver.get("active")))
	street._abort("TEST RACE END")
	check("race_stop_restores_original_traffic_toggle",
		not civilian.street_race_active and not civilian.enabled)
	check("race_stop_disables_AI_and_frees_player_group",
		not bool(street.opponent_driver.get("active")) and
		not player.is_in_group("race_participant"))
	# An AI race opponent can also become physically immobilized. Preserve
	# actual DNF timing and never delete that opponent while a human sees it.
	street._clear_opponent()
	street.state = "idle"
	player.global_position = street.start_m * PPM
	player.rotation = street.heading.angle() + PI / 2.0
	player.linear_velocity = Vector2.ZERO
	player.velocity = Vector2.ZERO
	# Aborting a criminal race does not erase heat. Keep the lock enforced
	# and simulate a confirmed escape before testing an independent race.
	check("active_pursuit_blocks_new_street_race",police.wanted_level>0 and not street.can_stage())
	police._escape()
	civilian.clear_traffic()
	check("new_race_can_start_after_completed_cleanup",street.start_race())
	street._physics_process(3.2)
	if is_instance_valid(street.opponent):
		street.opponent.set_physics_process(false)
		street.opponent.global_position = player.global_position + Vector2.RIGHT * PPM * 280.0
		street._update_opponent(0.016)
		street._update_opponent(19.0)
		check("unseen_stuck_street_rival_is_released_as_DNF",
			street.opponent_dnf and street.opponent == null and
			street.opponent_driver == null)
	else:
		check("unseen_stuck_street_rival_is_released_as_DNF",false)
	street._abort("RIVAL STUCK TEST COMPLETE")
	if police.wanted_level>0:police._escape()
	print("RACING TRAFFIC OVERTAKING: ",
		"PASS" if failures.is_empty() else "FAIL " + str(failures))
	quit(0 if failures.is_empty() else 1)
