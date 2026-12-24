extends SceneTree
## Actual 120Hz controller traces, identical flat pavement and canonical car
## configs. No synthetic slip/yaw inputs and no transform after initial setup.
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Coast=preload("res://scripts/world/morrow_coast.gd")
const DT:=1.0/120.0
const MODELS=["acura-integra","ford-mustang","mclaren-570s","audi-rs3","cadillac-escalade"]
class SurfaceFixture:
	extends Node
	var material:="ASPHALT"
	func surface_at(_p:Vector2)->Dictionary:return Coast.road_contact(material)
	func get_rain_intensity()->float:return 0.0
var car:VehicleController2D
var contact:SurfaceFixture
var rows:Array[Dictionary]=[]
var failures:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
func measure(model:String,tread:String,initial:float,mode:String,side:float=1.0,material:String="ASPHALT")->Dictionary:
	car.config=Catalog.make_configuration(Catalog.find_by_id(model))
	if tread=="drift":
		var parts:Array[Dictionary]=[Parts.get_part("tires-drift-rare")]
		Parts.apply_to_config(car.config,parts)
	car.reset_vehicle()
	car.position=Vector2(-8000,0)
	car.rotation=0
	car.transmission.automatic=true
	contact.material=material
	car.surface_provider=contact
	car.linear_velocity=Vector2.UP*initial
	var peak:=0.0;var total:=0.0;var sustained:=0;var peak_awd:=0.0;var heading:=0.0;var prior:=car.rotation
	var path:=0.0;var previous:=car.position
	var samples:Array=[]
	var finite:=true
	if mode=="keyboard":
		car.external_input=false
		Input.action_press("throttle")
		Input.action_press("right" if side>0 else "left")
	for tick in 240:
		var input:=Vector4(1,0,side,0)
		match mode:
			"moderate":input=Vector4(.55,0,.55*side,0)
			"handbrake":input=Vector4(1,0,side,1 if tick<30 else 0)
			"straight":input=Vector4(1,0,0,0)
			"lift":input=Vector4(1,0,side,0) if tick<120 else Vector4.ZERO
		if mode=="keyboard":car._physics_process(DT)
		else:car.step_vehicle(DT,input)
		var slip:=rad_to_deg(absf(car.slip_angle))
		peak=maxf(peak,slip);total+=slip
		if slip>=20.0:sustained+=1
		peak_awd=maxf(peak_awd,car.awd_power_slide)
		heading+=angle_difference(prior,car.rotation);prior=car.rotation
		path+=car.position.distance_to(previous)/20.0;previous=car.position
		finite=finite and car.linear_velocity.is_finite() and car.position.is_finite() and is_finite(car.yaw_rate)
		samples.append([car.position.x,car.position.y,car.rotation,car.linear_velocity.x,car.linear_velocity.y,car.slip_angle,car.yaw_rate,car.awd_power_slide,car.transmission.rpm,car.transmission.gear,int(car.arcade_drift_phase)])
	if mode=="keyboard":
		Input.action_release("throttle")
		Input.action_release("right" if side>0 else "left")
	return {"model":model,"tread":tread,"initial":initial,"mode":mode,"side":side,"surface":material,"peak_slip_deg":peak,"mean_slip_deg":total/240.0,"deep_frames":sustained,"peak_awd":peak_awd,"heading_deg":rad_to_deg(heading),"speed":car.linear_velocity.length(),"path_m":path,"lateral_m":(car.position.x+8000)/20.0,"final_slip_deg":rad_to_deg(absf(car.slip_angle)),"trace_sha":JSON.stringify(samples).sha256_text(),"finite":finite}
func run()->void:
	car=Vehicle.instantiate()
	root.add_child(car);car.set_physics_process(false)
	contact=SurfaceFixture.new();root.add_child(contact)
	await physics_frame
	for model in MODELS:
		for speed in [8.0,16.0,24.0]:
			for tread in ["street","drift"]:
				rows.append(measure(model,tread,speed,"full"))
		for side in [-1.0,1.0]:rows.append(measure(model,"street",16.0,"full",side))
		for mode in ["moderate","handbrake","straight","lift","keyboard"]:
			for tread in ["street","drift"]:rows.append(measure(model,tread,16.0,mode))
		for material in ["DIRT","GRAVEL","SAND"]:rows.append(measure(model,"street",16.0,"full",1.0,material))
	check("all_actual_controller_traces_finite",rows.all(func(row):return row.finite),rows.size())
	if "--baseline" not in OS.get_cmdline_user_args():
		var ordinary:=rows.filter(func(row):return row.tread=="street" and row.surface=="ASPHALT" and row.mode in ["full","keyboard"])
		var drift:=rows.filter(func(row):return row.tread=="drift" and row.surface=="ASPHALT" and row.mode in ["full","keyboard"] and row.model!="acura-integra")
		var stock_hand:=rows.filter(func(row):return row.tread=="street" and row.mode=="handbrake")
		var moderate:=rows.filter(func(row):return row.mode=="moderate")
		# Require actual turns and travel, not a steering cap that merely
		# makes slip smaller by eliminating useful cornering or speed.
		for row in ordinary:
			check("ordinary_full_input_grip_"+row.model+"_"+row.mode+"_"+str(row.initial)+"_"+str(row.side),
				float(row.peak_slip_deg)<25.0 and int(row.deep_frames)<8 and float(row.peak_awd)<.05 and float(row.heading_deg)*float(row.side)>55.0 and float(row.lateral_m)*float(row.side)>1.0 and float(row.speed)>float(row.initial)*.7 and float(row.path_m)>float(row.initial)*1.1,
				[row.peak_slip_deg,row.mean_slip_deg,row.heading_deg,row.speed,row.lateral_m,row.path_m])
		for row in drift:
			check("equipped_drift_tires_retain_power_slide_"+row.model+"_"+row.mode+"_"+str(row.initial),
				float(row.peak_slip_deg)>35.0 and int(row.deep_frames)>60 and absf(float(row.heading_deg))>70.0 and float(row.path_m)>float(row.initial),[row.peak_slip_deg,row.deep_frames,row.heading_deg])
		check("deliberate_handbrake_still_slides",stock_hand.all(func(row):return float(row.peak_slip_deg)>35.0 and int(row.deep_frames)>60),stock_hand.size())
		check("moderate_analog_remains_useful_and_planted",moderate.all(func(row):return float(row.peak_slip_deg)<12.0 and float(row.heading_deg)>30.0 and float(row.path_m)>20.0),moderate.size())
	if "--report" in OS.get_cmdline_user_args() or "--baseline" in OS.get_cmdline_user_args():
		print("FULL INPUT GRIP REPORT ",JSON.stringify(rows))
	print("FULL INPUT GRIP: ","PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
