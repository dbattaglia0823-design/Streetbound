extends SceneTree
## Deterministic racecraft probes using the live planner, actual vehicle
## dimensions/physics queries and a bounded paved corner. No player saves.
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Passing=preload("res://scripts/world/race_traffic_overtaking.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Coast=preload("res://scripts/world/morrow_coast.gd")
const PPM:=20.0
class Track extends Node2D:
	var guide:RefCounted
	var road_half_width:=7.0
	func surface_at(p:Vector2)->Dictionary:
		var station:float=guide.station_at(p/20.0)
		return Coast.road_contact("ASPHALT") if guide.point_at(station).distance_to(p/20.0)<=road_half_width else Coast.terrain_contact("grass")
	func get_rain_intensity()->float:return 0.0
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(label:String,ok:bool,info:Variant=""):
	checks+=1
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(info)])
	if not ok:failures+=1
func obstacle(id:int,ahead:float,side:float,speed:float,rival:bool=true)->Dictionary:
	return {"id":id,"ahead_m":ahead,"lateral_m":side,"speed_mps":speed,"lateral_speed_mps":0.0,"width_m":2.0,"race_rival":rival}
func live_duel(world:Track,guide:RefCounted):
	var racers:Array[VehicleController2D]=[]
	var drivers:Array[Node]=[]
	var contacts:=[0]
	var finished:=[false,false]
	var seen_defense:=false
	for i in range(2):
		var r:=Vehicle.instantiate() as VehicleController2D
		r.config=Catalog.make_configuration(Catalog.find_by_id("audi-rs3"))
		r.external_input=true;r.surface_provider=world;root.add_child(r)
		var station:=84.0 if i==0 else 57.0
		r.global_position=guide.point_at(station)*PPM
		r.rotation=PI*.5
		r.linear_velocity=Vector2.RIGHT*(15.0 if i==0 else 20.0)
		r.velocity=r.linear_velocity*PPM
		r.add_to_group("race_participant")
		r.crash_contact.connect(func(_s:float,_p:Vector2,_n:Vector2,_v:Vector2):contacts[0]+=1)
		var ai:=Driver.new();root.add_child(ai)
		ai.setup_navigation(r,guide);ai.enable_race_traffic(world,null,true);ai.configure_driver("elite" if i==0 else "amateur",0)
		ai.launch();ai.reaction_remaining=0;ai.grid_launch_remaining=0
		racers.append(r);drivers.append(ai)
	for frame in range(4200):
		await physics_frame
		var count:=0
		for i in range(2):
			if finished[i]:count+=1;continue
			if drivers[i].traffic_mode in ["defending","side_by_side"]:seen_defense=true
			var pt:=racers[i].global_position/PPM
			if pt.distance_to(guide.point_at(guide.length_m))<8.0:
				finished[i]=true;drivers[i].stop();racers[i].set_physics_process(false);racers[i].collision_layer=0;racers[i].collision_mask=0
				count+=1
		if count==2:break
	check("physical two-car corner exercises tactical holding",seen_defense)
	check("both actual vehicles negotiate corner without deliberate contact",finished[0] and finished[1] and contacts[0]==0,[finished,contacts])
	for ai in drivers:ai.queue_free()
	for r in racers:r.queue_free()
	await process_frame

