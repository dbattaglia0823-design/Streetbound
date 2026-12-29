extends "res://tests/redline_drive.gd"
## A/B one rolled field at a time. Keep all other modifiers, tyre service
## effects, control inputs and the vehicle identical in both passes.
var failed:Array=[]
func verify(condition:bool,field:String)->void:
	if not condition:failed.append(field)

func trace(config:VehicleConfig,key:String)->PackedFloat64Array:
	car.config=config
	fresh()
	track.ground={"dirt_contact":"DIRT","gravel_contact":"GRAVEL","sand_contact":"SAND"}.get(key,"ASPHALT")
	car.transmission.automatic=key!="shift_duration"
	var result:=PackedFloat64Array()
	for i in 1080:
		if i==330:car.transmission.shift(1,config)
		car.nitrous_requested=i<460
		var steering:=.0 if i<700 else .65*sin((i-700)*.023)
		car.step_vehicle(DT,Vector4(1.0 if i<810 else .43,0,steering,1 if i>=765 and i<831 else 0))
		if i%15==0:
			result.append_array(PackedFloat64Array([car.position.x,car.position.y,car.rotation,car.engine_wheel_force_n,car.nitrous_fuel_seconds,car.boost_psi,car.transmission.rpm,car.transmission.shift_timer,car.surface_grip]))
	car.nitrous_requested=false
	car.transmission.automatic=true
	return result

func audit()->Dictionary:
	var records:Dictionary={}
	for id in Parts.all():
		var item:=Parts.get_part(id)
		if Parts.is_black_market(item) or item.rarity!="Rare":continue
		var copy:=Parts.resolve_item(Parts.make_item(id,"up-1","dyno-audit"))
		for key in copy.modifiers:
			if records.has(key) and records[key].delta>0:continue
			var model:="mclaren-570s" if key=="launch_grip_bonus" else "audi-rs3"
			var test:=Catalog.make_configuration(Catalog.find_by_id(model))
			var control:=Catalog.make_configuration(Catalog.find_by_id(model))
			var omitted:=copy.duplicate(true)
			omitted.modifiers.erase(key)
			Parts.apply_to_config(test,[copy])
			Parts.apply_to_config(control,[omitted])
			var a:=trace(test,key)
			var b:=trace(control,key)
			var delta:=.0
			var motion:=.0
			for j in a.size():
				delta=maxf(delta,absf(a[j]-b[j]))
				if j%9<2:motion=maxf(motion,absf(a[j]-b[j])/20.0)
			records[key]={"id":id,"a":test.get(key),"b":control.get(key),"delta":delta,"max_axis_m":motion,"model":model}
	return records

func chase()->Dictionary:
	fresh()
	var driver:=Driver.new()
	driver.pursuit_mode=true
	driver.pursuit_target_velocity=Vector2.UP*16.0
	driver.cruise_speed_mps=46.0
	var closest:=INF
	var elapsed:=-1.0
	for i in 2400:
		var target:=Vector2(3.0*sin(i*.004),-65.0-i*DT*16.0)*20.0
		if i%24==0:driver.update_pursuit_route(car,PackedVector2Array([car.global_position,target]),true)
		driver._physics_process(DT)
		car.step_vehicle(DT,car.command)
		closest=minf(closest,car.position.distance_to(target)/20.0)
		if closest<=9.0:
			elapsed=(i+1)*DT
			break
	driver.free()
	return {"approach_s":elapsed,"min_m":closest}

func run()->void:
	root.add_child(track)
	car.config=Catalog.make_configuration(Catalog.find_by_id("audi-rs3"))
	car.external_input=true
	car.surface_provider=track
	root.add_child(car)
	car.set_physics_process(false)
	var records:=audit()
	verify(records.size()==28,"modifier count")
	for field in records:verify(records[field].max_axis_m>0 and is_finite(records[field].max_axis_m),field)
	car.config=Catalog.make_configuration(Catalog.find_by_id("audi-rs3"))
	var pursuit:=chase()
	verify(pursuit.approach_s>0,"approach")
	var rates:Dictionary={}
	for hz in [60,120,240]:
		fresh()
		for i in 5*hz:car.step_vehicle(1.0/hz,Vector4(1,0,0,0))
		rates[hz]=car.linear_velocity.length()
	verify(absf(rates[60]-rates[240])<2.0,"tick drift")
	fresh(20.0)
	car.step_vehicle(DT,Vector4.ZERO)
	var initial:=car.surface_grip
	track.ground="SAND"
	car.step_vehicle(DT,Vector4.ZERO)
	var edge:=car.surface_grip
	for tick in 60:car.step_vehicle(DT,Vector4.ZERO)
	var settled:=car.surface_grip
	# RS3 factory sand contact is 0.80, on this fixture's raw 0.48 sand.
	# Preserve the interpolation and settled physical grip assertions.
	verify(edge<initial and edge>settled and absf(settled-.48*.80)<.01,"material transition")
	fresh(20.0)
	car._launch_jump({"height_m":.6,"direction":[0,-1],"angle_deg":12.0},car.position)
	var count:=0
	var peak:=0.0
	while car.is_airborne() and count<300:
		car.step_vehicle(DT,Vector4.ZERO)
		peak=maxf(peak,car.jump_height_m)
		count+=1
	verify(not car.is_airborne() and peak>1.0 and car.position.length()>300.0,"landing")
	var car_distance:=car.position.length()/20.0
	var laps:Dictionary={}
	for skill in ["rookie","amateur","pro","elite"]:
		laps[skill]=lap("ASPHALT",skill)
		verify(laps[skill].s>0,skill)
	print("REDLINE DYNAMICS ",JSON.stringify({"modifiers":records,"pursuit":pursuit,"rates":rates,"edge":[initial,edge,settled],"air_s":count*DT,"height":peak,"distance":car_distance,"skill":laps}))
	car.free()
	track.free()
	print("REDLINE DYNAMICS: ","PASS" if failed.is_empty() else str(failed))
	quit(0 if failed.is_empty() else 1)
