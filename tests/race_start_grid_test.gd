extends SceneTree
## Editor-defined player/AI grids must validate, bake, teleport and launch safely.
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Definition=preload("res://scripts/world/authored_race_definition.gd")
const Authored=preload("res://scripts/world/authored_race.gd")
const Ownership=preload("res://scripts/vehicle/vehicle_ownership.gd")
var failures: Array[String]=[]
func _initialize() -> void:call_deferred("_run")
func check(label: String,ok: bool,detail: Variant="") -> void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures.append(label)

func _run() -> void:
	var points: Array=[{"x":300.0,"y":826.0},{"x":360.0,"y":826.0},{"x":420.0,"y":826.0}]
	var grid: Dictionary=Grid.layout(points,3,"staggered")
	var race: Dictionary={"id":"race-grid-audit","name":"Starting grid audit","mode":"sprint","points":points,
		"laps":1,"start_radius":8,"checkpoint_radius":16,"time_limit":0}
	race.merge(grid,true)
	check("three_distinct_ai_grid_slots",race.enemy_starts.size()==3 and Grid.valid_grid(race,5000,6000))
	for formation in Grid.FORMATIONS:
		var ten:=race.duplicate(true);ten.merge(Grid.layout(points,10,formation),true)
		check("ten_legal_AI_slots_"+formation,ten.enemy_starts.size()==10 and Grid.valid_grid(ten,5000,6000) and Definition.valid(ten,5000,6000))
		var eleven:=ten.duplicate(true);eleven.enemy_starts.append(Grid.default_enemy(ten.player_start,10,formation))
		check("eleventh_AI_slot_rejected_"+formation,not Grid.valid_grid(eleven,5000,6000))
	check("all_rivals_face_first_checkpoint",
		race.enemy_starts.all(func(slot):return Vector2.UP.rotated(Grid.angle(slot)).dot(Vector2.RIGHT)>.999))
	var collision: Dictionary=race.duplicate(true)
	collision.enemy_starts[0]=race.player_start.duplicate(true)
	check("overlapping_start_slots_cannot_be_saved",not Grid.valid_grid(collision,5000,6000))
	var escaped: Dictionary=race.duplicate(true)
	escaped.enemy_starts[0].x=6001.0
	check("out_of_bounds_ai_start_is_rejected",not Definition.valid(escaped,5000,6000))
	var invalid_heading: Dictionary=race.duplicate(true)
	invalid_heading.player_start.rotation=999.0
	check("illegal_grid_heading_is_rejected",not Definition.valid(invalid_heading,5000,6000))
	var legacy: Dictionary=race.duplicate(true)
	legacy.erase("player_start");legacy.erase("enemy_starts");legacy.erase("formation")
	check("old_time_trial_without_grid_still_loads",Definition.valid(legacy,5000,6000))
	race["opponent_pool"]=["audi-rs3","acura-integra"]
	race["reward_cash"]=2500
	race["reward_player_xp"]=300
	race["reward_car_xp"]=200
	check("race_pool_and_rewards_validate_with_catalog",Definition.valid(race,5000,6000))
	var invalid_pool: Dictionary=race.duplicate(true)
	invalid_pool.opponent_pool.append("not-a-catalog-model")
	check("unknown_rival_model_rejected",not Definition.valid(invalid_pool,5000,6000))
	var invalid_reward: Dictionary=race.duplicate(true)
	invalid_reward.reward_cash=1000001
	check("excessive_race_payout_rejected",not Definition.valid(invalid_reward,5000,6000))
	var economy: Variant=Ownership.new(false)
	var funds_before: int=economy.balance
	var award: Dictionary=economy.record_authored_race("authored-unit-test-1",42.0,race)
	check("authored_race_awards_cash_and_both_xp_tracks",
		award.get("result","")=="completed" and economy.balance==funds_before+2500 and
		economy.player_xp==300 and int(economy.car_xp.get(economy.active_id,0))==200)
	check("authored_race_cannot_pay_duplicate_run",
		economy.record_authored_race("authored-unit-test-1",42.0,race).get("result","")=="invalid_or_duplicate" and
		economy.balance==funds_before+2500)
	var invalid_awards: Dictionary=race.duplicate(true)
	invalid_awards.reward_cash=-1
	check("invalid_authored_reward_never_pays",
		economy.record_authored_race("authored-unit-test-2",42.0,invalid_awards).get("result","")=="invalid_reward" and
		economy.balance==funds_before+2500)
	check("authored_reward_rejects_unfinished_timers",
		economy.record_authored_race("authored-unit-test-3",0.0,race).get("result","")=="invalid_or_duplicate")
	var session: Variant=Session.new()
	check("authoring_source_loaded",session.load_source())
	var route: Array[Vector2]=[Vector2(300,826),Vector2(360,826),Vector2(420,826)]
	var id: String=session.save_race(route,{"name":"Native grid","mode":"sprint",
		"laps":1,"start_radius":8,"checkpoint_radius":16,"time_limit":0,
		"opponent_count":2,"formation":"single_file"})
	var saved: Dictionary=session.race_at_id(id)
	check("editor_creates_two_rivals_and_player_slot",
		not id.is_empty() and saved.enemy_starts.size()==2 and saved.has("player_start"))
	var preserved: Array=saved.enemy_starts.duplicate(true)
	var stamp_before:=JSON.stringify(session.doc)
	check("over_limit_count_does_not_silently_save_old_grid",session.save_race(route,{"opponent_count":11},id).is_empty() and JSON.stringify(session.doc)==stamp_before and session.last_error.contains("10"))
	check("fractional_count_is_rejected",session.save_race(route,{"opponent_count":10.5},id).is_empty() and JSON.stringify(session.doc)==stamp_before)
	check("expand_to_ten_keeps_authored_slots",session.save_race(route,{"opponent_count":10},id)==id and session.race_at_id(id).enemy_starts.size()==10 and session.race_at_id(id).enemy_starts.slice(0,2)==preserved)
	check("undo_restores_previous_two_rivals",session.undo() and session.race_at_id(id).enemy_starts==preserved)
	var old_position:=Grid.point(saved.enemy_starts[0])
	var history: int=session.history.size()
	check("moving_single_ai_slot_succeeds",session.set_race_grid_slot(id,0,old_position+Vector2(1,0)))
	check("grid_slot_move_is_one_undo_entry",session.history.size()==history+1)
	check("undo_restores_only_moved_slot",session.undo() and Grid.point(session.race_at_id(id).enemy_starts[0])==old_position)
	var no_change:=JSON.stringify(session.doc)
	check("overlapping_manual_move_is_rejected",not session.set_race_grid_slot(id,0,Grid.point(session.race_at_id(id).player_start)))
	check("invalid_manual_slot_move_does_not_change_document",JSON.stringify(session.doc)==no_change)
	check("reset_grid_layout_is_undoable",session.reset_race_grid(id,"staggered") and session.undo())
	var copy_id: String=session.duplicate_entity(id)
	var copied: Dictionary=session.race_at_id(copy_id)
	check("duplicated_race_moves_player_grid_with_route",
		not copied.is_empty() and Grid.point(copied.player_start)==Grid.point(session.race_at_id(id).player_start)+Vector2(12,12))
	check("duplicated_race_moves_all_ai_slots",
		not copied.is_empty() and Grid.point(copied.enemy_starts[0])==Grid.point(session.race_at_id(id).enemy_starts[0])+Vector2(12,12))
	session.undo()
	var original_grid: Vector2=Grid.point(session.race_at_id(id).player_start)
	check("moving_entire_race_moves_its_grid",
		session.move_shape("races",id,Vector2(20,0)) and Grid.point(session.race_at_id(id).player_start)==original_grid+Vector2(20,0))
	session.undo()

	var game: Variant=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 8:await process_frame
	var car: VehicleController2D=game.vehicle
	car.set_physics_process(false)
	var event: Variant=Authored.new()
	event.world=game.ground
	event.player=car
	event.definition=race.duplicate(true)
	event.economy=economy
	game.ground.add_child(event)
	event.set_physics_process(false)
	# Stage five metres away, then require teleportation to the saved slot.
	car.global_position=Vector2(295,826)*Grid.PPM
	car.global_rotation=-PI/2.0 # Facing directly opposite the grid.
	car.linear_velocity=Vector2(3,1)
	check("race_can_stage_from_staging_circle_facing_backward",event.available and event.can_stage())
	car.global_position=Vector2(280,826)*Grid.PPM
	check("outside_start_radius_still_rejected",not event.can_stage())
	car.global_position=Vector2(295,826)*Grid.PPM
	car.linear_velocity=Vector2(20,0)
	check("excessive_approach_speed_still_rejected",not event.can_stage())
	car.linear_velocity=Vector2(3,1)
	check("staging_location_differs_from_grid_spawn",car.global_position.distance_to(Grid.point(race.player_start)*Grid.PPM)>4.9*Grid.PPM)
	check("race_starts_from_saved_positions",event.start_race() and
		car.global_position.distance_to(Grid.point(race.player_start)*Grid.PPM)<.01)
	check("player_is_stationary_and_facing_route",
		car.linear_velocity.is_zero_approx() and car.velocity.is_zero_approx() and
		Vector2.UP.rotated(car.rotation).dot(Vector2.RIGHT)>.99)
	check("ai_cars_spawn_in_every_configured_slot",event.rivals.size()==3)
	var models_valid: bool=event.rivals.size()==3
	if models_valid:
		var sampled: Array[String]=[]
		for ai in event.rivals:sampled.append(str(ai.config.audio_sample_id))
		models_valid=sampled[0]!=sampled[1] and sampled.all(func(model):return race.opponent_pool.has(model))
	check("ai_rivals_use_catalog_pool_and_actual_vehicle_configs",models_valid)
	var positioned: bool=event.rivals.size()==3
	if positioned:
		for i in event.rivals.size():
			positioned=positioned and event.rivals[i].global_position.distance_to(Grid.point(race.enemy_starts[i])*Grid.PPM)<.01
			positioned=positioned and event.rivals[i].linear_velocity.is_zero_approx()
	check("ai_slots_are_exact_and_nonmoving_before_countdown",positioned)
	var staged_pose:Transform2D=car.global_transform
	var fuel_before:=car.nitrous_fuel_seconds
	var staged_rivals:bool=event.rivals.all(func(ai):return ai.race_grid_owned_by(event))
	var held:=car.race_grid_owned_by(event) and staged_rivals
	# Real controller forces with every control pressed; even injected
	# velocity/yaw/pose before a physics tick cannot launch a staged car.
	for tick in 120:
		car.command=Vector4(1,1,1,1);car.nitrous_requested=true
		car.step_vehicle(1.0/120.0,car.command)
		held=held and car.global_transform==staged_pose and car.linear_velocity.is_zero_approx() and car.steering==0.0 and not car.nitrous_requested and not car.nitrous_active
	check("countdown_holds_all_controls_pose_and_nitrous",held and car.nitrous_fuel_seconds==fuel_before and event.state=="countdown")
	car.global_position+=Vector2(4,6);car.rotation+=.3;car.linear_velocity=Vector2(7,6)
	car.step_vehicle(1.0/120.0,Vector4(1,0,1,0))
	check("external_small_displacement_and_rotation_are_held",car.global_transform==staged_pose and car.linear_velocity.is_zero_approx())
	var unrelated:VehicleController2D=load("res://scenes/vehicle.tscn").instantiate()
	game.ground.add_child(unrelated);unrelated.set_physics_process(false)
	check("unrelated_vehicle_not_locked",not unrelated.race_grid_locked());unrelated.queue_free()
	event._physics_process(3.1)
	check("rival_drivers_launch_after_lights",event.state=="running" and
		event.rival_drivers.size()==3 and bool(event.rival_drivers[0].get("active")))
	check("only_actual_green_releases_player_and_all_rivals",not car.race_grid_locked() and event.rivals.all(func(ai):return not ai.race_grid_locked()))
	check("quitting_releases_all_ai",event.quit_race() and event.rivals.is_empty() and event.rival_drivers.is_empty())
	check("grid_race_can_restart_after_quit",event.start_race() and event.rivals.size()==3 and car.race_grid_owned_by(event))
	check("quit_during_countdown_releases_player",event.quit_race() and not car.race_grid_locked())
	check("restart_then_vehicle_reset_releases_countdown",event.start_race() and car.race_grid_locked())
	car.reset_vehicle()
	check("reset_aborts_and_unlocks_without_stuck_car",event.state=="idle" and not car.race_grid_locked())
	# Existing street/circuit/drag events also move a nearby staged player
	# to one exact, stationary starting location, regardless of entry offset.
	var builtin: Array=game.extra_races.duplicate()
	game.vehicle_ownership.persist_enabled=false
	game.vehicle_ownership.car_xp[game.vehicle_ownership.active_id]=preload("res://scripts/vehicle/race_progression.gd").car_threshold(50)
	for existing in builtin:
		existing.set_physics_process(false)
		var start: Vector2=existing.start_m
		var forward: Vector2=existing.heading
		car.global_position=(start-forward*3.0)*Grid.PPM
		car.global_rotation=forward.angle()+PI*.5
		car.linear_velocity=Vector2.ZERO
		if not existing.can_stage():
			check(str(existing.race_title)+"_approach_is_stageable",false)
			continue
		var staged: bool=existing.start_race()
		var expected: Vector2=Grid.point(Grid.player_slot(existing.definition))*Grid.PPM
		check(str(existing.race_title)+"_uses_fixed_grid_teleport",staged and car.global_position.distance_to(expected)<.05)
		check(str(existing.race_title)+"_starts_stationary",car.linear_velocity.is_zero_approx())
		existing.quit_race()
	game.queue_free()
	await process_frame
	await process_frame
	print("RACE START GRID: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
