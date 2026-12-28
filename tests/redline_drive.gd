extends SceneTree
## Controlled, flat, unobstructed test track. Times are simulated seconds.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Guide=preload("res://scripts/world/race_navigation.gd")
const Profiles=preload("res://tests/workshop_sim.gd").PROFILES
const DT:=1.0/120.0
class Strip extends Node:
	var ground:="ASPHALT"
	var rain:=0.0
	func jump_position_allowed(_spec:Dictionary,_p:Vector2,_land:bool)->bool:return true
	func get_rain_intensity()->float:return rain
	func surface_at(_p:Vector2)->Dictionary:
		return {"name":ground,"grip":{"ASPHALT":1.0,"DIRT":.64,"GRAVEL":.72,"SAND":.48}[ground]}
var track:=Strip.new()
var car:=VehicleController2D.new()
func _initialize()->void:
	call_deferred("run")

func fresh(speed:float=0.0)->void:
	car.reset_vehicle(true)
	car.linear_velocity=Vector2.UP*speed
	car.transmission.reset(car.config)
	track.ground="ASPHALT"
	track.rain=0.0

func stop_distance(wet:float)->float:
	fresh(26.8224)
	track.rain=wet
	for t in 1200:
		car.step_vehicle(DT,Vector4(0,1,0,0))
		if car.linear_velocity.length()<.5:break
	return car.position.length()/20.0

func lap(ground:String,skill:String="")->Dictionary:
	fresh()
	track.ground=ground
	var route:=PackedVector2Array()
	for i in 64:
		var theta:=TAU*i/64.0
		route.append(Vector2(90.0*(1-cos(theta)),-135.0*sin(theta)))
	var nav:=Guide.new()
	nav.setup(route,true)
	var ai:=Driver.new()
	ai.setup_navigation(car,nav)
	if not skill.is_empty():ai.configure_driver(skill,0)
	ai.launch()
	var gate:=1
	var elapsed:=-1.0
	var departure:=0.0
	for t in 10080:
		ai._physics_process(DT)
		car.step_vehicle(DT,car.command)
		if t%12==0:
			var point:=car.position/20.0
			departure=maxf(departure,point.distance_to(nav.point_at(nav.station_at(point))))
		if (car.position/20.0).distance_to(route[gate%64])<18.0:
			gate+=1
			if gate==65:
				elapsed=(t+1)*DT
				break
	ai.free()
	return {"s":elapsed,"gates":gate-1,"error_m":departure}

func measure()->Dictionary:
	var r:={"brake_m":stop_distance(0),"wet_m":stop_distance(1),"sixty":-1.0,"rolling":-1.0}
	fresh()
	var start:=-1
	var peak:=0.0
	for i in 3600:
		car.step_vehicle(DT,Vector4(1,0,0,0))
		var v:=car.linear_velocity.length()
		peak=maxf(peak,v)
		if v>=17.8816 and start<0:start=i
		if v>=26.8224 and r.sixty<0:r.sixty=(i+1)*DT
		if v>=35.7632 and r.rolling<0:r.rolling=(i-start)*DT
	r.peak_mph=peak*2.236936
	fresh(22.0)
	var slip:=0.0
	var angle:=0.0
	for t in 600:
		car.step_vehicle(DT,Vector4(.45,0,.47*sin(t*TAU/180.0),0))
		slip=maxf(slip,absf(car.slip_angle))
		angle=maxf(angle,absf(car.rotation))
	r.slalom_deg=rad_to_deg(angle)
	r.slip_deg=rad_to_deg(slip)
	fresh(25)
	var drift:=0
	for t in 360:
		car.step_vehicle(DT,Vector4(.62,0,.68,1.0 if t<70 else 0.0))
		if absf(car.slip_angle)>.20 and car.linear_velocity.length()>10:drift+=1
	r.drift_s=drift*DT
	for ground in ["ASPHALT","DIRT","GRAVEL"]:r[ground]=lap(ground)
	return r


# Identical stock car/route and initial state: changing difficulty must
# improve actual completed lap time, not just a configuration number.
func difficulty_probe()->bool:
	var report_by_skill:Dictionary={}
	var skill_ok:=true
	for ground in ["ASPHALT","GRAVEL"]:
		var times:Dictionary={}
		for skill in ["rookie","amateur","elite"]:
			times[skill]=lap(ground,skill)
		report_by_skill[ground]=times
		skill_ok=skill_ok and times.rookie.gates==64 and times.amateur.gates==64 and times.elite.gates==64
		skill_ok=skill_ok and times.rookie.s>times.amateur.s and times.amateur.s>times.elite.s
		skill_ok=skill_ok and times.amateur.error_m<3.0 and times.elite.error_m<3.0
	print("DIFFICULTY DRIVE ",JSON.stringify(report_by_skill))
	if not skill_ok:push_error("Difficulty driver failed physical lap/cross-track regression")
	return skill_ok

func run()->void:
	root.add_child(track)
	car.config=Catalog.make_configuration(Catalog.find_by_id("audi-rs3"))
	car.external_input=true
	car.surface_provider=track
	root.add_child(car)
	car.set_physics_process(false)
	var skill_ok:=difficulty_probe()
	if "--difficulty-probe" in OS.get_cmdline_user_args() or not skill_ok:
		car.free()
		track.free()
		quit(0 if skill_ok else 1)
		return
	var report:Dictionary={}
	for name in ["Stock","acura-integra","mclaren-570s","cadillac-escalade"]+Profiles.keys():
		var id:=str(name) if str(name).contains("-") else "audi-rs3"
		car.config=Catalog.make_configuration(Catalog.find_by_id(id))
		if Profiles.has(name):
			var parts:Array[Dictionary]=[]
			var keys:=str(Profiles[name]).split(" ")
			for i in 6:parts.append(Parts.get_part(Parts.SLOTS[i]+"-"+keys[i]+"-rare"))
			Parts.apply_to_config(car.config,parts)
		report[name]=measure()
	print("REDLINE DRIVE ",JSON.stringify(report))
	car.free()
	track.free()
	for row in report.values():
		for surface in ["ASPHALT","DIRT","GRAVEL"]:
			if row[surface].gates!=64 or row[surface].s<=0 or row.sixty<=0 or row.brake_m<=0:
				push_error("Failed driving trial "+str(row))
				quit(1)
				return
	print("REDLINE TRACK: PASS")
	quit()
