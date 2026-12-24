extends SceneTree
## Actual controller telemetry on identical asphalt, fixed 120 Hz controls.
## No generated audio, no timing based on rendered frame rate.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Stats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const Ownership=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Progress=preload("res://scripts/vehicle/race_progression.gd")
const Mixer=preload("res://scripts/audio/vehicle_audio.gd")
const OnlineWorld=preload("res://scripts/network/online_world.gd")
const Induction=preload("res://scripts/vehicle/forced_induction.gd")
const BLOWER:="supercharger-roots-rare"
const PEAK:="turbo-peak-boost-rare"
const Vehicle=preload("res://scenes/vehicle.tscn")
const DT:=1.0/120.0
const MODEL:="ford-mustang"
var car:VehicleController2D
var failures:Array[String]=[]
func _initialize()->void:
	call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
func fresh(part:String="",model:String=MODEL)->VehicleConfig:
	var c:=Catalog.make_configuration(Catalog.find_by_id(model))
	if not part.is_empty():
		var p:Array[Dictionary]=[Parts.get_part(part)]
		Parts.apply_to_config(c,p)
	return c
func measure(cfg:VehicleConfig,initial:float,gear:int)->Dictionary:
	car.config=cfg.duplicate(true)
	car.reset_vehicle()
	car.position=Vector2(-8000,0)
	car.surface_provider=null
	car.transmission.automatic=false
	car.transmission.gear=gear
	car.linear_velocity=Vector2.UP*initial
	# Coast to settle actual coupled rpm, then request load without changing velocity.
	for i in 24:
		car.step_vehicle(DT,Vector4.ZERO)
	var traces:Dictionary={}
	var max_boost:=0.0
	var finite:=true
	for i in 240:
		car.step_vehicle(DT,Vector4(1,0,0,0))
		max_boost=maxf(max_boost,car.boost_psi)
		finite=finite and car.linear_velocity.is_finite() and is_finite(car.engine_wheel_force_n) and car.boost_psi>=0.0 and car.boost_psi<=cfg.boost_max_psi+.00001
		if i in [0,5,11,23,59,119,239]:
			traces[str(i+1)]=[car.transmission.rpm,car.boost_psi,car.engine_wheel_force_n,car.linear_velocity.length(),car.delivered_wheel_force_n]
	var before_lift:=car.boost_psi
	for i in 120:
		car.step_vehicle(DT,Vector4.ZERO)
		if i in [11,59,119]:traces["lift"+str(i+1)]=[car.transmission.rpm,car.boost_psi,car.engine_wheel_force_n,car.linear_velocity.length(),car.delivered_wheel_force_n]
	return {"traces":traces,"max":max_boost,"before_lift":before_lift,"after_lift":car.boost_psi,"finite":finite}
func real_pressure_audio_routing(cfg:VehicleConfig,expected:String)->void:
	car.config=cfg.duplicate(true)
	car.reset_vehicle()
	car.position=Vector2(-8000,0)
	car.surface_provider=null
	car.transmission.automatic=false
	car.transmission.gear=2
	car.linear_velocity=Vector2.UP*12
	var mixer:=Mixer.new()
	mixer.vehicle=car
	mixer._induction=mixer._induction_kind(car.config)
	check(expected+"_routing_uses_actual_hardware",mixer._induction==expected)
	for i in 360:
		car.step_vehicle(DT,Vector4(1,0,0,0) if i<240 else Vector4.ZERO)
		# The same tracking seam and last-frame telemetry order as _process.
		mixer._track_pressure(car.config,car.throttle,car.boost_psi)
		mixer._last_throttle=car.throttle
		mixer._last_boost=car.boost_psi
	var events:=1 if expected=="turbo" else 0
	check(expected+"_actual_throttle_lift_routed_only_for_turbo",mixer.induction_release_events==events and mixer.flutters_played==0 and mixer.releases_played==0,mixer.induction_release_events)
	# Never enter the mixer's _ready (legacy unrelated audio setup); no
	# induction clips are attached, so this test performs no playback.
	for voice in [mixer.engine,mixer.low,mixer.mid,mixer.high,mixer.coast_idle,mixer.coast_low,mixer.coast_mid,mixer.coast_high,mixer.intake,mixer.turbo,mixer.gear_whine,mixer.wind,mixer.road,mixer.driveline,mixer.recorded_texture,mixer.electric_drive,mixer.nitrous_rush,mixer.tires,mixer.scrub,mixer.shift,mixer.blowoff,mixer.flutter,mixer.pop,mixer.impact,mixer.ignition,mixer.shutdown,mixer.downshift,mixer.limiter,mixer.curb]:
		voice.free()
	mixer.free()