func run():
	var guide:=Navigation.new()
	var points:=PackedVector2Array([Vector2(0,0),Vector2(100,0)])
	for i in range(1,19):
		var a:=deg_to_rad(-90.0+float(i)*5.0)
		points.append(Vector2(100,35)+Vector2.from_angle(a)*35.0)
	points.append(Vector2(135,160))
	guide.setup(points,false)
	var world:=Track.new();world.guide=guide;root.add_child(world)
	var car:=Vehicle.instantiate() as VehicleController2D
	car.config=Catalog.make_configuration(Catalog.find_by_id("audi-rs3"))
	car.external_input=true;car.surface_provider=world;root.add_child(car)
	car.set_physics_process(false)
	var station:=85.0
	car.global_position=guide.point_at(station)*PPM
	car.rotation=PI*.5
	await physics_frame
	var p:=Passing.new();p.setup(car,world,null,guide);p.flexible_course=true;p.racecraft=1.0
	var inside:=p._inside_sign(station,15.0)
	check("right hand bend yields inside corridor",inside==1.0,inside)
	var rear:=obstacle(101,-25,0,20)
	var objects:Array[Dictionary]=[rear]
	var plan:=p._flexible_plan(station,15.0,95.0,objects,0.0)
	check("elite proactively defends corner before overlap",plan.mode=="defending" and float(plan.offset_m)*inside>1.0,plan)
	var chosen:=float(plan.offset_m)
	plan=p._flexible_plan(station+1.5,15.0,95.0,objects,.25)
	check("defender does not weave on each scan",plan.mode=="defending" and is_equal_approx(float(plan.offset_m),chosen),plan)
	objects=[obstacle(101,-2,-3,17)]
	plan=p._flexible_plan(station+2.0,15.0,95.0,objects,0.0)
	check("established overlap holds lane and respects rival",plan.mode=="side_by_side" and absf(float(plan.offset_m))<.01,plan)
	# Rookie does not initiate tactical defense, but receives baseline
	# clearance and obstacle handling.
	p.setup(car,world,null,guide);p.flexible_course=true;p.racecraft=0.0
	objects=[rear]
	plan=p._flexible_plan(station,15.0,95.0,objects,0.0)
	check("rookie stays approachable",plan.mode!="defending",plan)
	var moving:=obstacle(101,24.0,0.0,11.0)
	var parked:=obstacle(101,24.0,0.0,0.0)
	var ambient:=obstacle(101,24.0,0.0,11.0,false)
	var rookie_follow:=p._following_cap(moving,15.0)
	var rookie_parked:=p._following_cap(parked,15.0)
	var rookie_ambient:=p._following_cap(ambient,15.0)
	p.racecraft=1.0
	check("elite closes moving rival buffer",p._following_cap(moving,15.0)>rookie_follow)
	check("stationary and ambient safeguards unchanged",is_equal_approx(rookie_parked,p._following_cap(parked,15.0)) and is_equal_approx(rookie_ambient,p._following_cap(ambient,15.0)))
	# Narrow track / custom gate reject the wider line.
	world.road_half_width=2.0
	p.setup(car,world,null,guide);p.flexible_course=true;p.racecraft=1.0
	plan=p._flexible_plan(station,15.0,95.0,objects,0.0)
	check("narrow corner cannot fake defensible road",plan.mode!="defending",plan)
	world.road_half_width=7.0
	p.gate_station_m=station+15
	p.gate_offset_limit_m=.15
	p._defend_id=-1
	plan=p._flexible_plan(station,15.0,95.0,objects,0.0)
	check("narrow authored gate constrains defense",plan.mode!="defending",plan)
	p.gate_station_m=INF
	objects=[obstacle(102,-24,3.0,20.0)]
	p._defend_id=-1
	plan=p._flexible_plan(station,15.0,95.0,objects,0.0)
	check("do not block rival already in inside lane",plan.mode!="defending",plan)
	# Both moving and stopped traffic remain detected as real collision bodies.
	var rival:=Vehicle.instantiate() as VehicleController2D;root.add_child(rival);rival.set_physics_process(false)
	rival.global_position=guide.point_at(station-20.0)*PPM;rival.add_to_group("race_participant")
	await physics_frame
	var detected:Array[Dictionary]=p._traffic_obstacles(station,85.0)
	check("physical competitor classified independently from traffic",detected.any(func(o):return o.id==rival.get_instance_id() and o.race_rival),detected)
	var driver:=Driver.new();root.add_child(driver);driver.setup_navigation(car,guide)
	driver.enable_race_traffic(world,null,true);driver.configure_driver("rookie",8)
	var beginner:=driver.reaction_seconds
	driver.configure_driver("amateur",8)
	var medium:=driver.reaction_seconds
	driver.configure_driver("elite",8)
	check("real driver hard medium easy reaction and tactical scale",driver.reaction_seconds<medium and medium<beginner and driver.traffic_planner.racecraft==1.0)
	driver.queue_free();car.queue_free();rival.queue_free()
	await process_frame
	await live_duel(world,guide)
	print("RACECRAFT: %d checks %d failures"%[checks,failures])
	quit(1 if failures else 0)
