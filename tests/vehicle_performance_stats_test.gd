extends SceneTree
## Stock catalogue, immutable display anchors and part-sensitive configured
## physics comparisons. No real vehicle speed or timing result is fabricated.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Stats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const StatPanel=preload("res://scripts/ui/vehicle_stat_panel.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const DealerConfig=preload("res://scripts/world/dealership_config.gd")
class ContactFixture extends Node2D:
	var road_name:String="GRAVEL"
	var road_grip:float=.58
	func surface_at(_point:Vector2)->Dictionary:
		return {"name":road_name,"grip":road_grip,"on_road":true}
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures+=1
func physical_trace(car:VehicleController2D,fixture:ContactFixture,config:VehicleConfig,braking:bool)->Vector2:
	car.config=config.duplicate(true)
	car.reset_vehicle(true)
	car.position=Vector2(-9000,0)
	car.surface_provider=fixture
	car.linear_velocity=Vector2.UP*15.0 if braking else Vector2.ZERO
	var maximum_traction:=0.0
	for i in 120:
		car.step_vehicle(1.0/120.0,Vector4(0,1,0,0) if braking else Vector4(1,0,0,0))
		maximum_traction=maxf(maximum_traction,car.traction_limit_n/config.mass_kg)
		if braking and car.linear_velocity.length()<.1:break
	return Vector2(car.linear_velocity.length(),maximum_traction)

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
	check("all_259_cars_with_six_finite_deterministic_fixed_scale_ratings",roster.size()==259 and valid,roster.size())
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
	# Distinguish road-focused AWD performance from real loose-surface hardware.
	var bronco:=Catalog.make_configuration(Catalog.find_by_id("ford-bronco"))
	var urus:=Catalog.make_configuration(Catalog.find_by_id("lamborghini-urus"))
	var jimmy:=Catalog.make_configuration(Catalog.find_by_id("gmc-jimmy"))
	var wrangler:=Catalog.make_configuration(Catalog.find_by_id("jeep-wrangler"))
	check("factory_trail_and_luxury_awd_are_not_one_contact_profile",bronco.gravel_contact>urus.gravel_contact and bronco.dirt_contact>urus.dirt_contact and bronco.sand_contact>urus.sand_contact)
	check("true_offroad_stock_rating_beats_street_super_suv_and_hypercar",Stats.measure(bronco).ratings.offroad>Stats.measure(urus).ratings.offroad and Stats.measure(wrangler).ratings.offroad>chiron.ratings.offroad)
	check("individual_trail_suvs_have_distinct_stock_ratings",Stats.measure(jimmy).ratings.offroad!=Stats.measure(wrangler).ratings.offroad)
	var paved_preserved:=true
	for entry in roster:
		var configured:=Catalog.make_configuration(entry)
		paved_preserved=paved_preserved and is_equal_approx(configured.paved_contact,1.0) and is_equal_approx(configured.tire_grip,float(entry.tire_grip))
	check("stock_surface_tuning_keeps_dry_paved_contact_and_hardware",paved_preserved)
	for kind in ["gravel","dirt","sand"]:
		var tuned:=Catalog.make_configuration(Catalog.find_by_id("ford-bronco"))
		var installed:Array[Dictionary]=[Parts.get_part("tires-"+kind+"-legendary"),Parts.get_part("suspension-"+kind+"-legendary")]
		Parts.apply_to_config(tuned,installed)
		var factory_stats:=Stats.measure(bronco)
		var tuned_stats:=Stats.measure(tuned)
		check("surface_specialist_improves_real_contact_and_rating_"+kind,float(tuned_stats[kind+"_grip"])>float(factory_stats[kind+"_grip"]) and tuned_stats.ratings.offroad>factory_stats.ratings.offroad and tuned_stats.dry_grip<=factory_stats.dry_grip+.00001,[factory_stats.ratings.offroad,tuned_stats.ratings.offroad])
		check("loose_surface_contact_stays_bounded_"+kind,tuned.effective_surface_grip(kind.to_upper(),.58)<=1.0)
	# A fixed dry contact fixture supplies the same base coefficients as the
	# published map; the real 120Hz controller applies actual tire force.
	var fixture:=ContactFixture.new()
	root.add_child(fixture)
	var physical_car:=preload("res://scenes/vehicle.tscn").instantiate() as VehicleController2D
	root.add_child(physical_car);physical_car.set_physics_process(false)
	var neutral_stock:=bronco.duplicate(true) as VehicleConfig
	neutral_stock.gravel_contact=1.0;neutral_stock.dirt_contact=1.0;neutral_stock.sand_contact=1.0
	for surface in ["GRAVEL","DIRT","SAND","ASPHALT"]:
		fixture.road_name=surface
		fixture.road_grip=float({"GRAVEL":.58,"DIRT":.48,"SAND":.40,"ASPHALT":1.0}[surface])
		var old_launch:=physical_trace(physical_car,fixture,neutral_stock,false)
		var new_launch:=physical_trace(physical_car,fixture,bronco,false)
		var old_brake:=physical_trace(physical_car,fixture,neutral_stock,true)
		var new_brake:=physical_trace(physical_car,fixture,bronco,true)
		if surface=="ASPHALT":
			check("paved_stock_dynamics_unchanged",old_launch.is_equal_approx(new_launch) and old_brake.is_equal_approx(new_brake));continue
		var fitted_contact:=bronco.duplicate(true) as VehicleConfig
		var matched:Array[Dictionary]=[Parts.get_part("tires-"+surface.to_lower()+"-legendary"),Parts.get_part("suspension-"+surface.to_lower()+"-legendary")]
		Parts.apply_to_config(fitted_contact,matched)
		var fitted_launch:=physical_trace(physical_car,fixture,fitted_contact,false)
		var fitted_brake:=physical_trace(physical_car,fixture,fitted_contact,true)
		check("loose_factory_and_fitted_controller_traction_"+surface,new_launch.y>old_launch.y and fitted_launch.y>new_launch.y and new_launch.x>old_launch.x and fitted_launch.x>new_launch.x,[old_launch,new_launch,fitted_launch])
		check("loose_factory_and_fitted_controller_braking_"+surface,new_brake.x<old_brake.x and fitted_brake.x<new_brake.x,[old_brake,new_brake,fitted_brake])
	physical_car.free();fixture.free()
	var specialist_shop:Dictionary={"inventory_mode":"manual","inventory":["audi-sport-quattro-s1","ariel-nomad"]}
	var other_shop:Dictionary={"inventory_mode":"manual","inventory":["audi-sport-quattro-s1"]}
	var rally_signatures:Dictionary={}
	for id in DealerConfig.NEW_RALLY_STOCK:
		var entry:=Catalog.find_by_id(id)
		check("unique_rally_car_available_"+id,not entry.is_empty() and DealerConfig.sells(specialist_shop,id) and not DealerConfig.sells(other_shop,id))
		if entry.is_empty():continue
		var configured:=Catalog.make_configuration(entry)
		var modeled:=Stats.measure(configured)
		check("rally_build_has_short_gearing_and_real_contact_"+id,bool(entry.rally_build) and configured.final_drive>=4.6 and configured.drivetrain==VehicleConfig.Drivetrain.AWD and modeled.ratings.offroad>Stats.measure(urus).ratings.offroad)
		rally_signatures["%f/%f/%f"%[configured.engine_power_kw,configured.mass_kg,configured.final_drive]]=true
	check("three_distinct_rally_builds_and_manual_roster_preserved",rally_signatures.size()==3 and specialist_shop.inventory.size()==2 and DealerConfig.manual_inventory(specialist_shop).size()==5)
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
