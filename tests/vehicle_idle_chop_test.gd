extends SceneTree
## Real controller telemetry, no audio generator or playback required.
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const RecordedBed=preload("res://scripts/audio/generic_recorded_engine.gd")
const OnlineWorld=preload("res://scripts/network/online_world.gd")
const STEP:=1.0/60.0
var fails:Array[String]=[]
var car:VehicleController2D

func _initialize()->void:call_deferred("_run")

func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:fails.append(label)

func _idle_profile(cfg:VehicleConfig)->Dictionary:
	car.config=cfg
	car.reset_vehicle()
	var start:=car.global_position
	var low:=INF
	var high:=-INF
	var sum:=0.0
	var samples:=0
	var mechanical:=true
	for i in 300:
		car.step_vehicle(STEP,Vector4.ZERO)
		mechanical=mechanical and car.transmission.rpm==cfg.idle_rpm and car.transmission.gear==1 and car.wheel_spin==0.0 and car.delivered_wheel_force_n==0.0
		if i>=60:
			var shown:=car.transmission.running_rpm()
			low=minf(low,shown);high=maxf(high,shown);sum+=shown;samples+=1
	return {"min":low,"max":high,"mean":sum/float(samples),"mechanical":mechanical and car.linear_velocity.is_zero_approx() and car.global_position.distance_to(start)<.001}

func _command_trace(cfg:VehicleConfig)->Array:
	car.config=cfg
	car.reset_vehicle()
	car.transmission.automatic=true
	var result:Array=[]
	for i in 390:
		var input:=Vector4.ZERO
		if i>=80 and i<240:input=Vector4(.92,0.0,0.0,0.0)
		elif i>=240 and i<300:input=Vector4(.34,0.0,.12,0.0)
		elif i>=300 and i<350:input=Vector4(0.0,.8,0.0,0.0)
		elif i>=350:input=Vector4(0.0,1.0,0.0,0.0)
		car.step_vehicle(STEP,input)
		# Every item below is physical/mechanical, deliberately excluding
		# the independently reported idle governor speed.
		result.append([car.global_position,car.rotation,car.linear_velocity,car.yaw_rate,
			car.steering,car.transmission.rpm,car.transmission.gear,car.transmission.shift_timer,
			car.boost_psi,car.engine_wheel_force_n,car.delivered_wheel_force_n,
			car.wheel_spin,car.traction_limit_n,car.front_axle_load_n,car.rear_axle_load_n,
			car.nitrous_fuel_seconds,car.reversing])
	return result

