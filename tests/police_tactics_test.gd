extends SceneTree
## Deterministic police tactics plus the real pursuit state transition seam.
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Tactics = preload("res://scripts/world/police_tactics.gd")
const Police = preload("res://scripts/world/police_pursuit.gd")
const Containment = preload("res://scripts/world/police_containment.gd")
const PlayerScene = preload("res://scenes/vehicle.tscn")
const Emergency = preload("res://scripts/visual/police_emergency_effects.gd")
const PursuitDriver = preload("res://scripts/world/race_ai_driver.gd")

class SirenMuteProbe:
	extends Node
	var muted := false

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(label: String, success: bool) -> void:
	print("%s %s" % ["PASS" if success else "FAIL",label])
	if not success:
		failures.append(label)

func run() -> void:
	# Verify cumulative availability, actual imported artwork and the production
	# model application seam (including chassis health, size and orientation).
	var expected := [[], ["police-crown-vic", "police-explorer"],
		["police-crown-vic", "police-explorer", "police-f150", "police-charger"],
		["police-crown-vic", "police-explorer", "police-f150", "police-charger", "police-challenger", "police-suburban"],
		["police-crown-vic", "police-explorer", "police-f150", "police-charger", "police-challenger", "police-suburban", "police-armored-truck"]]
	for level in range(6):
		var pool: Array[Dictionary] = Police.vehicle_pool(level)
		var ids: Array = []
		for model in pool:
			ids.append(model["id"])
		check("police_pool_%d" % level, ids == expected[mini(level, 4)])
		if level == 0:
			continue
		for iteration in range(8):
			var ordered: Array[Dictionary] = Police.response_order(level)
			var selected_ids: Array = []
			for model in ordered:
				selected_ids.append(model["id"])
			selected_ids.sort()
			var sorted_ids := ids.duplicate()
			sorted_ids.sort()
			check("police_dispatch_pool_%d_%d" % [level, iteration],
				selected_ids == sorted_ids and int(ordered[0]["min_wanted"]) == mini(level, 4))
	for model in Police.vehicle_pool(5):
		var officer: VehicleController2D = PlayerScene.instantiate()
		officer.external_input = true
		root.add_child(officer)
		var applied: bool = Police.apply_police_model(officer, model)
		var sprite := officer.get_node("Art/Sprite") as Sprite2D
		var shape := (officer.get_node("CollisionShape2D") as CollisionShape2D).shape as CapsuleShape2D
		var expected_angle := 0.0 if str(model["id"]) in ["police-crown-vic", "police-armored-truck"] else 180.0
		check("police_model_%s" % model["id"], applied and sprite.texture != null
			and sprite.texture.resource_path == str(model["texture"])
			and is_equal_approx(sprite.rotation_degrees, expected_angle)
			and officer.config.max_health_points == int(model["max_health_points"])
			and is_equal_approx(officer.config.mass_kg, float(model["mass_kg"]))
			and is_equal_approx(shape.radius, Catalog.display_size_px(model).x * .425)
			and is_equal_approx(shape.height, maxf(shape.radius*2.05,Catalog.display_size_px(model).y*.88))
			and (officer.get_node("Art/Wheels") as Node2D).visible != bool(model["baked_wheels"]))
		officer.free()
	# Patrol model application alone must not start a siren. Responders and
	# multiplayer pursuit replicas use the same Emergency.attach seam.
	var patrol := Node2D.new()
	root.add_child(patrol)
	check("ordinary_patrol_has_no_siren", patrol.get_node_or_null("EmergencyEffects") == null)
	var responder := Node2D.new()
	root.add_child(responder)
	var fx := Emergency.attach(responder, Police.vehicle_pool(1)[0])
	var voice := fx.get_node("PursuitSiren") as AudioStreamPlayer2D
	var stream := voice.stream as AudioStreamWAV
	check("pursuit_siren_loops_and_is_audible", stream != null
		and stream.loop_mode == AudioStreamWAV.LOOP_FORWARD
		and stream.loop_end == int(stream.mix_rate * 3.0)
		and voice.playing and voice.volume_db >= -14.0)
	check("pursuit_siren_is_positional_with_extended_range",
		voice.max_distance >= 20.0 * 200.0 and voice.attenuation > 0.0)
	var mute_probe := SirenMuteProbe.new()
	root.add_child(mute_probe)
	mute_probe.add_to_group("streetbound_player_audio")
	mute_probe.muted = true
	fx.call("_process", 0.0)
	check("pursuit_siren_respects_audio_mute", voice.volume_db <= -80.0)
	mute_probe.muted = false
	fx.call("_process", 0.0)
	check("pursuit_siren_resumes_after_unmute", not voice.stream_paused
		and is_equal_approx(voice.volume_db, Emergency.SIREN_VOLUME_DB))
	mute_probe.free()
	responder.free()
	check("pursuit_siren_removed_with_responder", not is_instance_valid(voice))
	patrol.free()
	var low: Dictionary=Tactics.profile(1)
	var mid: Dictionary=Tactics.profile(3)
	var high: Dictionary=Tactics.profile(5)
	check("wanted_level_one_uses_two_officers",int(low["units"])==2)
	check("wanted_level_three_uses_six_officers",int(mid["units"])==6)
	check("highest_wanted_level_max_ten",int(high["units"])==10
		and int(high["units"])<=Tactics.MAX_RESPONDERS)
	check("police_do_not_gain_arcade_speed_or_throttle",float(high["cruise_mps"])<=26.0
		and float(high["throttle"])<=0.85 and
		float(low["cruise_mps"])<float(high["cruise_mps"]))
	check("one_star_search_doubled_to_twenty_seconds",float(low["search_seconds"])==20.0)
	check("search_longer_at_higher_heat",float(high["search_seconds"])>float(low["search_seconds"]) and float(Tactics.profile(2)["search_seconds"])>float(low["search_seconds"]))
	check("exact_wanted_search_durations", [Tactics.profile(1)["search_seconds"],Tactics.profile(2)["search_seconds"],Tactics.profile(3)["search_seconds"],Tactics.profile(4)["search_seconds"],Tactics.profile(5)["search_seconds"]]==[20.0,30.0,45.0,60.0,60.0])
	check("single_medium_and_high_heat_roadblock_role",Tactics.role(3,3)=="roadblock" and Tactics.role(3,4)=="roadblock" and Tactics.role(3,2)!="roadblock" and Tactics.role(0,1)=="pursuer")
	check("medium_heat_waits_for_sustained_confirmed_sight",not Tactics.blockade_ready(2,99.0) and not Tactics.blockade_ready(3,2.99) and Tactics.blockade_ready(3,3.0) and Tactics.blockade_ready(4,0.0))
	check("exact_modest_police_cruise_caps_no_throttle_boost",[Tactics.profile(1).cruise_mps,Tactics.profile(2).cruise_mps,Tactics.profile(3).cruise_mps,Tactics.profile(4).cruise_mps,Tactics.profile(5).cruise_mps]==[19.0,22.0,24.0,25.0,26.0] and [Tactics.profile(1).throttle,Tactics.profile(2).throttle,Tactics.profile(3).throttle,Tactics.profile(4).throttle,Tactics.profile(5).throttle]==[.64,.70,.76,.81,.85])
	check("full_responder_progression", [Tactics.profile(1)["units"],Tactics.profile(2)["units"],Tactics.profile(3)["units"],Tactics.profile(4)["units"],Tactics.profile(5)["units"]] == [2,4,6,8,10])
	check("pit_only_at_high_heat_and_visible", Tactics.pit_allowed(3,true,8.0,12.0,0.0) and not Tactics.pit_allowed(2,true,8.0,12.0,0.0) and not Tactics.pit_allowed(3,false,8.0,12.0,0.0))
	var timer_probe: Node2D = Police.new()
	timer_probe.set("wanted_level", 1)
	timer_probe.get("replacement_timers").append(Police.REPLACEMENT_DELAY)
	timer_probe.call("_advance_replacements",39.9)
	check("replacement_slot_reserved_for_forty_seconds", timer_probe.call("available_slots")==1)
	timer_probe.call("_advance_replacements",0.2)
	check("replacement_slot_released_after_forty_seconds", timer_probe.call("available_slots")==2)
	timer_probe.free()
	var selected: Array[Vector2] = []
	check("safe_rear_spawn_permitted",Tactics.safe_spawn(Vector2(-175,0),
		Vector2.ZERO,Vector2.RIGHT,selected))
	check("spawn_on_players_predicted_path_denied",not Tactics.safe_spawn(Vector2(175,0),
		Vector2.ZERO,Vector2.RIGHT,selected))
	check("spawn_too_close_denied",not Tactics.safe_spawn(Vector2(-25,0),
		Vector2.ZERO,Vector2.RIGHT,selected))
	check("spawn_too_far_denied",not Tactics.safe_spawn(Vector2(-300,0),
		Vector2.ZERO,Vector2.RIGHT,selected))
	selected.append(Vector2(-175,0))
	check("spawn_cluster_denied",not Tactics.safe_spawn(Vector2(-195,12),
		Vector2.ZERO,Vector2.RIGHT,selected))
	check("separated_side_unit_permitted",Tactics.safe_spawn(Vector2(-165,65),
		Vector2.ZERO,Vector2.RIGHT,selected))
	check("invalid_spawn_coordinates_denied",not Tactics.safe_spawn(Vector2.INF,
		Vector2.ZERO,Vector2.RIGHT,selected))
	var options: Array[Dictionary] = [
		{"position_m":Vector2(-125,5)},
		{"position_m":Vector2(140,75)},
		{"position_m":Vector2(130,5)},
		{"position_m":Vector2(155,10)}
	]
	var blockade: Dictionary=Tactics.roadblock_candidate(options,Vector2.ZERO,Vector2.RIGHT)
	check("roadblock_chooses_authored_road_not_arbitrary_teleport",
		not blockade.is_empty() and blockade["position_m"]==Vector2(130,5))
	var behind: Array[Dictionary] = [{"position_m":Vector2(-150,0)}]
	check("no_legal_roadblock_prevents_fake_roadblock",
		Tactics.roadblock_candidate(behind,Vector2.ZERO,Vector2.RIGHT).is_empty())
	check("occluded_cars_are_invisible",
		not Tactics.visible(30.0,5,true) and Tactics.visible(30.0,1,false))
	check("out_of_visual_range_is_not_live_tracking",
		not Tactics.visible(170.0,5,false))
	check("solo_arrest_fills_only_when_near_and_stopped",Containment.arrest_progress(0.0,5.0,true,0.0)==Containment.ARREST_SECONDS)
	check("arrest_progress_drains_when_driving_away",Containment.arrest_progress(3.0,1.0,true,5.0)==1.0)
	check("arrest_requires_close_visible_officer",Containment.arrest_progress(0.0,5.0,false,0.0)==0.0)
	var markers: Array = [
		{"type":"arrested_spawn","id":"hq-a","x":100,"y":100,"rotation":90,"properties":{}},
		{"type":"arrested_spawn","id":"hq-b","x":10,"y":10,"rotation":0,"properties":{"enabled":false}},
		{"type":"player_spawn","id":"home","x":0,"y":0,"properties":{}}]
	check("arrest_spawn_uses_enabled_station_only",Police.arrest_spawn(markers,Vector2.ZERO).get("id")=="hq-a")
	check("arrest_spawn_fallback_when_absent",Police.arrest_spawn([],Vector2.ZERO).is_empty())
	var health_patrol := preload("res://scripts/world/traffic_car.gd").new()
	var health_pool := Police.vehicle_pool(1)
	if not health_pool.is_empty():
		health_patrol.patrol_model=health_pool[0]
		root.add_child(health_patrol)
		check("patrol_uses_catalog_health",int(health_patrol.patrol_damage.get("max_health_points"))==int(health_pool[0].max_health_points))
		var before_hp: float=health_patrol.patrol_damage.call("current_health_points")
		check("patrol_takes_collision_damage",health_patrol.damage_patrol(22.0)>0.0 and float(health_patrol.patrol_damage.call("current_health_points"))<before_hp)
		health_patrol.patrol_damage.set("integrity",0.0)
		check("destroyed_patrol_cannot_drive",health_patrol.patrol_disabled() and health_patrol.patrol_drive_fraction()==0.0)
	health_patrol.free()
	var ring: Array[Vector2]=[
		Tactics.containment_target(Vector2.ZERO,Vector2.RIGHT,"pursuer"),
		Tactics.containment_target(Vector2.ZERO,Vector2.RIGHT,"intercept"),
		Tactics.containment_target(Vector2.ZERO,Vector2.RIGHT,"flank_left")]
	var progress: float=Containment.progress(0.0,1.0,Vector2.ZERO,0.0,0.0,ring)
	check("three_target_positions_form_real_box_in_geometry",
		progress>0.0 and ring[0].distance_to(ring[2])>7.0)
	check("target_coordinates_alone_cannot_instantly_arrest",
		not Containment.is_busted(progress))
	var suspect_m:=Vector2(500,200)
	var velocity_mps:=Vector2(18,0)
	var chase: Vector2=Tactics.intercept_target(suspect_m,velocity_mps,
		Vector2.RIGHT,"intercept",5)
	check("interception_uses_short_bounded_trajectory_prediction",
		chase.x>suspect_m.x and chase.x<suspect_m.x+55.0
		and is_equal_approx(chase.y,suspect_m.y))
	var left: Vector2=Tactics.intercept_target(suspect_m,velocity_mps,
		Vector2.RIGHT,"flank_left",5)
	var right: Vector2=Tactics.intercept_target(suspect_m,velocity_mps,
		Vector2.RIGHT,"flank_right",5)
	check("flank_units_have_separate_roles",left.distance_to(right)>=13.0)
	check("first_search_destination_last_known_position",
		Tactics.search_target(suspect_m,Vector2.RIGHT,0,0)==suspect_m)
	check("search_sweeps_distinct_locations_without_live_player_position",
		Tactics.search_target(suspect_m,Vector2.RIGHT,0,1)!=suspect_m
		and Tactics.search_target(suspect_m,Vector2.RIGHT,1,1)!=
			Tactics.search_target(suspect_m,Vector2.RIGHT,0,1))
	var car: VehicleController2D = PlayerScene.instantiate()
	car.external_input = true
	root.add_child(car)
	await physics_frame
	# Verify the actual driver with normalized commands, no physics mutation.
	var ai_probe:=PursuitDriver.new()
	ai_probe.pursuit_mode=true
	ai_probe.reaction_seconds=0.2
	ai_probe.cruise_speed_mps=12.0
	ai_probe.update_pursuit_route(car,PackedVector2Array([car.global_position,car.global_position+Vector2.UP*600.0]),true)
	ai_probe.reaction_remaining=0.05
	car.command=Vector4(0.3,0.0,0.1,0.0)
	ai_probe.update_pursuit_route(car,PackedVector2Array([car.global_position,car.global_position+Vector2.UP*700.0]),true)
	check("police_replan_keeps_reaction_and_pedals",is_equal_approx(ai_probe.reaction_remaining,0.05) and is_equal_approx(car.command.x,0.3))
	ai_probe.reaction_remaining=0.0
	ai_probe._physics_process(0.016)
	check("police_local_pursuit_drives_toward_clear_target",car.command.x>0.0 and absf(car.command.z)<0.01)
	ai_probe.update_pursuit_route(car,PackedVector2Array([car.global_position,car.global_position+Vector2.DOWN*200.0]),true)
	ai_probe._physics_process(0.016)
	check("police_reverses_when_target_behind_instead_of_full_throttle",car.command.x==0.0 and car.command.y>0.1)
	# Exercise real movement over multiple route updates, not only commands.
	car.set_physics_process(false)
	car.global_position=Vector2(18000,18000)
	car.rotation=0.0
	car.linear_velocity=Vector2.ZERO
	ai_probe.pursuit_reversing=false
	var drive_origin:=car.global_position
	var drive_goal:=drive_origin+Vector2.UP*1000.0
	for frame in 120:
		if frame%15==0:ai_probe.update_pursuit_route(car,PackedVector2Array([car.global_position,drive_goal]),true)
		ai_probe._physics_process(1.0/60.0)
		car.step_vehicle(1.0/60.0,car.command)
	check("police_physically_closes_on_local_target_despite_replans",car.global_position.distance_to(drive_goal)<drive_origin.distance_to(drive_goal)-40.0)
	ai_probe.free()
	car.command=Vector4.ZERO
	var corridor_probe:=Police.new()
	root.add_child(corridor_probe)
	corridor_probe.player=car
	check("police_local_clear_offroad_approach",corridor_probe._local_corridor_clear(car,car.global_position/20.0+Vector2(0,-40),car.road_layer))
	var wall:=StaticBody2D.new()
	var wall_shape:=CollisionShape2D.new()
	var rectangle:=RectangleShape2D.new()
	rectangle.size=Vector2(100,30)
	wall_shape.shape=rectangle
	wall.add_child(wall_shape)
	wall.position=car.global_position+Vector2.UP*300.0
	root.add_child(wall)
	await physics_frame
	check("police_local_approach_rejects_wall",not corridor_probe._local_corridor_clear(car,car.global_position/20.0+Vector2(0,-40),car.road_layer))
	check("police_local_approach_rejects_different_road_layer",not corridor_probe._local_corridor_clear(car,car.global_position/20.0+Vector2(0,-40),car.road_layer+1))
	wall.queue_free()
	corridor_probe.queue_free()
	var police: Node2D=Police.new()
	police.set("player",car)
	police.set("wanted_level",2)
	police.set("phase","chase")
	police.set("last_seen_position_m",suspect_m)
	police.set("last_seen_heading",Vector2.RIGHT)
	police.call("_update_search_state",Tactics.LOST_SIGHT_GRACE_SECONDS+0.1,false)
	check("losing_sight_transitions_to_last_known_search",
		str(police.get("phase"))=="search" and
		(police.get("last_seen_position_m") as Vector2)==suspect_m)
	police.call("_update_search_state",3.0,false)
	check("search_timer_uses_real_elapsed_seconds",
		float(police.get("search_clock"))>3.0)
	car.global_position=Vector2(900,900)
	check("search_does_not_know_hidden_suspect_location",
		(police.get("last_seen_position_m") as Vector2)==suspect_m)
	police.call("_update_search_state",0.1,true)
	check("sighting_reacquires_and_resets_search",
		str(police.get("phase"))=="chase"
		and is_equal_approx(float(police.get("search_clock")),0.0)
		and (police.get("last_seen_position_m") as Vector2)==Vector2(45,45))
	# Dispatch retries instead of materializing a cruiser on top of the
	# player or prematurely failing a legitimate robbery contract.
	police.set("wanted_level",3)
	police.set("phase","dispatch")
	police.set("dispatch_clock",0.0)
	police.set("dispatch_retry_clock",100.0)
	police.call("_physics_process",1.0)
	check("no_safe_spawn_keeps_alert_active_during_dispatch",
		int(police.get("wanted_level"))==3 and str(police.get("phase"))=="dispatch")
	police.call("_physics_process",Police.DISPATCH_TIMEOUT_SECONDS)
	check("no_safe_spawn_alert_eventually_expires_without_ambush",
		int(police.get("wanted_level"))==0 and str(police.get("phase"))=="clear")
	police.free()
	car.queue_free()
	print("POLICE TACTICS: %d failures" % failures.size())
	quit(1 if not failures.is_empty() else 0)