func config_same(a:VehicleConfig,b:VehicleConfig)->bool:
	return a.boost_type==b.boost_type and a.audio_induction==b.audio_induction and is_equal_approx(a.boost_max_psi,b.boost_max_psi) and is_equal_approx(a.boost_spool_seconds,b.boost_spool_seconds) and is_equal_approx(a.engine_power_kw,b.engine_power_kw) and is_equal_approx(a.engine_torque_nm,b.engine_torque_nm) and is_equal_approx(a.mass_kg,b.mass_kg)
func persistence_and_online()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	var user_dir:=OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower()
	var isolated:=not profile.is_empty() and user_dir.begins_with(profile+"/")
	check("isolated_career_for_real_save",isolated,user_dir)
	if not isolated:return
	var career:=Ownership.new(true)
	check("empty_test_career",career.upgrade_inventory.is_empty())
	if not career.upgrade_inventory.is_empty():return
	var id:=career.active_id
	career.car_xp[id]=Progress.car_threshold(30)
	career.upgrade_inventory.append({"uid":"up-1","template":PEAK})
	career.upgrade_inventory.append(Parts.make_item(BLOWER,"up-2","induction-comparison-roll"))
	career.next_part_uid=3
	check("legacy_turbo_installs",career.install_part(id,"up-1")=="installed")
	check("supercharger_replaces_turbo",career.install_part(id,"up-2")=="installed" and career.installed_templates(id).size()==1 and career.equipped_uid(id,"turbo")=="up-2")
	var restored:=Ownership.new(true)
	var local:=Catalog.make_configuration(Catalog.find_by_id(id))
	restored.apply_car_upgrades(local,id)
	var spec:=restored.lobby_items(id)
	check("legacy_and_supercharger_save_round_trip",restored.upgrade_inventory.size()==2 and restored.equipped_uid(id,"turbo")=="up-2" and Parts.valid_lobby(spec) and local.boost_type=="supercharger",spec)
	check("mixed_turbo_supercharger_spec_rejected",not Parts.valid_lobby([["up-1",PEAK,0,0],["up-2",BLOWER,0,0]]))
	var online:=OnlineWorld.new()
	car.config=Catalog.make_configuration(Catalog.find_by_id(id))
	online._fit_build(car,{"car_id":id,"spec":spec,"paint":0})
	check("actual_remote_fit_matches_local_saved_fields",config_same(local,car.config) and car.config.boost_type=="supercharger")
	var prior:=car.config.duplicate(true) as VehicleConfig
	online._fit_build(car,{"car_id":id,"spec":spec,"paint":0})
	check("actual_remote_repeat_not_stacking",config_same(prior,car.config))
	online._fit_build(car,{"car_id":id,"spec":[["up-1",PEAK,0,0],["up-2",BLOWER,0,0]],"paint":0})
	check("actual_remote_rejects_forged_dual_part_build",config_same(prior,car.config))
	# Build actual pressure before a replacement to catch stale compressor state.
	car.reset_vehicle()
	car.position=Vector2(-8000,0)
	car.surface_provider=null
	car.transmission.automatic=false
	car.transmission.gear=2
	car.linear_velocity=Vector2.UP*12.0
	for i in 120:car.step_vehicle(DT,Vector4(1,0,0,0))
	check("remote_supercharger_actual_pressure_before_swap",car.boost_psi>1.0,car.boost_psi)
	check("legacy_turbo_can_replace_supercharger_again",restored.install_part(id,"up-1")=="installed" and restored.installed_templates(id).size()==1)
	var turbo_config:=Catalog.make_configuration(Catalog.find_by_id(id))
	restored.apply_car_upgrades(turbo_config,id)
	online._fit_build(car,{"car_id":id,"spec":restored.lobby_items(id),"paint":0})
	check("actual_remote_swap_restores_turbo_fields",config_same(turbo_config,car.config) and turbo_config.boost_type=="turbo" and car.boost_psi<.0001,car.boost_psi)
	online._fit_build(car,{"car_id":id,"spec":[],"paint":0})
	check("actual_remote_unequip_restores_stock",config_same(Catalog.make_configuration(Catalog.find_by_id(id)),car.config))
	online.free()