func _run()->void:
	car=Vehicle.instantiate() as VehicleController2D
	root.add_child(car)
	car.set_physics_process(false)
	await physics_frame
	var roster:=Catalog.all()
	check("all_256_actual_catalog_entries",roster.size()==256,roster.size())
	var counts:Dictionary={"muscle":0,"combustion":0,"hybrid":0,"electric":0}
	var invalid:Array=[]
	var normal_peak:=0.0
	var muscle_min:=INF
	for entry in roster:
		var cfg:=Catalog.make_configuration(entry)
		var kind:=VehicleTransmission.idle_character(cfg)
		counts[kind]+=1
		var expected: String="electric" if entry.reference_powertrain=="electric" else ("hybrid" if entry.reference_powertrain=="hybrid" else ("muscle" if Catalog.handling_profile_for(entry)=="muscle" else "combustion"))
		var result:=_idle_profile(cfg)
		var amplitude:=VehicleTransmission.idle_amplitude_rpm(cfg)
		var span:float=result.max-result.min
		var ok:bool=kind==expected and result.mechanical
		if kind=="electric":
			ok=ok and result.min==0.0 and result.max==0.0 and amplitude==0.0
		elif kind=="hybrid":
			ok=ok and result.min==cfg.idle_rpm and result.max==cfg.idle_rpm and amplitude==0.0
		else:
			ok=ok and result.min<cfg.idle_rpm and result.max>cfg.idle_rpm and absf(result.mean-cfg.idle_rpm)<amplitude*.24 and result.min>=cfg.idle_rpm-amplitude-.001 and result.max<=cfg.idle_rpm+amplitude+.001 and span>amplitude
			if kind=="muscle":muscle_min=minf(muscle_min,span)
			else:normal_peak=maxf(normal_peak,span)
		if not ok:invalid.append([entry.id,kind,expected,result,amplitude])
	check("real_stationary_controller_idle_classification_bounds_mean_and_no_wheel_motion",invalid.is_empty(),[counts,invalid.slice(0,8),invalid.size()])
	check("muscle_idle_always_stronger_than_other_combustion",muscle_min>normal_peak and counts.muscle>0 and counts.hybrid==19 and counts.electric==15,[muscle_min,normal_peak,counts])
	# Run representative actual controller launches, shifts, steering,
	# braking and reverse with identical mechanical config. Hybrid assist
	# flag suppresses the presentation chop only, never changes physics.
	for id in ["ford-mustang","audi-rs3","cadillac-celestiq","acura-nsx"]:
		var cfg:=Catalog.make_configuration(Catalog.find_by_id(id))
		var silent:=cfg.duplicate(true) as VehicleConfig
		silent.audio_hybrid_assist=1.0
		var first:=_command_trace(cfg)
		var reference:=_command_trace(silent)
		check("physical_command_trace_exact_without_idle_chop_"+id,first==reference,first.size())
	# Real stationary and driving conditions independently exercise fade.
	var muscle:=Catalog.make_configuration(Catalog.find_by_id("ford-mustang"))
	car.config=muscle;car.reset_vehicle()
	for i in 100:car.step_vehicle(STEP,Vector4.ZERO)
	var before:float=absf(car.transmission.running_rpm()-car.transmission.rpm)
	for i in 45:car.step_vehicle(STEP,Vector4(.8,0.0,0.0,0.0))
	check("idle_chop_fades_to_exact_running_rpm_under_real_throttle_motion",before>.1 and car.transmission.running_rpm()==car.transmission.rpm and car.linear_velocity.length()>0.0,[before,car.transmission.running_rpm()-car.transmission.rpm,car.linear_velocity.length()])
	car.reset_vehicle()
	for i in 100:car.step_vehicle(STEP,Vector4.ZERO)
	var captured:=OnlineWorld._exhaust_state(car)
	var replica:=Vehicle.instantiate() as VehicleController2D
	replica.config=muscle
	root.add_child(replica);replica.set_physics_process(false)
	replica.transmission.set_rendered_rpm(float(captured[3]))
	check("mp_authoritative_cosmetic_rpm_five_fields_no_double_modulation",captured.size()==5 and OnlineWorld.valid_exhaust_state(captured) and captured[3]==car.transmission.running_rpm() and captured[3]!=car.transmission.rpm and replica.transmission.running_rpm()==captured[3] and replica.linear_velocity.is_zero_approx(),captured)
	replica.queue_free()
	# Deterministic sequence repeats on an actual reset.
	car.reset_vehicle()
	var phase1:Array=[]
	for i in 80:car.step_vehicle(STEP,Vector4.ZERO);phase1.append(car.transmission.running_rpm())
	car.reset_vehicle()
	var phase2:Array=[]
	for i in 80:car.step_vehicle(STEP,Vector4.ZERO);phase2.append(car.transmission.running_rpm())
	check("idle_phase_reset_is_deterministic",phase1==phase2)
	# Check actual existing local recorded asset mixer without playback or
	# generating any audio. The voice is never inserted into the scene tree.
	var recorded=RecordedBed.new()
	var voice=AudioStreamPlayer.new()
	voice.stream=load("res://assets/audio/engines/generic_cc0/loop_0.wav")
	recorded.voices.append(voice)
	recorded.active=true
	var low_rpm:float=phase1.min()
	var high_rpm:float=phase1.max()
	for i in 80:recorded.update_mix(low_rpm,0.0,0.0,false,STEP,low_rpm/muscle.idle_rpm)
	var low_pitch:float=voice.pitch_scale
	var low_level:float=voice.volume_db
	for i in 80:recorded.update_mix(high_rpm,0.0,0.0,false,STEP,high_rpm/muscle.idle_rpm)
	check("existing_recorded_sample_pitch_and_level_follow_measured_idle_rpm",voice.stream!=null and not voice.playing and voice.pitch_scale>low_pitch+.03 and voice.volume_db>low_level,[low_pitch,voice.pitch_scale,low_level,voice.volume_db])
	recorded.active=false # The production mixer never activates this bed for EVs.
	for i in 120:recorded.update_mix(0.0,0.0,0.0,false,STEP)
	check("electric_idle_recorded_combustion_bed_is_silent",voice.volume_db< -79.99 and not voice.playing,voice.volume_db)
	recorded.voices.clear()
	voice.free();recorded.free()
	car.queue_free()
	await process_frame
	print("VEHICLE IDLE CHOP: ","PASS" if fails.is_empty() else "FAIL "+str(fails))
	quit(0 if fails.is_empty() else 1)
