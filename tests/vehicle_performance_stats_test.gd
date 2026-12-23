extends SceneTree
## Stock catalogue, immutable display anchors and part-sensitive configured
## physics comparisons. No real vehicle speed or timing result is fabricated.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Stats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const StatPanel=preload("res://scripts/ui/vehicle_stat_panel.gd")
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures+=1
func _run()->void:
	var roster:=Catalog.all()
	var distinct:Dictionary={}
	for key in Stats.KEYS:distinct[key]={}
	var valid:=true
	var numeric:=true
	var cases:=true
	for entry in roster:
		var c:=Catalog.make_configuration(entry)
		var before:=c.engine_power_kw
		var s:=Stats.stock(entry)
		var direct:=Stats.measure(c)
		valid=valid and s.ratings.size()==6 and direct==s and c.engine_power_kw==before
		for key in Stats.KEYS:
			var value:=float(s.ratings[key])
			valid=valid and is_finite(value) and value>=1.0 and value<=10.0 and absf(value*10.0-roundf(value*10.0))<.00001
			distinct[key][value]=true
		numeric=numeric and is_equal_approx(s.power_hp,float(entry.power_kw)*1.341022) and is_equal_approx(s.torque_nm,float(entry.torque_nm))
		numeric=numeric and is_equal_approx(s.torque_lbft,float(entry.torque_nm)*.737562) and is_equal_approx(s.mass_kg,float(entry.mass_kg))
		numeric=numeric and is_equal_approx(s.mass_lb,float(entry.mass_kg)*2.2046226218) and is_equal_approx(s.tire_grip,float(entry.tire_grip))
		cases=cases and float(s.modeled_speed_mps)>0.0 and is_finite(float(s.mean_accel_mps2))
	check("all_256_cars_with_six_finite_deterministic_fixed_scale_ratings",roster.size()==256 and valid,roster.size())
	check("all_catalog_real_configured_crank_mass_and_grip_units",numeric)
	check("modeled_speed_and_acceleration_are_finite",cases)
	for key in Stats.KEYS:
		check("meaningful_catalog_differentiation_"+key,distinct[key].size()>=5,distinct[key].size())
	var fiesta:=Catalog.make_configuration(Catalog.find_by_id("ford-fiesta"))
	var base:=Stats.measure(fiesta)
	var upgraded:=fiesta.duplicate(true) as VehicleConfig
	upgraded.engine_power_kw*=1.6;upgraded.engine_torque_nm*=1.6
	var more:=Stats.measure(upgraded)
	check("more_configured_power_torque_improves_speed_and_acceleration",more.ratings.speed>base.ratings.speed and more.ratings.acceleration>base.ratings.acceleration,[base.ratings,more.ratings])
	upgraded=fiesta.duplicate(true) as VehicleConfig
	upgraded.mass_kg*=.75
	more=Stats.measure(upgraded)
	check("weight_high_rating_means_lighter",more.ratings.weight>base.ratings.weight and more.mass_kg<base.mass_kg)
	upgraded=fiesta.duplicate(true) as VehicleConfig
	upgraded.tire_grip+=.2
	more=Stats.measure(upgraded)
	check("real_tire_grip_monotonically_improves_grip",more.ratings.grip>base.ratings.grip and more.tire_grip>base.tire_grip)
	upgraded=fiesta.duplicate(true) as VehicleConfig
	upgraded.gravel_contact=1.3;upgraded.dirt_contact=1.3;upgraded.sand_contact=1.3
	more=Stats.measure(upgraded)
	check("offroad_equipment_improves_loose_surface_rating",more.ratings.offroad>base.ratings.offroad and more.ratings.grip==base.ratings.grip)
	upgraded=fiesta.duplicate(true) as VehicleConfig
	upgraded.handbrake_rotation_boost+=.35;upgraded.drift_control+=.15;upgraded.countersteer_assist+=.2
	more=Stats.measure(upgraded)
	check("slide_and_countersteer_upgrades_improve_drift",more.ratings.drift>base.ratings.drift)
	check("factory_cache_not_reinterpreted_after_tuned_read",Stats.stock(Catalog.find_by_id("ford-fiesta"))==base)
	var chiron:=Stats.stock(Catalog.find_by_id("bugatti-chiron"))
	check("hypercar_speed_rating_exceeds_starter",chiron.ratings.speed>base.ratings.speed,[base.ratings.speed,chiron.ratings.speed])
	var panel=StatPanel.new()
	panel.configure(true,true)
	root.add_child(panel)
	panel.size=Vector2(230,145)
	panel.show_stats(base,"STOCK")
	await process_frame
	var labels_ok:=true
	for key in Stats.KEYS:
		var value:Label=panel.find_child("Rating_"+key,true,false)
		var bar:ProgressBar=panel.find_child("Bar_"+key,true,false)
		labels_ok=labels_ok and value!=null and bar!=null and value.text=="%.1f"%base.ratings[key] and is_equal_approx(bar.value,float(base.ratings[key]))
	check("shared_panel_six_numeric_values_and_matching_bars",labels_ok)
	check("units_and_basis_clear",panel.get_node("PhysicalNumbers").text.contains("HP") and panel.get_node("PhysicalNumbers").text.contains("Nm") and panel.get_node("PhysicalNumbers").text.contains("kg") and panel.get_node("PhysicalNumbers").text.contains("μ") and panel.get_node("RatingBasis").text.contains("LIGHTER"))
	panel.queue_free()
	quit(1 if failures>0 else 0)