func run()->void:
	car=Vehicle.instantiate()
	root.add_child(car)
	car.set_physics_process(false)
	await physics_frame
	var turbo:="turbo-quick-spool-rare"
	var configs:Dictionary={"na":fresh(),"turbo":fresh(turbo),"peak_turbo":fresh(PEAK),"supercharger":fresh(BLOWER),"factory_turbo":fresh("","bmw-m3"),"factory_blower":fresh("","chevrolet-camaro-zl1")}
	var rolling:Dictionary={}
	for name in configs:
		var cfg:VehicleConfig=configs[name]
		var dyno:=Parts.dyno(cfg,128)
		var stats:=Stats.measure(cfg)
		print("CONFIG ",name," ",[cfg.audio_induction,cfg.boost_max_psi,cfg.boost_spool_seconds,cfg.engine_power_kw,dyno.peak_kw,dyno.peak_nm,stats.power_hp])
		for starting in [0.0,12.0,19.0]:
			var result:=measure(cfg,starting,1 if starting==0.0 else 2)
			if starting==12.0:rolling[name]=result
			check(name+"_bounded_trace_"+str(starting),result.finite,result)
			if name=="na":check(name+"_zero_pressure_"+str(starting),result.max==0.0)
			elif cfg.boost_max_psi>0.05:
				check(name+"_actual_load_and_lift_"+str(starting),result.max>0.0 and result.after_lift<result.before_lift*0.15 and absf(float(result.traces.lift120[4]))<.001,result.after_lift)
	var blower_cfg:VehicleConfig=configs.supercharger
	var turbo_cfg:VehicleConfig=configs.peak_turbo
	var quick_cfg:VehicleConfig=configs.turbo
	var early_boost:=float(rolling.supercharger.traces["12"][1])/maxf(blower_cfg.boost_max_psi,.1)
	var quick_boost:=float(rolling.turbo.traces["12"][1])/maxf(quick_cfg.boost_max_psi,.1)
	var peak_boost:=float(rolling.peak_turbo.traces["12"][1])/maxf(turbo_cfg.boost_max_psi,.1)
	check("mechanical_blower_faster_response_than_turbo_at_same_rolling_load",early_boost>quick_boost and early_boost>peak_boost and early_boost>0.2,[early_boost,quick_boost,peak_boost])
	check("blower_actual_early_wheel_force_exceeds_peak_turbo",float(rolling.supercharger.traces["12"][2])>float(rolling.peak_turbo.traces["12"][2]),[rolling.supercharger.traces["12"],rolling.peak_turbo.traces["12"]])
	check("rated_power_tradeoff_peak_turbo_higher",turbo_cfg.engine_power_kw>blower_cfg.engine_power_kw and blower_cfg.engine_power_kw>configs.na.engine_power_kw)
	check("stock_induction_kind_and_pressure",Induction.kind(configs.na)=="none" and Induction.kind(configs.factory_turbo)=="turbo" and Induction.kind(configs.factory_blower)=="supercharger" and configs.factory_blower.boost_max_psi>0.0)
	var double_config:=fresh()
	var double_parts:Array[Dictionary]=[Parts.get_part(BLOWER),Parts.get_part(PEAK)]
	Parts.apply_to_config(double_config,double_parts)
	check("malformed_dual_part_array_cannot_stack",config_same(blower_cfg,double_config))
	var converted:=fresh(BLOWER,"bmw-m3")
	check("factory_turbo_replacement_does_not_stack_pressure",converted.boost_type=="supercharger" and is_equal_approx(converted.boost_max_psi,blower_cfg.boost_max_psi),converted.boost_max_psi)
	var reverse_conversion:=fresh(PEAK,"chevrolet-camaro-zl1")
	check("factory_blower_replacement_does_not_stack_pressure",reverse_conversion.boost_type=="turbo" and is_equal_approx(reverse_conversion.boost_max_psi,turbo_cfg.boost_max_psi),reverse_conversion.boost_max_psi)
	var preview:=Parts.comparison_text(configs.na,blower_cfg)
	check("supercharger_preview_reports_dyno_and_pressure",preview.contains("Modeled dyno peak") and Stats.measure(blower_cfg).power_hp>Stats.measure(configs.na).power_hp and Parts.dyno(blower_cfg).peak_kw>Parts.dyno(configs.na).peak_kw,preview)
	real_pressure_audio_routing(configs.na,"naturally_aspirated")
	real_pressure_audio_routing(configs.peak_turbo,"turbo")
	real_pressure_audio_routing(configs.supercharger,"supercharger")
	persistence_and_online()
	print("FORCED INDUCTION COMPARISON: %s"%["PASS" if failures.is_empty() else "FAIL"])
	quit(0 if failures.is_empty() else 1)
