extends SceneTree
## Off-screen car warnings: projection, closing speed, direction, real
## single-player traffic, camera zoom and two independent split viewports.
const Awareness = preload("res://scripts/ui/offscreen_vehicle_awareness.gd")
const PPM := 20.0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func check(name: String, passed: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if passed else "FAIL",name,str(detail)])
	if not passed:
		failures.append(name)


func _has_target(indicator: Control, target: Node2D) -> bool:
	for marker in indicator.get("markers"):
		if marker.get("target") == target:
			return true
	return false


func _marker_for_target(indicator: Control, target: Node2D) -> Dictionary:
	for marker in indicator.get("markers"):
		if marker.get("target") == target:
			return marker
	return {}


func _run() -> void:
	var from := Vector2.ZERO
	var forward := Vector2.UP
	var player_velocity := Vector2(0,-32)
	var ahead := Vector2(0,-PPM*75.0)
	var approaching := Awareness.approach_info(
		from,player_velocity,forward,ahead,Vector2(0,-14))
	check("forward_slow_vehicle_triggers_with_correct_meters",
		is_equal_approx(float(approaching.get("distance_m",0.0)),75.0) and \
		float(approaching.get("closing_mps",0.0)) > 17.9)
	check("same_speed_traffic_does_not_spam_indicator",
		Awareness.approach_info(from,player_velocity,forward,ahead,
			player_velocity).is_empty())
	check("receding_car_does_not_warn",
		Awareness.approach_info(from,player_velocity,forward,ahead,
			Vector2(0,-50)).is_empty())
	check("car_behind_player_is_not_an_upcoming_obstacle",
		Awareness.approach_info(from,player_velocity,forward,
			Vector2(0,PPM*60),Vector2.ZERO).is_empty())
	check("distant_unrelated_traffic_is_filtered",
		Awareness.approach_info(from,player_velocity,forward,
			Vector2(0,-PPM*185.0),Vector2.ZERO).is_empty())
	check("stationary_player_has_no_traffic_indicators",
		Awareness.approach_info(from,Vector2.ZERO,forward,ahead,
			Vector2(0,20)).is_empty())
	check("traffic_indicators_require_speed_above_40_mph",
		not Awareness.player_is_fast_enough(Vector2(0,39.9/Awareness.MPS_TO_MPH)) and \
		Awareness.player_is_fast_enough(Vector2(0,40.1/Awareness.MPS_TO_MPH)) and \
		Awareness.approach_info(from,Vector2(0,-39.9/Awareness.MPS_TO_MPH),
			forward,ahead,Vector2.ZERO).is_empty())
	# Range is interpolated from 350 ft just above 40 mph to 750 ft at
	# 100 mph, with no benefit from exceeding 100 mph.
	var slow_speed := Vector2.UP * (40.1/Awareness.MPS_TO_MPH)
	var medium_speed := Vector2.UP * (70.0/Awareness.MPS_TO_MPH)
	var fast_speed := Vector2.UP * (100.0/Awareness.MPS_TO_MPH)
	var extreme_speed := Vector2.UP * (140.0/Awareness.MPS_TO_MPH)
	check("onscreen_hold_scales_from_three_seconds_to_1_3_seconds",
		is_equal_approx(Awareness.MAX_ONSCREEN_HOLD_S,3.0) and
		is_equal_approx(Awareness.MIN_ONSCREEN_HOLD_S,1.3) and
		is_equal_approx(Awareness.onscreen_hold_seconds(slow_speed),3.0-1.7/600.0) and
		is_equal_approx(Awareness.onscreen_hold_seconds(medium_speed),2.15) and
		is_equal_approx(Awareness.onscreen_hold_seconds(fast_speed),1.3) and
		is_equal_approx(Awareness.onscreen_hold_seconds(extreme_speed),1.3))
	check("adaptive_range_starts_near_350_feet_and_scales_with_speed",
		is_equal_approx(Awareness.MIN_SPEED_RANGE_M,106.68) and
		absf(Awareness.detection_range_m(slow_speed)-106.8832)<0.1 and
		absf(Awareness.detection_range_m(medium_speed)-167.64)<0.05 and
		absf(Awareness.detection_range_m(fast_speed)-228.60)<0.05)
	check("adaptive_range_never_exceeds_750_feet",
		is_equal_approx(Awareness.MAX_RANGE_M,228.60) and
		absf(Awareness.detection_range_m(extreme_speed)-228.60)<0.01)
	check("just_over_40_mph_detects_only_short_range",
		not Awareness.approach_info(from,slow_speed,forward,
			Vector2.UP*PPM*105.0,Vector2.ZERO).is_empty() and
		Awareness.approach_info(from,slow_speed,forward,
			Vector2.UP*PPM*109.0,Vector2.ZERO).is_empty())
	check("70_mph_sees_550_feet_but_not_farther",
		not Awareness.approach_info(from,medium_speed,forward,
			Vector2.UP*PPM*165.0,Vector2.ZERO).is_empty() and
		Awareness.approach_info(from,medium_speed,forward,
			Vector2.UP*PPM*170.0,Vector2.ZERO).is_empty())
	check("100_mph_reaches_750_feet_and_not_beyond",
		not Awareness.approach_info(from,fast_speed,forward,
			Vector2.UP*PPM*228.0,Vector2.ZERO).is_empty() and
		Awareness.approach_info(from,fast_speed,forward,
			Vector2.UP*PPM*230.0,Vector2.ZERO).is_empty())
	# Predicted motion must compare both cars at the same time, including
	# when current radial closing speed is negative but a turn will intercept.
	for sign_value in [-1.0,1.0]:
		var yaw: float=.65*sign_value
		var path:=Awareness.forecast_path(player_velocity,yaw)
		var other_velocity:=Vector2(10.0*sign_value,-20.0)
		var turning_target: Vector2=(path[20]-other_velocity*5.0)*PPM
		var straight_info:=Awareness.approach_info(from,player_velocity,forward,turning_target,other_velocity)
		var turning_info:=Awareness.approach_info(from,player_velocity,forward,turning_target,other_velocity,yaw,path)
		check("turn_prediction_detects_initially_nonclosing_cross_traffic_"+str(sign_value),
			straight_info.is_empty() and bool(turning_info.get("predicted",false)) and float(turning_info.get("intercept_s",INF))<=5.0)
		var away:=Awareness.approach_info(from,player_velocity,forward,turning_target,other_velocity,-yaw)
		check("opposite_turn_does_not_predict_same_vehicle_"+str(sign_value),away.is_empty())
	check("indicator_uses_translucent_gray_and_red_text",
		Awareness.BACKGROUND.a<.5 and absf(Awareness.BACKGROUND.r-Awareness.BACKGROUND.g)<.05 and Awareness.INK.r>Awareness.INK.g*2.0)
	# Broader awareness must see side traffic that is actually closing,
	# without warning for directly rearward or receding vehicles.
	var right_approach := Vector2.RIGHT * PPM * 110.0
	check("closing_cross_traffic_detected_at_90_degrees",
		not Awareness.approach_info(from,player_velocity,forward,
			right_approach,Vector2.LEFT * 22.0).is_empty())
	var rear_quarter := forward.rotated(deg_to_rad(130.0)) * PPM * 110.0
	check("wider_270_degree_cone_sees_rear_side_approach",
		is_equal_approx(Awareness.FORWARD_DOT,-0.7071067811865476) and \
		not Awareness.approach_info(from,player_velocity,forward,
			rear_quarter,-rear_quarter.normalized() * 35.0).is_empty())
	var excluded_rear := forward.rotated(deg_to_rad(150.0)) * PPM * 110.0
	check("directly_rearward_traffic_outside_wide_cone",
		Awareness.approach_info(from,player_velocity,forward,
			excluded_rear,-excluded_rear.normalized() * 35.0).is_empty())
	check("side_traffic_moving_away_is_still_filtered",
		Awareness.approach_info(from,player_velocity,forward,
			right_approach,Vector2.RIGHT * 15.0).is_empty())
	check("distance_is_labeled_in_feet_without_vehicle_type",
		Awareness.distance_caption(60.0)=="197 FT" and \
		Awareness.distance_caption(60.0,true)=="197 FT" and \
		Awareness.distance_caption(182.88)=="600 FT")
	# Short and long distances should use only the space needed by their
	# actual glyphs plus the compact directional arrow and fixed padding.
	var font: Font = ThemeDB.fallback_font
	var short_chip := Awareness.chip_size(font,"9 FT")
	var medium_chip := Awareness.chip_size(font,"99 FT")
	var long_chip := Awareness.chip_size(font,"600 FT")
	check("indicator_width_shrinks_with_distance_digits",
		short_chip.x < medium_chip.x and medium_chip.x < long_chip.x)
	check("indicator_is_smaller_than_previous_fixed_box",
		long_chip.x <= 70.0 and long_chip.y <= 19.0,long_chip)
	var fitted := true
	var chip_scale := Awareness.chip_scale(font)
	for caption in ["0 FT","26 FT","99 FT","100 FT","600 FT"]:
		var chip := Awareness.chip_size(font,caption)
		var text_width := ceilf(font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,Awareness.CHIP_FONT_SIZE).x)
		fitted = fitted and is_equal_approx(chip.x,(text_width + Awareness.CHIP_PAD_X * 2.0 +
			Awareness.CHIP_ARROW_RADIUS * 2.0 + Awareness.CHIP_ARROW_GAP) * chip_scale)
		fitted = fitted and chip.y + 0.001 >= (font.get_height(Awareness.CHIP_FONT_SIZE) + Awareness.CHIP_PAD_Y * 2.0) * chip_scale
	check("indicator_has_exact_content_width_and_safe_text_height",fitted)
	check("on_screen_and_near_edge_suppressed",
		Awareness.is_on_screen(Vector2(500,250),Vector2(1000,600)) and \
		Awareness.is_on_screen(Vector2(-20,250),Vector2(1000,600)) and \
		not Awareness.is_on_screen(Vector2(-65,250),Vector2(1000,600)))
	var dimensions := Vector2(1000,600)
	var center := Vector2(500,300)
	var right := Awareness.edge_position(center,Vector2(2400,300),dimensions)
	var top := Awareness.edge_position(center,Vector2(500,-500),dimensions)
	var corner := Awareness.edge_position(center,Vector2(-300,-500),dimensions)
	check("directional_indicator_clamps_to_correct_viewport_edge",
		is_equal_approx(right.x,dimensions.x-Awareness.EDGE_MARGIN.x) and \
		is_equal_approx(right.y,center.y) and \
		is_equal_approx(top.y,Awareness.EDGE_MARGIN.y) and \
		corner.x>=Awareness.EDGE_MARGIN.x and \
		corner.y>=Awareness.EDGE_MARGIN.y)
	var small := Awareness.edge_position(Vector2(210,170),
		Vector2(1000,170),Vector2(420,340))
	check("small_viewports_keep_markers_inside_screen",
		small.x < 420.0 and small.x > 300.0 and small.y > 0.0)

	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var player: VehicleController2D = game.vehicle
	var indicator: Control = game.offscreen_vehicle_awareness
	var camera: Camera2D = get_first_node_in_group("player_camera") as Camera2D
	check("single_player_has_vehicle_awareness_hud",
		indicator != null and indicator.get_script() == Awareness and \
		indicator.get("player") == player and indicator.get("camera") == camera)
	if indicator == null or player == null:
		game.queue_free()
		quit(1)
		return
	player.set_physics_process(false)
	var front := Vector2.UP.rotated(player.global_rotation)
	player.linear_velocity = front*32.0
	# A deterministic fake traffic actor avoids relying on random world spawns.
	var ambient: Node = game.ground.get_node_or_null("AmbientTraffic")
	if is_instance_valid(ambient):
		ambient.call("clear_traffic")
	var car := Node2D.new()
	car.name = "OffscreenFixtureCar"
	car.add_to_group("traffic_vehicle")
	game.add_child(car)
	car.global_position = player.global_position + front*PPM*85.0
	var canvas_transform := camera.get_viewport().get_canvas_transform()
	var out_of_view: Vector2 = canvas_transform*car.global_position
	check("fixture_is_actually_outside_current_camera_bounds",
		not Awareness.is_on_screen(out_of_view,
			camera.get_viewport().get_visible_rect().size))
	indicator.call("refresh_markers")
	check("approaching_offscreen_traffic_has_a_marker",
		_has_target(indicator,car))
	var fixture_marker: Dictionary = {}
	for candidate in indicator.get("markers"):
		if candidate.get("target") == car:
			fixture_marker = candidate
	check("traffic_marker_has_screen_bearing_and_distance",
		not fixture_marker.is_empty() and \
		float(fixture_marker.get("distance_m",0.0))>80.0 and \
		(fixture_marker.get("direction",Vector2.ZERO) as Vector2).length()>0.9)
	# Refresh the existing target's distance between discovery ticks.
	car.global_position = player.global_position + front*PPM*80.0
	indicator.set("_clock",0.08)
	indicator._process(1.0 / 60.0)
	var updated_distance := -1.0
	for candidate in indicator.get("markers"):
		if candidate.get("target") == car:
			updated_distance = float(candidate.get("distance_m",-1.0))
	check("distance_updates_each_frame_without_waiting_for_scan",
		absf(updated_distance - 80.0) < 0.1)
	# A previously detected offscreen target should keep its edge marker for
	# a moment after entering the viewport, then fade out automatically.
	var edge_before_entry: Vector2 = _marker_for_target(indicator,car).get(
		"position",Vector2.ZERO)
	car.global_position = player.global_position + front*PPM*12.0
	var visible_target: Vector2 = camera.get_viewport().get_canvas_transform()*car.global_position
	check("fixture_enters_camera_view_for_hold_test",
		Awareness.is_on_screen(visible_target,
			camera.get_viewport().get_visible_rect().size,0.0))
	indicator.set("_clock",0.08)
	indicator._process(1.0/60.0)
	var held := _marker_for_target(indicator,car)
	var expected_hold: float = Awareness.onscreen_hold_seconds(player.linear_velocity)
	check("visible_car_keeps_edge_indicator_briefly",
		not held.is_empty() and bool(held.get("onscreen_hold",false)) and
		absf(float(held.get("hold_remaining_s",0.0))-expected_hold)<0.01 and
		(held.get("position",Vector2.ZERO) as Vector2).distance_to(edge_before_entry)<0.01)
	indicator.call("refresh_markers")
	indicator.call("refresh_markers")
	var after_scans := _marker_for_target(indicator,car)
	check("discovery_scans_do_not_restart_hold_countdown",
		bool(after_scans.get("onscreen_hold",false)) and
		absf(float(after_scans.get("hold_remaining_s",0.0))-expected_hold)<0.01)
	indicator._process(expected_hold*0.5)
	var half_held := _marker_for_target(indicator,car)
	check("visible_marker_fades_with_remaining_hold_time",
		bool(half_held.get("onscreen_hold",false)) and
		float(half_held.get("hold_remaining_s",0.0))<expected_hold*0.55 and
		float(half_held.get("hold_remaining_s",0.0))>expected_hold*0.45)
	indicator._process(expected_hold*0.55)
	check("visible_marker_expires_after_extended_hold",
		not _has_target(indicator,car))
	indicator.call("refresh_markers")
	check("expired_onscreen_marker_is_not_reacquired",
		not _has_target(indicator,car))
	# A vehicle that was already on screen is never assigned a new warning.
	var already_visible := Node2D.new()
	already_visible.add_to_group("traffic_vehicle")
	game.add_child(already_visible)
	already_visible.global_position = player.global_position + front*PPM*10.0
	indicator.call("refresh_markers")
	check("new_onscreen_traffic_gets_no_edge_chip",
		not _has_target(indicator,already_visible))
	already_visible.queue_free()
	# If a previously seen car leaves view again, normal offscreen detection
	# resumes rather than keeping or restarting an old onscreen timer.
	car.global_position = player.global_position + front*PPM*80.0
	indicator.call("refresh_markers")
	check("offscreen_target_can_be_detected_again",
		_has_target(indicator,car))
	car.global_position = player.global_position + front*PPM*12.0
	indicator._process(1.0/60.0)
	player.linear_velocity = front*(100.0/Awareness.MPS_TO_MPH)
	indicator._process(1.4)
	check("acceleration_shortens_existing_onscreen_hold",
		not _has_target(indicator,car))
	# Re-arm the offscreen marker for existing 40 mph cut-off tests.
	player.linear_velocity = front*32.0
	car.global_position = player.global_position + front*PPM*80.0
	indicator.call("refresh_markers")
	check("rearmed_marker_is_active_before_cutoff",
		_has_target(indicator,car))
	# Warnings disappear immediately below the 40 mph cutoff.
	player.linear_velocity = front*(39.0/Awareness.MPS_TO_MPH)
	indicator._process(1.0 / 60.0)
	check("slowing_below_40_mph_clears_existing_warning",
		(indicator.get("markers") as Array).is_empty())
	player.linear_velocity = front*32.0
	indicator._process(1.0 / 60.0)
	check("passing_40_mph_rechecks_traffic_without_delay",
		_has_target(indicator,car))
	# At ~72 mph the dynamic range is about 560 ft, not the 750 ft cap.
	car.global_position = player.global_position + front*PPM*155.0
	indicator.call("refresh_markers")
	check("medium_speed_warns_for_traffic_in_dynamic_range",
		_has_target(indicator,car))
	# The HUD must discard existing markers as soon as a slowing vehicle's
	# range shrinks, without waiting for the 100 ms discovery timer.
	player.linear_velocity = front*(55.0/Awareness.MPS_TO_MPH)
	indicator.set("_clock",0.08)
	indicator._process(1.0 / 60.0)
	check("slowing_reduces_range_on_next_render_frame",
		not _has_target(indicator,car))
	# At 100 mph, traffic approaching from within 750 ft is detected.
	player.linear_velocity = front*(100.0/Awareness.MPS_TO_MPH)
	car.global_position = player.global_position + front*PPM*225.0
	indicator.call("refresh_markers")
	check("fast_speed_acquires_traffic_at_738_feet",
		_has_target(indicator,car))
	# The absolute 750 ft limit still removes targets in between scans.
	car.global_position = player.global_position + front*PPM*230.0
	indicator.set("_clock",0.08)
	indicator._process(1.0 / 60.0)
	check("tracked_traffic_above_750_feet_clears_without_delay",
		not _has_target(indicator,car))
	indicator.call("refresh_markers")
	check("traffic_over_750_feet_is_not_reacquired",
		not _has_target(indicator,car))
	player.linear_velocity = front*32.0
	car.global_position = player.global_position + front*PPM*6.0
	indicator.call("refresh_markers")
	check("visible_cars_do_not_receive_extra_edge_warning",
		not _has_target(indicator,car))
	car.global_position = player.global_position - front*PPM*85.0
	indicator.call("refresh_markers")
	check("traffic_behind_driver_is_not_highlighted",
		not _has_target(indicator,car))
	car.global_position = player.global_position + front*PPM*85.0
	car.remove_from_group("traffic_vehicle")
	car.add_to_group("race_opponent")
	indicator.call("refresh_markers")
	check("offscreen_race_opponent_uses_rival_style",
		_has_target(indicator,car) and \
		bool((indicator.get("markers") as Array)[0].get("rival",false)))
	paused = true
	indicator._process(0.2)
	check("paused_menus_suppress_warning_markers",
		(indicator.get("markers") as Array).is_empty())
	paused = false
	car.queue_free()
	await process_frame

	var split = game.local_split_screen
	var started: bool = split.start_split([7])
	check("split_screen_starts_with_test_controller",started)
	if started:
		var found := 0
		for awareness in get_nodes_in_group("streetbound_vehicle_awareness"):
			if awareness != indicator:
				for i in 2:
					if awareness.get_viewport() == split.split_views[i] and \
							awareness.get("camera") == split.split_cameras[i] and \
							awareness.get("player") == (game.vehicle if i==0 else split.player_two):
						found += 1
		check("split_viewports_each_get_correct_player_specific_warning",found==2,found)
		split.stop_split()
	game.queue_free()
	print("OFFSCREEN VEHICLE AWARENESS: ",
		"PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
