extends "res://tests/driving_test.gd"
## Real controller traces on equal commands and canonical world material
## contacts. Seed only initial stationary pose/speed; no mid-trace reset.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Coast=preload("res://scripts/world/morrow_coast.gd")
const DT=1.0/120.0
const MODELS=["acura-integra","ford-mustang","audi-rs3","cadillac-escalade"]
const SURFACES=["ASPHALT","GRAVEL","DIRT","SAND"]
class ContactFixture extends Node:
	var kind: String="ASPHALT"
	func surface_at(_point:Vector2)->Dictionary:
		return Coast.road_contact(kind)
	func get_rain_intensity()->float:return 0.0
var provider:=ContactFixture.new()
func trace(config:VehicleConfig,kind:String,speed:float,commands:Array[Vector4],stop_at_zero:bool=false)->Dictionary:
	car.config=config
	fresh(speed)
	provider.kind=kind
	car.surface_provider=provider
	var origin:Vector2=car.global_position
	var travel:=0.0
	var last:Vector2=origin
	var peak_slip:=0.0
	var max_yaw:=0.0
	var assist:=0
	var finite:=true
	for command in commands:
		car.step_vehicle(DT,command)
		finite=finite and car.global_position.is_finite() and car.linear_velocity.is_finite() and is_finite(car.yaw_rate)
		travel+=last.distance_to(car.global_position)/20.0
		last=car.global_position
		peak_slip=maxf(peak_slip,absf(rad_to_deg(car.slip_angle)))
		max_yaw=maxf(max_yaw,absf(car.yaw_rate))
		if car.arcade_drift_phase==VehicleController2D.DriftPhase.SUSTAIN:assist+=1
		if stop_at_zero and car.linear_velocity.length()<.10:break
	var heading:float=absf(rad_to_deg(car.rotation))
	return {"grip":car.surface_grip,"speed":car.linear_velocity.length(),"travel":travel,"heading_deg":heading,"turn_radius_est_m":travel/maxf(.001,deg_to_rad(heading)),"slip_deg":peak_slip,"max_yaw":max_yaw,"assist_frames":assist,"finite":finite}
func held(command:Vector4,count:int)->Array[Vector4]:
	var out:Array[Vector4]=[]
	out.resize(count)
	out.fill(command)
	return out
func run()->void:
	car=Vehicle.instantiate()
	root.add_child(car)
	root.add_child(provider)
	car.set_physics_process(false)
	await physics_frame
	var matrix:Array[Dictionary]=[]
	for id in MODELS:
		var config:VehicleConfig=Catalog.make_configuration(Catalog.find_by_id(id))
		var rows:Dictionary={}
		for kind in SURFACES:
			var brake_row:Dictionary=trace(config,kind,22.0,held(Vector4(0,1,0,0),1200),true)
			var launch:Dictionary=trace(config,kind,0.0,held(Vector4(.8,0,0,0),360))
			var low_turn:Dictionary=trace(config,kind,8.0,held(Vector4(.15,0,.65,0),120))
			var fast_turn:Dictionary=trace(config,kind,34.0,held(Vector4(.15,0,.65,0),120))
			var commands:=held(Vector4(.35,0,.85,1),30)
			commands.append_array(held(Vector4(.44,0,.58,0),90))
			commands.append_array(held(Vector4(.3,0,-.55,0),30))
			var drift:Dictionary=trace(config,kind,23.0,commands)
			var row:Dictionary={"id":id,"material":kind,"brake":brake_row,"launch":launch,"low_turn":low_turn,"fast_turn":fast_turn,"drift":drift}
			rows[kind]=row;matrix.append(row)
			check(id+"/"+kind+"/bounded_dynamics",brake_row.finite and launch.finite and low_turn.finite and fast_turn.finite and drift.finite and drift.max_yaw<=3.001,row)
			check(id+"/"+kind+"/brakes_stop_before_reverse",brake_row.speed<.10 and brake_row.travel>1.0,brake_row.travel)
			check(id+"/"+kind+"/high_speed_radius_wider",fast_turn.turn_radius_est_m>low_turn.turn_radius_est_m, [low_turn.turn_radius_est_m,fast_turn.turn_radius_est_m])
			if kind!="ASPHALT":
				check(id+"/"+kind+"/no_paved_drift_assist",drift.assist_frames==0,drift.assist_frames)
		var asphalt:Dictionary=rows.ASPHALT
		check(id+"/loose_braking_distinct",asphalt.brake.travel<rows.GRAVEL.brake.travel and rows.GRAVEL.brake.travel<rows.DIRT.brake.travel and rows.DIRT.brake.travel<rows.SAND.brake.travel,[asphalt.brake.travel,rows.GRAVEL.brake.travel,rows.DIRT.brake.travel,rows.SAND.brake.travel])
		for kind in ["GRAVEL","DIRT","SAND"]:
			var tune:VehicleConfig=Catalog.make_configuration(Catalog.find_by_id(id))
			Parts.apply_to_config(tune,[Parts.get_part("tires-"+str(kind).to_lower()+"-legendary"),Parts.get_part("suspension-"+str(kind).to_lower()+"-legendary")])
			var tuned:Dictionary=trace(tune,kind,22.0,held(Vector4(0,1,0,0),1200),true)
			check(id+"/"+kind+"/matching_equip_improves_actual_braking",tuned.grip>rows[kind].brake.grip and tuned.travel<rows[kind].brake.travel,[rows[kind].brake.travel,tuned.travel])
			matrix.append({"id":id,"material":kind,"build":"matching_tires_suspension","brake":tuned})
	print("MATERIAL HANDLING MATRIX ",JSON.stringify(matrix))
	print("MATERIAL HANDLING MATRIX: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
