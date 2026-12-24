extends "res://tests/driving_test.gd"
## The prior calibrated pedal force is reproduced by dividing only its raw
## demand by the new constant, with every tire/axle/engine setting unchanged.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const DT:=1.0/120.0
const Coast=preload("res://scripts/world/morrow_coast.gd")
const Powertrain=preload("res://scripts/vehicle/powertrain_dynamics.gd")
class SurfaceFixture:
	extends Node
	var material:="ASPHALT"
	var rain:=0.0
	func surface_at(_p:Vector2)->Dictionary:return Coast.road_contact(material)
	func get_rain_intensity()->float:return rain
var contact:SurfaceFixture

# Independent copy of the pre-assist score formula pins class eligibility.
func prior_rating_score(c:VehicleConfig)->int:
	var curve:=Parts.dyno(c,24)
	var kg:=maxf(1.0,c.mass_kg)
	var boost:=c.nitrous_capacity_seconds/maxf(1.0,c.nitrous_capacity_seconds+c.nitrous_recharge_seconds)
	var power:=float(curve.peak_kw)*(1.0+boost*c.nitrous_torque_fraction)*1000.0/kg
	var grip:=c.tire_grip*c.paved_contact
	var braking:=minf(grip*9.81,c.brake_force_n*(1.0+c.tire_braking_bonus)/kg)
	var launch:=minf(grip*9.81*(1.0+c.launch_grip_bonus),float(curve.peak_nm)*c.gear_ratios[0]*c.final_drive*Powertrain.DRIVE_EFFICIENCY/(c.wheel_radius_m*kg))
	return roundi(power*1.14+launch*3.0+braking*3.4+grip*48.0-32.0*c.auto_shift_duration)

func prior_config(c:VehicleConfig)->VehicleConfig:
	var old:VehicleConfig=c.duplicate(true)
	old.brake_force_n/=1.20
	return old

func stop_trace(cfg:VehicleConfig,pedal:float,material:String="ASPHALT",wet:float=0.0)->Dictionary:
	car.config=cfg.duplicate(true)
	fresh(25.0)
	contact.material=material;contact.rain=wet;car.surface_provider=contact
	# Isolate the same actual controller on a prescribed material, without
	# other vehicles or collision obstacles. step_vehicle keeps axle limits.
	var origin:=car.global_position
	# First near-rest (2.9 km/h), before deliberate reverse-hold starts.
	var speed_after_half:=25.0
	var ticks:=0
	var peak_grip:=0.0
	while ticks<2400:
		car.step_vehicle(DT,Vector4(0.0,pedal,0.0,0.0))
		ticks+=1
		if ticks==60:speed_after_half=car.linear_velocity.length()
		peak_grip=maxf(peak_grip,car.cornering_grip_fraction)
		if car.linear_velocity.length()<.8:break
	return {"metres":origin.distance_to(car.global_position)/20.0,"seconds":ticks*DT,
		"speed_mps_half_sec":speed_after_half,"stopped":car.linear_velocity.length()<.8 and not car.reversing,
		"finite":car.linear_velocity.is_finite(),"peak_grip":peak_grip}

func driving_trace(cfg:VehicleConfig,input:Vector4,start:float)->Vector4:
	car.config=cfg.duplicate(true);fresh(start)
	for i in 180:car.step_vehicle(DT,input)
	return Vector4(car.linear_velocity.x,car.linear_velocity.y,car.rotation,car.yaw_rate)

func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated QA profile required");quit(1);return
	car=Vehicle.instantiate();root.add_child(car);car.set_physics_process(false)
	contact=SurfaceFixture.new();root.add_child(contact)
	await physics_frame
	var roster:=Catalog.all();var errors:Array[String]=[];var upgraded_errors:Array[String]=[];var rating_changes:Array[String]=[]
	for entry in roster:
		var c:=Catalog.make_configuration(entry)
		var old:=prior_config(c)
		if not is_equal_approx(c.service_brake_force_n(),old.service_brake_force_n()*1.2):errors.append(str(entry.id))
		Parts.apply_to_config(c,[Parts.get_part("tires-grip-legendary")]);old=prior_config(c)
		if not is_equal_approx(c.service_brake_force_n(),old.service_brake_force_n()*1.2) or not is_equal_approx(c.service_brake_force_n(),maxf(0,c.brake_force_n)*1.2*1.08):upgraded_errors.append(str(entry.id))
		var stock:=Catalog.make_configuration(entry)
		if int(Parts.rating(stock).score)!=prior_rating_score(stock) or int(Parts.rating(c).score)!=prior_rating_score(c):rating_changes.append(str(entry.id))
	check("all_factory_service_demand_plus_20_percent",roster.size()==256 and errors.is_empty(),errors)
	check("all_legendary_tire_demand_plus_20_percent_once",upgraded_errors.is_empty(),upgraded_errors)
	check("all_stock_and_upgraded_hardware_class_scores_unchanged",rating_changes.is_empty(),rating_changes)
	var z:=VehicleConfig.new();z.brake_force_n=0.0
	check("zero_brake_force_stays_zero",z.service_brake_force_n()==0.0,z.service_brake_force_n())
	for id in ["acura-integra","ford-f150","mclaren-570s","bugatti-chiron"]:
		for upgraded in [false,true]:
			var cfg:=Catalog.make_configuration(Catalog.find_by_id(id))
			if upgraded:Parts.apply_to_config(cfg,[Parts.get_part("tires-grip-legendary")])
			var baseline:=prior_config(cfg)
			var key:String=str(id)+(" upgraded" if upgraded else " stock")
			for pedal in [0.35,1.0]:
				var before:=stop_trace(baseline,pedal);var after:=stop_trace(cfg,pedal)
				check(key+" pedal "+str(pedal)+" stopping",before.stopped and after.stopped and after.finite and after.metres<=before.metres+.05 and after.seconds<=before.seconds+.02 and (pedal==1.0 or after.metres<before.metres*.98),{"before":before,"after":after})
			for material in ["DIRT","GRAVEL","SAND","ASPHALT"]:
				var wet:=.8 if material=="ASPHALT" else 0.0
				var before:=stop_trace(baseline,1.0,material,wet);var after:=stop_trace(cfg,1.0,material,wet)
				check(key+" tire-limited "+material,before.stopped and after.stopped and after.finite and after.metres<=before.metres+.05 and after.seconds<=before.seconds+.02,{"before":before,"after":after})
			for input in [Vector4(0,0,0,0),Vector4(.75,0,0,0),Vector4(.35,0,.65,0),Vector4(.35,0,.85,1)]:
				var before:=driving_trace(baseline,input,20.0);var after:=driving_trace(cfg,input,20.0)
				check(key+" unrelated controls "+str(input),before.is_equal_approx(after),[before,after])
	print("UNIVERSAL SERVICE BRAKE: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
