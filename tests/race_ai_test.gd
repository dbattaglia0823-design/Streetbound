extends SceneTree
## Drive-up trigger, selected opponent difficulty with authentic parts,
## AI inputs without rubber-banding, and win/loss accounting.
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
const Difficulty=preload("res://scripts/world/race_difficulty.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const SelectionMeta=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func check(label: String, value: bool) -> void:
	print("%s %s" % ["PASS" if value else "FAIL", label])
	if not value:
		failures.append(label)


func _run() -> void:
	var grade_roads:Array=[{"surface":"GRAVEL"},{"surface":"ASPHALT"}]
	var grade_edges:Array=[{"road":0},{"road":1}]
	var grade_plans:Array=[{"spans":[{"edge":0,"begin":100.0,"end":2100.0},{"edge":1,"begin":0.0,"end":500.0}]}]
	check("mixed_grade_actual_road_distance_selects_gravel",Difficulty.surface_profile_from_plans(grade_roads,grade_edges,grade_plans)=="Gravel")
	var paved_plans:Array=[{"spans":[{"edge":1,"begin":30.0,"end":2030.0}]}]
	check("raised_paved_path_retains_paved_parts",Difficulty.surface_profile_from_plans(grade_roads,grade_edges,paved_plans)=="Paved")
	var scene := load("res://scenes/main.tscn") as PackedScene
	check("main_scene_exists", scene != null)
	if scene == null:
		quit(1)
		return
	var main := scene.instantiate()
	root.add_child(main)
	await physics_frame
	var race: Node2D = main.extra_races[0] if not main.extra_races.is_empty() else null
	var player: VehicleController2D = main.vehicle
	check("authored_AI_race_installed",race!=null and race.get_script()==load("res://scripts/world/authored_race.gd"))
	if race == null:
		quit(1)
		return
	var money := Ownership.new(false)
	race.economy = money
	# Use the authored route and real grid, but exercise same-spec opponent
	# parity with an explicit same-model opponent pool.
	race.definition=race.definition.duplicate(true)
	var selected:=Catalog.find_by_id(str(player.config.audio_sample_id))
	var stock_class:=SelectionMeta.stock_class(selected)
	var automatic:=Difficulty.fallback_opponents(selected,player.config,4)
	var distinct:= {}
	for id in automatic:distinct[id]=true
	check("automatic_opponent_grid_is_diverse_and_stock_class_compatible",automatic.size()>=4 and distinct.size()==automatic.size() and str(selected.id) not in automatic and automatic.all(func(id):return SelectionMeta.stock_class(Catalog.find_by_id(id))==stock_class))
	race.definition.opponent_pool=[str(player.config.audio_sample_id)]
	check("explicit_authored_grid_preserved",race._effective_opponent_pool()==race.definition.opponent_pool)
	player.set_physics_process(false)
	race.set_physics_process(false)
	check("rival_does_not_spawn_during_free_roam",race.rivals.is_empty())
	check("cannot_start_from_garage",not race.can_stage())
	player.global_position = race.start_m * 20.0
	player.rotation = race.heading.angle() + PI * 0.5
	player.linear_velocity = Vector2.ZERO
	player.velocity = Vector2.ZERO
	check("driving_to_strip_allows_staging",race.can_stage())
	# Every selected challenge uses six canonical parts; rolls stay on rivals.
	var original:Dictionary=race.definition.duplicate(true)
	var trial:={"enemy_starts":[],"laps":1,"time_limit":0}
	var easy_trial:=Difficulty.challenge_settings(trial,"easy",300)
	var hard_trial:=Difficulty.challenge_settings(trial,"hard",300)
	check("solo_time_trial_challenge_scales",easy_trial.time_limit>hard_trial.time_limit and hard_trial.time_limit>0 and trial.time_limit==0)
	var drift_settings:={"competition":"drift","enemy_starts":[],"drift_goal":500}
	check("solo_drift_challenge_scales",Difficulty.challenge_settings(drift_settings,"easy",300).drift_goal<500 and Difficulty.challenge_settings(drift_settings,"hard",300).drift_goal>500)
	var rng:=RandomNumberGenerator.new();rng.seed=1
	for surface in ["Dirt","Gravel","Sand"]:
		var fit:=Difficulty.roll_parts({},"hard",surface,{"mode":"circuit"},rng)
		check("native_surface_parts_"+surface,fit.filter(func(part):return part.slot in ["tires","suspension"] and part.specialty==surface).size()==2)
	var paved:=Difficulty.roll_parts({},"hard","Paved",{"mode":"circuit"},rng)
	check("paved_track_parts",paved.filter(func(part):return part.slot=="tires" and part.specialty=="Grip").size()==1)
	var owned_inventory:=money.upgrade_inventory.duplicate(true)
	var player_config:=player.config.duplicate(true) as VehicleConfig
	# Real input dispatch uses otherwise-unused 1/2/3 and controller L3.
	race._refresh()
	var key:=InputEventKey.new();key.physical_keycode=KEY_1;key.pressed=true
	root.push_input(key,true)
	check("keyboard_selects_easy",race.selected_difficulty=="easy")
	var pad:=InputEventJoypadButton.new();pad.button_index=JOY_BUTTON_LEFT_STICK;pad.pressed=true
	root.push_input(pad,true)
	check("controller_cycles_to_medium",race.selected_difficulty=="medium")
	var fingerprints:Array[String]=[]
	var tire_rolls:Array[Dictionary]=[]
	var driver_skills:Array[float]=[]
	for choice in ["easy","hard","hard"]:
		race.status_strip.start_panel.difficulty_buttons[choice].pressed.emit()
		check("UI_selected_"+choice,race.selected_difficulty==choice)
		if not race.start_race():
			check("actual_staging_"+choice,false)
			quit(1);return
		var opponent:VehicleController2D=race.rivals[0]
		var build:Array=opponent.get_meta("race_upgrade_build",[])
		check("real_six_native_"+choice,build.size()==Parts.SLOTS.size() and build.all(func(part):return part.rarity in Difficulty.TIERS[choice] and part.rolled))
		check("dirt_tires_and_suspension_"+choice,build.filter(func(part):return part.slot in ["tires","suspension"]).all(func(part):return part.specialty=="Dirt"))
		fingerprints.append(JSON.stringify(build))
		tire_rolls.append(build.filter(func(part):return part.slot=="tires")[0].modifiers.duplicate(true))
		driver_skills.append(float(race.rival_drivers[0].throttle_limit))
		check("run_difficulty_cannot_change_"+choice,not race.set_selected_difficulty("medium"))
		check("quit_releases_"+choice,race.quit_race())
		player.global_position=race.start_m*20.0
		player.linear_velocity=Vector2.ZERO
	check("same_hard_race_new_stat_roll",fingerprints[1]!=fingerprints[2] and tire_rolls[1]!=tire_rolls[2])
	check("hard_driver_faster_than_easy",driver_skills[1]>driver_skills[0])
	check("no_owned_parts_or_authored_definition_mutated",money.upgrade_inventory==owned_inventory and race.definition==original and player.config.engine_torque_nm==player_config.engine_torque_nm and player.config.tire_grip==player_config.tire_grip)
	race.status_strip.start_panel.difficulty_buttons.medium.pressed.emit()
	check("F_action_starts_one_race_only",race.selected_difficulty=="medium" and race.start_race() and not race.start_race())
	var rival: VehicleController2D = race.rivals[0] if not race.rivals.is_empty() else null
	var driver: Node = race.rival_drivers[0] if not race.rival_drivers.is_empty() else null
	check("real_rival_vehicle_and_waypoint_driver_spawned",
		is_instance_valid(rival) and is_instance_valid(driver))
	if not is_instance_valid(rival) or not is_instance_valid(driver):
		quit(1)
		return
	rival.set_physics_process(false)
	driver.set_physics_process(false)
	check("rival_is_externally_driven_with_world_surface",
		rival.external_input and rival.surface_provider == main.ground)
	check("real_ground_course_samples_its_authored_dirt_surface",
		race.navigation._ground_provider==main.ground and race.navigation._material_names.has("DIRT"))
	check("real_rival_owns_independent_speed_envelope",
		driver.navigation!=race.navigation and driver.navigation._ground_provider==main.ground and
		driver.navigation._material_names==race.navigation._material_names)
	# Every authored gate, not only jump-course gates, drives a stable
	# progress hint. A rival that has missed its assigned gate must physically
	# steer back toward the existing course rather than driving to the finish.
	check("every_authored_rival_tracks_ordered_gate",
		driver._ordered_gate_m==race.checkpoints[1] and driver._ordered_gate_station_px>0.0)
	var RecoveryDriver=preload("res://scripts/world/race_ai_driver.gd")
	var RecoveryNavigation=preload("res://scripts/world/race_navigation.gd")
	var recovery_driver=RecoveryDriver.new()
	var recovery_nav=RecoveryNavigation.new()
	recovery_nav.setup(PackedVector2Array([Vector2(0,0),Vector2(100,0),Vector2(200,0)]))
	recovery_driver.setup_navigation(player,recovery_nav)
	recovery_driver.set_checkpoint_hint(Vector2(100,0),12.0,100.0,{"x":100.0,"y":0.0},Vector2.RIGHT)
	var recovery:Dictionary=recovery_driver._gate_plan(140.0*20.0,Vector2(140,18)*20.0,Vector2(180,0)*20.0,40.0,8.0)
	check("missed_gate_backtracks_guide_at_recovery_speed",recovery_driver.gate_recovery_active and recovery_driver.gate_recoveries==1 and recovery.target.x<140.0*20.0 and recovery.cap<=8.5)
	recovery_driver._gate_plan(85.0*20.0,Vector2(85,0)*20.0,Vector2(115,0)*20.0,30.0,5.0)
	check("gate_recovery_returns_to_forward_course_from_upstream",not recovery_driver.gate_recovery_active)
	recovery_driver.configure_driver("elite",1)
	var left:float=recovery_driver._personality_offset_m
	recovery_driver.configure_driver("elite",2)
	check("stable_distinct_driver_preferences",left<0.0 and recovery_driver._personality_offset_m>0.0)
	recovery_driver.set_checkpoint_hint(Vector2(100,0),12.0,100.0,{"x":100.0,"y":0.0,"shape":[[-1,-2],[1,-2],[1,2],[-1,2]]},Vector2.RIGHT)
	check("custom_shape_constrains_preferred_corridor_at_gate",recovery_driver._gate_lane_limit()<.2)
	recovery_driver.free()
	driver.traffic_planner.gate_station_m=50.0
	driver.traffic_planner.gate_offset_limit_m=.5
	check("tactical_passing_respects_current_gate_corridor",not driver.traffic_planner._gate_offset_allowed(50.0,4.0) and driver.traffic_planner._gate_offset_allowed(20.0,4.0))
	driver.traffic_planner.gate_station_m=INF
	driver.traffic_planner.gate_offset_limit_m=INF
	var real_build: Array[Dictionary]=[]
	real_build.assign(rival.get_meta("race_upgrade_build"))
	var entry:=Catalog.find_by_id(str(player.config.audio_sample_id))
	var expected:VehicleConfig=Catalog.make_configuration(entry) if not entry.is_empty() else (load("res://resources/sport_coupe.tres") as VehicleConfig).duplicate(true)
	Parts.apply_to_config(expected,real_build)
	check("rival_has_independent_native_rolled_vehicle_specs",
		rival.config != player.config and real_build.all(func(part):return part.rarity in Difficulty.TIERS.medium and part.rolled) and
		is_equal_approx(rival.config.engine_torque_nm,expected.engine_torque_nm) and
		is_equal_approx(rival.config.engine_power_kw,expected.engine_power_kw) and
		is_equal_approx(rival.config.tire_grip,expected.tire_grip) and
		is_equal_approx(rival.config.mass_kg,expected.mass_kg))
	check("rival_is_on_separate_authored_grid",
		rival.global_position.distance_to(player.global_position) > 3.0 * 20.0 and
		str(main.ground.surface_at(rival.global_position).name)=="DIRT")
	check("countdown_does_not_award_race_prizes",
		race.state == "countdown" and money.player_xp == 0)
	race._physics_process(3.05)
	check("legal_countdown_releases_AI",race.state == "running" and driver.get("active"))
	driver._physics_process(0.10)
	check("AI_has_fixed_launch_reaction",rival.command.x == 0.0)
	driver._physics_process(float(driver.reaction_seconds)+.1)
	driver._physics_process(0.016)
	# On the authored dirt grid another racer or a route-offset curve may
	# legally force braking. Exercise the same driver on a clear actual
	# 50m course station after separately verifying the countdown.
	player.global_position=Vector2(100,625)*20
	var clear_station:=50.0
	var clear_position: Vector2=race.navigation.point_at(clear_station)
	var clear_heading: Vector2=(race.navigation.point_at(clear_station+10)-clear_position).normalized()
	rival.global_position=clear_position*20
	rival.rotation=clear_heading.angle()+PI*.5
	rival.linear_velocity=Vector2.ZERO
	driver._physics_process(.016)
	var initial_gas := rival.command.x
	print("AUTHORED GRID CONTROL: ",rival.command," throttle limit ",driver.throttle_limit," traffic mode ",driver.traffic_mode)
	check("AI_accelerates_through_real_control_input",
		initial_gas > 0.0 and initial_gas <= float(driver.get("throttle_limit"))+.0001)
	# A 200m deficit must NEVER grant power/grip/throttle beyond what the
	# exact same AI driver requested at the front of the route.
	rival.global_position -= clear_heading * 20.0 * 20.0
	driver._physics_process(0.016)
	print("AUTHORED DEFICIT CONTROL: ",rival.command," throttle limit ",driver.throttle_limit," specs ",rival.config.engine_torque_nm,"/",player.config.engine_torque_nm)
	check("no_rubberband_after_falling_behind",
		rival.command.x>=0.0 and rival.command.x<=float(driver.throttle_limit)+.0001 and
		is_equal_approx(rival.config.engine_torque_nm,expected.engine_torque_nm) and
		is_equal_approx(rival.config.tire_grip,expected.tire_grip))
	var cash_before := money.balance
	race.elapsed = 14.0
	race.rival_progress[0].finished=12.5
	race.state = "running"
	race._complete_course()
	check("finishing_second_is_recorded_as_loss",
		race.state == "results" and race.result.contains("RIVAL WINS"))
	check("loss_does_not_grant_cash_or_XP",
		money.player_xp == 0 and money.balance == cash_before)
	# Keep an isolated economy so this test cannot overwrite a real save.
	race.state = "idle"
	player.global_position = race.start_m * 20.0
	player.linear_velocity = Vector2.ZERO
	player.velocity = Vector2.ZERO
	check("race_can_be_restarted_after_loss",race.start_race())
	race._physics_process(3.05)
	race.elapsed = 14.0
	race.rival_progress[0].finished=-1.0
	race.state = "running"
	race._complete_course()
	check("player_winning_awards_real_race_progression",
		race.state == "results" and money.player_xp > 0 and
		race.result.contains("YOU WIN"))
	var earned := money.player_xp
	race._complete_course()
	check("completing_same_race_twice_does_not_mint_XP",money.player_xp == earned)
	print("AUTHORED HEAD TO HEAD AI: ",
		"PASS" if failures.is_empty() else "FAIL " + str(failures))
	quit(0 if failures.is_empty() else 1)
