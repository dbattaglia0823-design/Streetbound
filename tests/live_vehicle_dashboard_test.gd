extends SceneTree
## Exercise real physics-backed instruments and layout in Testing Map,
## including boost-equipped and naturally aspirated model swaps.
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Imperial = preload("res://scripts/ui/imperial_units.gd")
const DashboardScript = preload("res://scripts/ui/vehicle_dashboard.gd")
var failures: Array[String] = []


class TimingFixture extends Node2D:
	var state: String="idle"
	var elapsed: float=0.0
	var progress_m: float=0.0
	var countdown: float=0.0

func _initialize() -> void:
	call_deferred("run")


func check(name: String, passed: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if passed else "FAIL",name,detail])
	if not passed:
		failures.append(name)


# On Godot 4.4's headless fallback font, Label.get_rect() can report
# three times the font height while the glyph ink remains around one em.
# Compare conservative drawn single-line text regions, not font line metrics.
func _text_ink_rect(item: Label) -> Rect2:
	var approximate_line_height := float(item.get_theme_font_size("font_size")) * 1.42
	return Rect2(item.position,Vector2(item.size.x,
		minf(item.size.y,approximate_line_height)))


func run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var car: VehicleController2D = game.vehicle
	car.set_physics_process(false)
	var hud: CanvasLayer
	for child in game.get_children():
		if child is CanvasLayer and child.get_script() == load(
				"res://scripts/ui/driving_hud.gd"):
			hud = child
	check("driving_hud_present",hud != null)
	if hud == null:
		quit(1)
		return
	var dash: Control = hud.dashboard
	check("dashboard_created_as_bottom_corner_cluster",dash != null and \
		dash.name == "LiveVehicleDashboard")
	check("speed_and_gear_labels_are_live_dashboard_controls",
		hud.speed_label == dash.speed_label and hud.gear_label == dash.gear_label)
	var hud_panels := 0
	for child in hud.get_children():
		if child is PanelContainer:
			hud_panels += 1
	check("f1_tuning_panel_removed", hud_panels == 0 and
		not InputMap.has_action("tuning"))
	var viewport_size := dash.get_viewport_rect().size
	check("dash_fits_inside_visible_game_window",
		dash.position.x >= 0.0 and dash.position.y >= 0.0 and \
		dash.position.x + dash.size.x * dash.scale.x <= viewport_size.x + 1.0 and \
		dash.position.y + dash.size.y * dash.scale.y <= viewport_size.y + 1.0)
	check("dashboard_is_substantially_smaller", dash.size.x <= 438.0 and
		dash.size.y <= 116.0, dash.size)
	check("resource_gauges_integrated_into_dashboard",dash.resources_available and dash.engine_label.visible and dash.fuel_label.visible and game.vehicle_damage_service.gauges==dash)
	check("no_idle_status_cards",not game.police_pursuit.pursuit_panel.visible and not game.driving_contracts.contract_panel.visible)
	var service: CanvasLayer = game.vehicle_damage_service
	var health_before: float = service.damage.integrity
	service.damage.integrity = 20.0
	service._update_gauges()
	check("dashboard_health_reads_real_condition",is_equal_approx(float(dash.engine_fraction),0.2) and dash.engine_label.text=="20%" and dash.diagnostic_resources.contains("HP"))
	service.damage.integrity = health_before
	var fuel_before:float=service.fuel.remaining
	service.fuel.remaining=service.fuel.capacity*.78
	service._update_gauges()
	check("fuel_ring_uses_real_service_fraction",dash.fuel_label.text=="78%" and is_equal_approx(float(dash.fuel_fraction),.78))
	service.fuel.remaining=fuel_before
	service._update_gauges()
	var police: Node2D = game.police_pursuit
	police.wanted_level=3
	police.phase="search"
	police._process(0.0)
	check("wanted_card_shows_stars_and_search_meter",police.pursuit_panel.visible and police.wanted_stars.text=="★★★☆☆" and police.pursuit_meter.visible)
	police.wanted_level=0
	police.phase="clear"
	police._process(0.0)
	check("wanted_card_hides_when_clear",not police.pursuit_panel.visible)
	var contracts: Node2D = game.driving_contracts
	contracts.active={"name":"Test contract","properties":{"contract_kind":"courier"}}
	contracts.destination={"x":100.0,"y":100.0}
	contracts.remaining_seconds=60.0
	contracts.initial_seconds=120.0
	contracts._process(0.0)
	check("active_contract_shows_objective_and_deadline",contracts.contract_panel.visible and contracts.contract_title.text=="TEST CONTRACT" and is_equal_approx(float(contracts.deadline_bar.value),50.0))
	contracts.active.clear()
	contracts.destination.clear()
	contracts.notice_seconds=0.0
	contracts._process(0.0)
	check("contract_panel_hides_when_inactive",not contracts.contract_panel.visible)
	check("segmented_tachometer_keeps_only_one_visible_rpm_display",
		dash.rpm_bar != null and not dash.rpm_bar.visible)
	var labels: Array[Label] = []
	for child in dash.get_children():
		if child is Label and child.visible:
			labels.append(child as Label)
	var collisions: Array[String] = []
	for i in labels.size():
		for j in range(i+1,labels.size()):
			if _text_ink_rect(labels[i]).intersects(_text_ink_rect(labels[j])):
				collisions.append("%s %s / %s %s" % [labels[i].text,
					_text_ink_rect(labels[i]),labels[j].text,
					_text_ink_rect(labels[j])])
	check("dashboard_label_rects_never_overlap",collisions.is_empty(),collisions)
	var inflated_font_rows_top_aligned := true
	for label in labels:
		if label.size.y > float(label.get_theme_font_size("font_size")) * 2.0:
			inflated_font_rows_top_aligned = inflated_font_rows_top_aligned and \
				label.vertical_alignment == VERTICAL_ALIGNMENT_TOP
	check("oversized_headless_font_controls_keep_text_in_its_row",
		inflated_font_rows_top_aligned)
	var tracks:Array[Rect2]=[DashboardScript.RPM_STRIP]
	var clear_tracks:=Rect2(Vector2.ZERO,dash.size).encloses(tracks[0])
	for item in labels:
		if item==dash.speed_label:continue # slanted speed glyph box ends at y76, bar y80
		clear_tracks=clear_tracks and not _text_ink_rect(item).intersects(tracks[0])
	check("segmented_rpm_strip_below_speed_avoids_other_text",clear_tracks,tracks)
	check("primary_dashboard_omits_nonessential_telemetry",not dash.diagnostics_panel.visible and not dash.model_label.visible and not dash.throttle_value.visible and not dash.brake_value.visible and not dash.tire_value.visible and dash.boost_meter.visible==dash.boost_visible and not dash.nitrous_meter.visible)
	var evt:=InputEventKey.new();evt.physical_keycode=KEY_F8;evt.pressed=true
	dash._unhandled_key_input(evt)
	check("F8_restores_optional_telemetry",dash.diagnostics_requested and dash.diagnostics_panel.visible)
	dash._unhandled_key_input(evt)
	check("F8_closes_optional_telemetry",not dash.diagnostics_requested and not dash.diagnostics_panel.visible)
	var smaller_windows_fit := true
	for sample in [Vector2(2048,1113),Vector2(1440,900),Vector2(1280,800),Vector2(960,540),Vector2(640,360),Vector2(360,240)]:
		var scale_factor: float = dash._layout_factor_for(sample)
		smaller_windows_fit = smaller_windows_fit and \
			16.0+dash.size.x*scale_factor <= sample.x and \
			dash.size.y*scale_factor+20.0 <= sample.y
	check("compact_dashboard_remains_inside_smaller_viewports",smaller_windows_fit)
	car.linear_velocity = Vector2.UP * 30.0
	car.longitudinal_speed = 30.0
	car.lateral_speed = 2.3
	car.transmission.rpm = 6700.0
	car.transmission.gear = 3
	car.transmission.automatic = false
	car.throttle = 0.72
	car.brake = 0.25
	car.wheel_spin = 0.24
	car.slip_angle = deg_to_rad(15.0)
	hud._process(0.0)
	var initial_draws:int=dash.meter_redraw_requests
	for _repeat in 120:hud._process(0.0)
	check("unchanged_instrument_meter_geometry_never_requeues_redraw",
		dash.meter_redraw_requests==initial_draws)
	car.transmission.rpm=3000.0
	hud._process(0.0)
	check("changed_instrument_meter_geometry_requeues_without_latency",
		dash.meter_redraw_requests==initial_draws+1)
	car.transmission.rpm=6700.0
	hud._process(0.0)
	check("dash_reads_actual_mph",
		dash.speed_label.text == str(roundi(Imperial.speed_mph(30.0))))
	check("dash_reads_actual_rpm_and_shift_lights",
		dash.rpm_label.text == "6700 RPM" and \
		absf(dash.rpm_bar.value - 6700.0 / car.config.redline_rpm * 100.0) < 0.1)
	var main_geometry:=[dash.position,dash.size,dash.scale,dash.speed_label.position,dash.speed_unit_label.position,dash.gear_label.position,dash.rpm_label.position,dash.fuel_label.position,dash.engine_label.position]
	var stock_capacity: float=car.config.nitrous_capacity_seconds
	var stock_fuel: float=car.nitrous_fuel_seconds
	car.config.nitrous_capacity_seconds=10.0
	car.nitrous_fuel_seconds=4.0
	car.nitrous_requested=true
	hud._process(0.0)
	check("digital_nitrous_meter_reads_actual_remaining_tank",dash.nitrous_meter.visible and dash.nitrous_meter_label.text=="N2O 40%" and is_equal_approx(float(dash.nitrous_meter.value),.4) and is_equal_approx(float(dash.nitrous_fraction),.4))
	check("dual_aux_bars_fit_original_row_without_overlap",DashboardScript.AUX_ROW.encloses(dash.boost_meter.get_rect()) and DashboardScript.AUX_ROW.encloses(dash.nitrous_meter.get_rect()) and not dash.boost_meter.get_rect().intersects(dash.nitrous_meter.get_rect()))
	check("auxiliary_gauges_do_not_move_primary_cluster",main_geometry==[dash.position,dash.size,dash.scale,dash.speed_label.position,dash.speed_unit_label.position,dash.gear_label.position,dash.rpm_label.position,dash.fuel_label.position,dash.engine_label.position])
	var primary_redraws:int=dash.meter_redraw_requests
	car.nitrous_fuel_seconds=10.0;hud._process(0.0)
	check("full_nitrous_reserve_matches_actual_tank",dash.nitrous_meter.value==1.0 and dash.nitrous_meter_label.text=="N2O 100%")
	check("reserve_changes_do_not_redraw_primary_geometry",dash.meter_redraw_requests==primary_redraws)
	car.nitrous_requested=false;car.nitrous_fuel_seconds=0.0;hud._process(0.0)
	check("depleted_nitrous_still_visible_at_zero",dash.nitrous_meter.visible and dash.nitrous_meter.value==0.0 and dash.nitrous_meter_label.text=="N2O 0%")
	car.config.nitrous_capacity_seconds=0.0
	hud._process(0.0)
	check("digital_nitrous_meter_hidden_without_installed_tank",not dash.nitrous_meter.visible and not dash.nitrous_meter_label.visible)
	car.config.nitrous_capacity_seconds=stock_capacity
	car.nitrous_fuel_seconds=stock_fuel
	car.nitrous_requested=false
	hud._process(0.0)
	# Three-digit speed has independent label bounds and no overlaps.
	car.linear_velocity=Vector2.UP*55.0;hud._process(0.0)
	check("three_digit_speed_and_unit_do_not_overlap",dash.speed_label.text==str(roundi(Imperial.speed_mph(55.0))) and dash.speed_label.get_rect().end.x<=dash.speed_unit_label.position.x and dash.speed_unit_label.get_rect().end.x<=dash.gear_label.position.x)
	car.linear_velocity=Vector2.UP*30.0;hud._process(0.0)
	var prev_id:String=service.current_car_id
	var ev:Dictionary=Catalog.find_by_id("porsche-taycan")
	check("real_electric_reference_equips",Catalog.select(car,ev))
	service.current_car_id=str(ev.id);service._configure_active_car();service.fuel.remaining=service.fuel.capacity*.64;service._update_gauges();hud._process(0.0)
	check("electric_charge_ring_reads_actual_service",service.fuel.electric and dash.electric and dash.fuel_label.text=="64%" and dash.diagnostic_resources.contains("CHARGE 64%"))
	service.current_car_id=prev_id
	Catalog.select(car,Catalog.find_by_id(prev_id));service._configure_active_car();service._update_gauges()
	car.transmission.gear=3;car.transmission.automatic=false;car.throttle=.72;car.brake=.25;car.wheel_spin=.24;car.slip_angle=deg_to_rad(15.0);hud._process(0.0)
	check("dash_reads_manual_gear",
		dash.gear_label.text == "3" and dash.mode_label.text == "MAN")
	check("dash_reads_throttle_and_brake",
		dash.throttle_value.text == "72%" and dash.brake_value.text == "25%")
	check("dash_warns_on_actual_wheelspin_and_slip",
		dash.tire_value.text.contains("24%") and \
		dash.tire_value.text.contains("15°"))
	check("engine_stats_come_from_current_car",
		dash.model_label.text.contains("HP") and \
		dash.model_label.text.contains("LB-FT"))
	check("dashboard_displays_model_stats_without_f1",
		dash.model_label.text.contains("HP") and
		dash.model_label.text.contains("LB-FT"))
	var na: Dictionary = Catalog.find_by_id("ford-mustang")
	check("ordinary_stock_engine_has_no_turbo_calibration",
		float(na.get("boost_max_psi",0.0)) == 0.0)
	# The new RS3 starter has a turbo. Switch explicitly to the naturally
	# aspirated 2024 Mustang GT before asserting LOAD-only instruments.
	check("naturally_aspirated_reference_car_equips",Catalog.select(car,na))
	hud.on_vehicle_selected(na)
	hud._process(0.0)
	check("boost_hides_for_naturally_aspirated_engine",
		not bool(dash.boost_visible) and dash.boost_label.text == "LOAD")
	var same_config:=car.config
	car.config.boost_max_psi=10.0;car.config.boost_type="supercharger";car.boost_psi=0.0;hud._process(0.0)
	check("in_place_induction_upgrade_immediately_shows_empty_gauge",car.config==same_config and dash.boost_meter.visible and dash.boost_meter.value==0.0)
	car.boost_psi=10.0;hud._process(0.0)
	check("full_charge_fills_pressure_meter",dash.boost_meter.value==1.0)
	car.config.boost_max_psi=0.0;car.config.boost_type="none";car.boost_psi=0.0;hud._process(0.0)
	check("in_place_induction_removal_hides_pressure_meter",car.config==same_config and not dash.boost_meter.visible)
	# Test the actual pressure model using an isolated, unobstructed car.
	var stand: VehicleController2D = load("res://scenes/vehicle.tscn").instantiate()
	root.add_child(stand)
	stand.set_physics_process(false)
	stand.external_input = true
	var boosted: Dictionary = Catalog.find_by_id("bmw-m3")
	check("turbo_model_has_positive_calibration",
		float(boosted.get("boost_max_psi",0.0)) > 0.0)
	check("turbo_model_can_be_equipped",Catalog.select(stand,boosted))
	stand.linear_velocity = Vector2.UP * 20.0
	for i in range(35):
		stand.step_vehicle(0.025,Vector4(1.0,0.0,0.0,0.0))
	check("boost_grows_under_load",
		stand.boost_psi > 1.0 and stand.boost_psi <= stand.config.boost_max_psi + 0.01,
		stand.boost_psi)
	var stand_dash:Control=DashboardScript.new()
	stand_dash.vehicle=stand
	root.add_child(stand_dash)
	stand_dash.set_process(false)
	stand_dash._process(0.0)
	check("physical_turbo_meter_builds_with_actual_pressure",stand_dash.boost_meter.visible and is_equal_approx(float(stand_dash.boost_meter.value),stand.boost_psi/stand.config.boost_max_psi))
	var loaded_boost := stand.boost_psi
	for i in range(25):
		stand.step_vehicle(0.025,Vector4.ZERO)
	check("boost_bleeds_off_after_throttle_lift",
		stand.boost_psi < loaded_boost * 0.25,stand.boost_psi)
	stand_dash._process(0.0)
	check("physical_turbo_meter_falls_on_lift",stand_dash.boost_meter.value<loaded_boost/stand.config.boost_max_psi*.25)
	stand.config.nitrous_capacity_seconds=4.0;stand.config.nitrous_recharge_seconds=8.0;stand.nitrous_fuel_seconds=0.0
	for i in 40:stand.step_vehicle(.025,Vector4.ZERO)
	stand_dash._process(0.0)
	var reserve_before:float=stand.nitrous_fuel_seconds
	check("actual_nitrous_recharge_fills_reserve_meter",reserve_before>0.0 and stand_dash.nitrous_meter.visible and is_equal_approx(float(stand_dash.nitrous_meter.value),reserve_before/4.0))
	stand.nitrous_requested=true;stand.transmission.shift_timer=0.0;stand.linear_velocity=Vector2.UP*20.0
	stand.step_vehicle(.025,Vector4(1.0,0.0,0.0,0.0))
	stand_dash._process(0.0)
	check("actual_nitrous_use_drains_reserve_meter",stand.nitrous_active and stand.nitrous_fuel_seconds<reserve_before and is_equal_approx(float(stand_dash.nitrous_meter.value),stand.nitrous_fuel_seconds/4.0))
	check("active_nitrous_uses_distinct_fill",stand_dash.nitrous_meter.get_theme_stylebox("fill").bg_color==DashboardScript.LIGHT)
	stand.nitrous_requested=false
	stand.step_vehicle(.025,Vector4.ZERO);stand_dash._process(0.0)
	check("released_nitrous_restores_recharging_fill",not stand.nitrous_active and stand_dash.nitrous_meter.get_theme_stylebox("fill").bg_color==DashboardScript.CYAN)
	check("stock_supercharger_equips",Catalog.select(stand,Catalog.find_by_id("chevrolet-camaro-zl1")) and stand.config.boost_type=="supercharger")
	stand.linear_velocity=Vector2.UP*20.0
	for i in 35:stand.step_vehicle(.025,Vector4(1.0,0.0,0.0,0.0))
	stand_dash._process(0.0)
	check("actual_supercharger_pressure_fills_same_gauge",stand.boost_psi>0.0 and stand_dash.boost_meter.visible and is_equal_approx(float(stand_dash.boost_meter.value),stand.boost_psi/stand.config.boost_max_psi))
	stand_dash.queue_free()
	# Validate a real equipped turbo car displays its actual live reading.
	check("catalog_selects_turbo_car_into_live_hud",
		Catalog.select(car,boosted))
	hud.on_vehicle_selected(boosted)
	car.boost_psi = 9.2
	car.throttle = 0.65
	hud._process(0.0)
	check("turbo_instruments_enabled_after_car_swap",
		dash.boost_visible and dash.boost_label.text == "BOOST" and \
		dash.boost_value.text == "9.2 PSI" and dash.boost_meter.visible and is_equal_approx(float(dash.boost_meter.value),9.2/car.config.boost_max_psi))
	check("boost_follows_physical_charge_pressure",
		absf(dash.boost_fraction - 9.2 / car.config.boost_max_psi) < 0.001)
	check("switching_back_clears_optional_turbo_gauge",
		Catalog.select(car,na))
	hud.on_vehicle_selected(na)
	hud._process(0.0)
	check("non_turbo_does_not_retain_old_boost",
		not dash.boost_visible and not dash.boost_meter.visible and not dash.boost_meter_label.visible and car.boost_psi == 0.0 and \
		dash.boost_label.text == "LOAD")
	car.reversing = true
	car.transmission.automatic = true
	hud._process(0.0)
	check("reverse_gear_is_identified",dash.gear_label.text == "R" and \
		dash.mode_label.text == "AUTO")
	# Existing race coordinator is the source of timing and distance.
	var race:=TimingFixture.new()
	game.add_child(race)
	hud.race=race
	dash.race=race
	race.set_physics_process(false)
	race.state = "running"
	race.elapsed = 9.5
	race.progress_m = 184.0
	hud._process(0.0)
	check("dashboard_timing_reads_real_quarter_mile_state",
		dash.timing_flash.visible and dash.race_value.text.contains("9.50 s") and \
		dash.race_value.text.contains("184 m"))
	race.state = "results"
	race.elapsed = 12.345
	hud._process(0.0)
	check("finished_race_stays_on_instrument_cluster",
		dash.timing_flash.visible and dash.race_value.text.contains("FINISH") and \
		dash.race_value.text.contains("12.35"))
	print("LIVE DRIVING DASHBOARD: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
